//! Running the game: sign in and bring the install up to date (an account provider's accounts do
//! it in their hooks, docs/provider.md), start host64 with the right arguments, and stream its
//! output to the window and a log file.

use crate::config::{Account, LauncherConfig};
use crate::{addons, discord, gamever, installer, lsb, provider, wall};
use serde::Serialize;
use serde_json::json;
use std::collections::HashMap;
use std::fs::{self, File};
use std::io::{BufRead, BufReader, Read, Write};
use std::path::{Path, PathBuf};
use std::process::{Child, Stdio};
use std::sync::{Arc, Mutex, MutexGuard};
use std::thread;
use std::time::Duration;
use tauri::{AppHandle, Emitter, Manager};

#[derive(Serialize, Clone)]
pub struct GameState {
    pub account_id: String,
    /// "idle", "updating", "signing-in", "running", "loaded", "exited" or "error"
    pub state: &'static str,
    pub message: String,
}

/// The games while they start and run, one for each account, so the window can stop them.
#[derive(Default)]
pub struct Running {
    games: Mutex<HashMap<String, Game>>,
    preparing: Mutex<()>,
    pub wall: wall::Wall,
}

#[derive(Default)]
struct Game {
    /// None until host64 has started
    child: Option<Arc<Mutex<Child>>>,
    /// which log file it writes, from 1
    log: usize,
    /// its client is from before two games could share the data folder
    alone: bool,
    /// the account's name, when it is a provider's
    provided: Option<String>,
    /// it was started to show in the shared window (wall.rs)
    on_wall: bool,
}

impl Running {
    /// Takes the account's place among the games; false when it is already playing. Holds until
    /// finish().
    fn begin(&self, account: &Account) -> bool {
        let mut games = self.games.lock().unwrap();
        if games.contains_key(&account.id) {
            return false;
        }
        let log = (1..).find(|n| games.values().all(|g| g.log != *n)).unwrap_or(1);
        let provided = (!account.is_lsb()).then(|| account.name_or_login().to_string());
        games.insert(account.id.clone(), Game { log, provided, ..Default::default() });
        true
    }

    /// The account's game is over: true when it was the last one.
    fn finish(&self, account_id: &str) -> bool {
        let mut games = self.games.lock().unwrap();
        games.remove(account_id);
        games.is_empty()
    }

    /// Whether another account's host64 is running.
    fn others(&self, account_id: &str) -> bool {
        self.games.lock().unwrap().iter().any(|(id, g)| id != account_id && g.child.is_some())
    }

    /// Whether a game is running that shows in the shared window.
    pub fn on_wall(&self) -> bool {
        self.games.lock().unwrap().values().any(|g| g.on_wall)
    }

    /// Whether this account's game can run beside the ones there are. `alone`: its client cannot
    /// share the data folder.
    fn share(&self, account_id: &str, alone: bool) -> Result<(), String> {
        let mut games = self.games.lock().unwrap();
        if games.iter().any(|(id, g)| id != account_id && g.child.is_some() && (alone || g.alone)) {
            return Err("This client plays one account at a time. Quit the other game first; a newer client can play several.".into());
        }
        if let Some(g) = games.get_mut(account_id) {
            g.alone = alone;
        }
        Ok(())
    }

    /// A provider's account that is starting or in the game, if any.
    pub fn provider_account(&self) -> Option<String> {
        self.games.lock().unwrap().iter().find(|(_, g)| g.provided.is_some()).map(|(id, _)| id.clone())
    }

    /// Whether the account may sign in: another one's game may be playing on the provider's session,
    /// when it holds only one (docs/provider.md).
    fn provider_free(&self, account: &Account) -> Result<(), String> {
        if provider::many_sessions() {
            return Ok(());
        }
        let games = self.games.lock().unwrap();
        let other = games.iter().filter(|(id, _)| **id != account.id).find_map(|(_, g)| g.provided.clone());
        match other {
            Some(name) if !account.is_lsb() => Err(format!("{name} is playing. Quit that game first: accounts of this kind play one at a time.")),
            _ => Ok(()),
        }
    }

    /// Whether a LandSandBoat sign-in may go through the provider too. One that holds a single
    /// session would drop that of its account in the game.
    fn extend_lsb(&self) -> bool {
        provider::extends_lsb() && (provider::many_sessions() || self.provider_account().is_none())
    }

    /// Before an account signs in: signs out the ones that are neither it nor in the game.
    fn drop_idle_sessions(&self, account_id: &str) {
        let mut keep = playing(self);
        keep.push(account_id.to_string());
        provider::sign_out_others(&keep);
    }

    /// The game's log: host64.log, or host64-2.log and so on beside other games.
    fn log_name(&self, account_id: &str) -> String {
        match self.games.lock().unwrap().get(account_id).map_or(1, |g| g.log) {
            1 => "host64.log".into(),
            n => format!("host64-{n}.log"),
        }
    }

    /// Held while an install may be updated and until the game that uses it has started, so games
    /// start one after another and never on half-updated files.
    pub fn prepare(&self) -> MutexGuard<'_, ()> {
        self.preparing.lock().unwrap_or_else(|e| e.into_inner())
    }
}

/// Where the launcher keeps what it writes: the generated settings, the game's saves, the log.
pub struct Paths {
    pub config_dir: PathBuf,
    pub log_dir: PathBuf,
    pub host: PathBuf,
    pub base_registry: PathBuf,
}

pub struct LaunchRequest {
    pub account: Account,
    pub password: String,
    /// The provider's second password, when its account has one.
    pub second_password: String,
    /// The one-time password: Lsb's two-factor code, or the provider's.
    pub otp: String,
}

fn state(app: &AppHandle, account_id: &str, state: &'static str, message: impl Into<String>) {
    discord::game_state(account_id, state);
    let _ = app.emit("game-state", GameState { account_id: account_id.to_string(), state, message: message.into() });
}

/// Whether the launcher steps aside while a game runs. With several accounts it stays, to start and
/// stop the others; a Deck's Game Mode shows one window at a time.
fn steps_aside(cfg: &LauncherConfig) -> bool {
    cfg.accounts.len() < 2 || crate::deck::platform().deck
}

/// Hides the launcher, or brings it back.
/// On macOS it also leaves the Dock while hidden, so the game's is the only icon there.
#[cfg_attr(mobile, allow(unused_variables))]
pub fn show_window(app: &AppHandle, show: bool) {
    #[cfg(target_os = "macos")]
    {
        let policy = if show { tauri::ActivationPolicy::Regular } else { tauri::ActivationPolicy::Accessory };
        let _ = app.set_activation_policy(policy);
    }
    // a phone has the one window, which the game's activity covers
    #[cfg(desktop)]
    if let Some(w) = app.get_webview_window("main") {
        if show {
            let _ = w.unminimize();
            let _ = w.show();
            let _ = w.set_focus();
        } else {
            let _ = w.hide();
        }
    }
}

fn log_line(app: &AppHandle, log: &Mutex<Option<File>>, line: &str) {
    if let Some(f) = log.lock().unwrap().as_mut() {
        let _ = writeln!(f, "{line}");
    }
    let _ = app.emit("game-log", line.to_string());
}

/// One overlay in a folder of overlays, for the Game files sheet.
#[derive(Serialize, Clone, Debug, PartialEq)]
pub struct Overlay {
    pub name: String,
    pub path: String,
}

/// A ROM, ROM2.., sound, sound2.. folder: what makes a folder an overlay (host64's vfs dat_root).
fn is_dat_root(name: &str) -> bool {
    let lower = name.to_ascii_lowercase();
    let rest = lower.strip_prefix("rom").or_else(|| lower.strip_prefix("sound"));
    rest.is_some_and(|r| r.bytes().all(|b| b.is_ascii_digit()))
}

fn is_overlay(dir: &Path) -> bool {
    fs::read_dir(dir).is_ok_and(|entries| {
        entries.flatten().any(|e| e.path().is_dir() && is_dat_root(&e.file_name().to_string_lossy()))
    })
}

/// The overlays in a folder of them (XIPivot's DATs folder: DATs/<mod>/ROM...), in name order as
/// host64 takes them; empty when the folder is an overlay itself, or holds none.
pub fn overlays(folder: &Path) -> Vec<Overlay> {
    if is_overlay(folder) {
        return Vec::new();
    }
    let mut found: Vec<Overlay> = fs::read_dir(folder)
        .map(|entries| {
            entries
                .flatten()
                .filter(|e| !e.file_name().to_string_lossy().starts_with('.') && is_overlay(&e.path()))
                .map(|e| Overlay { name: e.file_name().to_string_lossy().into_owned(), path: e.path().to_string_lossy().into_owned() })
                .collect()
        })
        .unwrap_or_default();
    found.sort_by(|a, b| a.name.cmp(&b.name));
    found
}

/// The folders host64 gets as --dats: each overlay folder as it is, and each folder of overlays as
/// its overlays without the ones turned off. host64 takes 8.
fn dat_folders(account: &Account) -> Vec<String> {
    let mut out = Vec::new();
    for d in account.dats.iter().filter(|d| !d.is_empty()) {
        let inside = overlays(Path::new(d));
        if inside.is_empty() {
            out.push(d.clone());
        } else {
            out.extend(inside.into_iter().map(|o| o.path).filter(|p| !account.overlays_off.contains(p)));
        }
    }
    out.truncate(8);
    out
}

/// A Windows path in its plain form: "\\?\C:\..." (what canonicalize and Tauri's resource folder
/// give) as "C:\...", and "\\?\UNC\server\share" as "\\server\share". host64 hands its paths to the
/// game as the game's own, and neither knows the verbatim form: a --game of "\\?\C:\..." left the
/// game looking in "C:\?\C:\...", and it quit before it opened a window. Others pass unchanged.
pub fn plain_path(p: &str) -> String {
    if let Some(rest) = p.strip_prefix(r"\\?\") {
        if rest.get(..4).is_some_and(|u| u.eq_ignore_ascii_case(r"UNC\")) {
            return format!(r"\\{}", &rest[4..]);
        }
        let b = rest.as_bytes();
        if b.len() >= 2 && b[0].is_ascii_alphabetic() && b[1] == b':' {
            return rest.to_string();
        }
    }
    p.to_string()
}

fn path_arg(p: &Path) -> String {
    plain_path(&p.to_string_lossy())
}

/// Settings › Language for host64, whose own default is English.
fn language_args(language: &str) -> Vec<String> {
    match language {
        "ja" => vec!["--language".into(), "ja".into()],
        _ => Vec::new(),
    }
}

/// host64's command line (without the password, which goes in FFXI_PASSWORD). A provider's
/// accounts add their own arguments (`play.prepare`).
fn host_args(paths: &Paths, account: &Account, otp: &str) -> Vec<String> {
    let mut a: Vec<String> = vec!["--game".into(), plain_path(&account.game_path)];
    a.extend(["--reg".into(), path_arg(&paths.base_registry)]);
    a.extend(["--reg-overlay".into(), path_arg(&paths.config_dir.join("saved.reg"))]);
    a.extend(["--reg-final".into(), path_arg(&paths.config_dir.join("settings.reg"))]);
    a.extend(["--data-dir".into(), path_arg(&paths.config_dir)]);
    for d in dat_folders(account) {
        a.extend(["--dats".into(), plain_path(&d)]);
    }
    // the frame rate is modern.cfg's (Settings > Display and the game's Config > Advanced both
    // write it there), which host64 reads when no --fps-divisor is given
    if account.profile.cexi_client() {
        // its custom items and gear, spells and abilities (full falls back to items when the
        // overlay lacks the enlarged menu DAT)
        a.extend(["--cexi".into(), "full".into()]);
    }
    if account.is_lsb() {
        a.extend(["--server".into(), account.server.clone()]);
        a.extend(["--user".into(), account.login.clone()]);
        // the version the server asked the launcher's sign-in for, should host64 sign in itself
        let v = lsb::loader_version(&account.server);
        if v != lsb::LOADER_VERSION {
            a.extend(["--loader-version".into(), format!("{}.{}.{}", v[0], v[1], v[2])]);
        }
        if !otp.is_empty() {
            a.extend(["--otp".into(), otp.to_string()]);
        }
        for (flag, port) in [("--authport", account.auth_port), ("--dataport", account.data_port), ("--viewport", account.view_port)] {
            if port != 0 {
                a.extend([flag.into(), port.to_string()]);
            }
        }
    }
    a
}

/// The runtime the phone app's game libraries were built from (they ship with the launcher).
#[cfg(any(target_os = "android", target_os = "ios"))]
static RUNTIME_VERSION: std::sync::LazyLock<String> = std::sync::LazyLock::new(|| {
    serde_json::from_str::<serde_json::Value>(include_str!("../../../runtime.json"))
        .ok()
        .and_then(|v| v["version"].as_str().map(str::to_string))
        .unwrap_or_default()
});

/// What a provider's `play.prepare` asks of host64: more arguments, environment, and a stdin pipe.
#[derive(Default)]
struct Extra {
    args: Vec<String>,
    env: Vec<(String, String)>,
    stdin: bool,
}

fn prepare(account: &Account, host_version: Option<&str>, mobile: bool) -> Result<Extra, String> {
    let v = provider::call("play.prepare", json!({ "account": account, "host_version": host_version, "mobile": mobile }))?;
    let strings = |k: &str| -> Vec<String> { v[k].as_array().into_iter().flatten().filter_map(|a| a.as_str().map(str::to_string)).collect() };
    Ok(Extra {
        args: strings("args"),
        env: v["env"].as_object().into_iter().flatten().filter_map(|(k, v)| Some((k.clone(), v.as_str()?.to_string()))).collect(),
        stdin: v["stdin"].as_bool().unwrap_or(false),
    })
}

fn check(paths: &Paths, account: &Account, host_given: bool) -> Result<(), String> {
    if account.game_path.is_empty() || !Path::new(&account.game_path).join("FFXiMain.dll").exists() {
        return Err("Set the account's FINAL FANTASY XI folder (the one with FFXiMain.dll).".into());
    }
    // with no host64 of the player's own, the launcher's own for the install (ensure_client)
    if !host_given && !paths.host.exists() && installer::status(Path::new(&account.game_path)).install_build.is_none() {
        return Err("This version of the game can't be played with the launcher yet.".into());
    }
    if host_given && !paths.host.exists() {
        return Err(format!("host64 is not at {}. Build it, or change it in Game files.", paths.host.display()));
    }
    if account.is_lsb() {
        if account.login.is_empty() {
            return Err("The account has no account name.".into());
        }
        if account.server.is_empty() {
            return Err("The account has no server.".into());
        }
    } else if let Some(msg) = provider::call("account.check", json!({ "account": account }))?.as_str() {
        return Err(msg.to_string());
    }
    check_dats(account)
}

/// A CatsEyeXI or Phoenix account needs its server's DATs: the game starts without them, then fails.
fn check_dats(account: &Account) -> Result<(), String> {
    if account.profile.cexi_client() {
        let name = account.profile.name();
        match account.dats.iter().find(|d| !d.is_empty()) {
            None => return Err(format!("{name} needs its DAT (pivot) folder: set it in the account, or in Game files › DAT overlays.")),
            Some(d) if !Path::new(d).is_dir() => return Err(format!("{name}'s DAT (pivot) folder is not there: {d}")),
            Some(_) => {}
        }
    }
    Ok(())
}

pub fn launch(app: AppHandle, running: Arc<Running>, cfg: LauncherConfig, paths: Paths, req: LaunchRequest) -> Result<(), String> {
    #[cfg(any(target_os = "android", target_os = "ios"))]
    {
        return launch_mobile(&app, &running, &cfg, &paths, &req);
    }
    #[cfg(not(any(target_os = "android", target_os = "ios")))]
    launch_desktop(app, running, cfg, paths, req)
}

/// Android: the game is an activity of this app (android_game.rs), which makes its own code from
/// the install and finds the game, data folder and base registry in the app's storage. It gets the
/// account's sign-in and the launcher's settings; a provider's account signs in on the game's own
/// screen for now (the game carries the provider's client there).
#[cfg(any(target_os = "android", target_os = "ios"))]
fn launch_mobile(app: &AppHandle, running: &Running, cfg: &LauncherConfig, paths: &Paths, req: &LaunchRequest) -> Result<(), String> {
    let account = &req.account;
    check_dats(account)?;
    fs::create_dir_all(&paths.config_dir).map_err(|e| e.to_string())?;
    let settings = paths.config_dir.join("settings.reg");
    fs::write(&settings, cfg.game.to_reg()).map_err(|e| e.to_string())?;
    // after the game activity's own defaults, which these replace (host64 keeps the last of each):
    // the account's install, and the launcher's data folder, where its addons are (as on a PC)
    let mut args: Vec<String> = vec!["--reg-final".into(), settings.to_string_lossy().into_owned()];
    if !account.game_path.is_empty() {
        args.extend(["--game".into(), account.game_path.clone()]);
    }
    args.extend(["--data-dir".into(), paths.config_dir.to_string_lossy().into_owned()]);
    args.extend(language_args(&cfg.language));
    addons::for_launch(&paths.config_dir, &account.id)?;
    // the frame rate is modern.cfg's (Settings > Display, and the game's Config > Advanced), as on a
    // PC: no --fps-divisor, which would override it. One from before it moved there goes there once.
    let modern = crate::advanced::modern_file(&paths.config_dir);
    if !crate::advanced::read_kv(&modern).contains_key("fps_divisor") && cfg.game.fps_divisor != 1 {
        crate::advanced::write_kv(&modern, "fps_divisor", Some(&cfg.game.fps_divisor.clamp(1, 4).to_string()))?;
    }
    // as host_args does on a PC: the account's DAT overlays (those not turned off), CatsEyeXI's
    // content for its own and Phoenix's servers, and what a provider's account adds
    for d in dat_folders(account) {
        args.extend(["--dats".into(), d]);
    }
    if account.profile.cexi_client() {
        args.extend(["--cexi".into(), "full".into()]);
    }
    let mut env: Vec<(String, String)> = Vec::new();
    let mut pol_account: Option<String> = None;
    if !account.is_lsb() {
        // as on a PC: the provider signs in and checks the game's version, but the files stay as
        // the app shipped them, as only an app with the new version's game can play it
        // the version is the one FFXiMain.dll is, which the app has a game for: patch.ver may lag it
        let installed = crate::gamever::host64_version(Path::new(&account.game_path)).ok().flatten();
        let begun = provider::call("play.begin", json!({ "account": account, "secrets": secrets(req), "check_only": true, "installed": installed }));
        // the check sends only "updating": this ends it, and iOS's hold on the app
        #[cfg(target_os = "ios")]
        crate::ios_game::game_state(&json!({ "state": "checked" }));
        begun?;
        let mut extra = prepare(account, Some(RUNTIME_VERSION.as_str()), false)?;
        // the game's PlayOnline requests, which host64 on a PC sends through stdin: on iOS to this
        // process (ios_game.rs), on Android from the game's own process over a local socket
        let how = if cfg!(target_os = "ios") { "app" } else { "link" };
        if let Some(i) = extra.args.iter().position(|a| a == "--pol-status") {
            if let Some(v) = extra.args.get_mut(i + 1) {
                *v = how.into();
            }
        }
        if extra.stdin {
            pol_account = Some(account.id.clone());
        }
        args.extend(extra.args);
        env.extend(extra.env);
    }
    if account.is_lsb() {
        args.extend(["--server".into(), account.server.clone(), "--user".into(), account.login.clone()]);
        let v = lsb::loader_version(&account.server);
        if v != lsb::LOADER_VERSION {
            args.extend(["--loader-version".into(), format!("{}.{}.{}", v[0], v[1], v[2])]);
        }
        if !req.otp.is_empty() {
            args.extend(["--otp".into(), req.otp.clone()]);
        }
        for (flag, port) in [("--authport", account.auth_port), ("--dataport", account.data_port), ("--viewport", account.view_port)] {
            if port != 0 {
                args.extend([flag.into(), port.to_string()]);
            }
        }
        env.push(("FFXI_PASSWORD".into(), req.password.clone()));
        // one sign-in for the launcher and the game: a second would replace this session
        state(app, &account.id, "signing-in", format!("Signing in to {} as {}…", account.server, account.login));
        env.push(("FFXI_LSB_SESSION".into(), lsb_session_for_play(running, account, req)?.env_value()));
    }
    #[cfg(target_os = "android")]
    if let Some(id) = pol_account {
        env.push(("FFXI_POL_LINK".into(), crate::android_game::pol_link(id)?));
    }
    #[cfg(target_os = "android")]
    crate::android_game::start(&account.game_path, &args, &env)?;
    #[cfg(target_os = "ios")]
    {
        crate::ios_game::start(app, &account.game_path, &args, &env, pol_account)?;
        // "playing" from ios_game ends this, once the game is on screen
        state(app, &account.id, "running", "Loading the game…");
    }
    #[cfg(target_os = "android")]
    state(app, &account.id, "exited", format!("{} opened in the game.", account.login));
    Ok(())
}

#[cfg(not(target_os = "android"))]
fn launch_desktop(app: AppHandle, running: Arc<Running>, cfg: LauncherConfig, paths: Paths, req: LaunchRequest) -> Result<(), String> {
    check(&paths, &req.account, !cfg.host_program.is_empty())?;
    fs::create_dir_all(&paths.config_dir).map_err(|e| e.to_string())?;
    // left alone when it says the same: another game may be starting on it
    let (settings, reg) = (paths.config_dir.join("settings.reg"), cfg.game.to_reg());
    if fs::read(&settings).ok().as_deref() != Some(reg.as_ref()) {
        fs::write(&settings, reg).map_err(|e| e.to_string())?;
    }
    // a frame rate from before it moved to modern.cfg (GameSettings.fps_divisor), once
    let modern = crate::advanced::modern_file(&paths.config_dir);
    if !crate::advanced::read_kv(&modern).contains_key("fps_divisor") && cfg.game.fps_divisor != 1 {
        crate::advanced::write_kv(&modern, "fps_divisor", Some(&cfg.game.fps_divisor.clamp(1, 4).to_string()))?;
    }
    running.provider_free(&req.account)?;
    if !running.begin(&req.account) {
        return Err("This account is already playing.".into());
    }

    thread::spawn(move || {
        discord::begin_play(&req.account);
        let id = req.account.id.clone();
        let result = run(&app, &running, &cfg, &paths, req);
        discord::end_play(&id);
        // the launcher does not come up over a game still being played, or a shared window
        if running.finish(&id) {
            running.wall.idle();
            if !running.wall.is_open() {
                show_window(&app, true);
            }
        }
        wall::changed(&app, &running);
        match result {
            Ok(msg) => state(&app, &id, "exited", msg),
            Err(msg) => state(&app, &id, "error", msg),
        }
    });
    Ok(())
}

fn run(app: &AppHandle, running: &Arc<Running>, cfg: &LauncherConfig, paths: &Paths, req: LaunchRequest) -> Result<String, String> {
    let account = &req.account;
    let id = account.id.as_str();
    if running.preparing.try_lock().is_err() {
        state(app, id, "signing-in", "Waiting for another account to start…");
    }
    let preparing = running.prepare();
    running.drop_idle_sessions(id);
    if !account.is_lsb() {
        // the provider signs in and brings the install up to date first, and says how it goes. With
        // another game open it only checks: that game may be playing from these files
        let check_only = running.others(id);
        let begun = provider::call("play.begin", json!({ "account": account, "secrets": secrets(&req), "check_only": check_only }));
        begun?;
        if !gamever::host64_version(Path::new(&account.game_path))?.is_some() {
            return Err(format!(
                "host64 cannot run this build of the game yet: FFXiMain.dll {} needs an xi-on-anything build update.",
                &gamever::ffximain_sha256(Path::new(&account.game_path))?[..12]
            ));
        }
    }
    // the recompiled client, built for this install's game build
    let host = ensure_client(cfg, account)?.unwrap_or_else(|| paths.host.clone());
    let own_addons = installer::takes_addons_cfg(&host);
    running.share(id, !own_addons)?;
    let extra = if account.is_lsb() { Extra::default() } else { prepare(account, installer::host_version(&host).as_deref(), false)? };

    let mut lsb_session = None;
    if account.is_lsb() {
        // The session Login left open, or a new sign-in: host64 signs in with it rather than
        // signing in again, which would replace it and end the profile server's access with the old one.
        state(app, id, "signing-in", format!("Signing in to {} as {}…", account.server, account.login));
        lsb_session = Some(lsb_session_for_play(running, account, &req)?);
    }

    let _ = fs::create_dir_all(&paths.log_dir);
    let log_path = paths.log_dir.join(running.log_name(id));
    let log = Arc::new(Mutex::new(File::create(&log_path).ok()));
    let mut args = host_args(paths, account, &req.otp);
    // the account's addons on (addons.rs)
    if own_addons {
        args.extend(["--addons-cfg".into(), path_arg(&addons::game_cfg(&paths.config_dir, &account.id)?)]);
    } else {
        addons::for_launch(&paths.config_dir, &account.id)?;
    }
    args.extend(extra.args);
    // Settings › Graphics API; a client without that back end, or from before --gfx, uses its own
    args.extend(crate::gfx::args(&cfg.gfx));
    args.extend(language_args(&cfg.language));
    log_line(app, &log, &format!("> {} {}", host.display(), args.join(" ")));

    let mut cmd = installer::system(&host);
    // a provider may answer host64's requests on its stdin (`play.line`)
    cmd.args(&args).stdin(if extra.stdin { Stdio::piped() } else { Stdio::null() }).stdout(Stdio::piped()).stderr(Stdio::piped());
    if let Some(dir) = host.parent() {
        cmd.current_dir(dir);
    }
    cmd.envs(extra.env.iter().map(|(k, v)| (k, v)));
    if account.is_lsb() {
        // a host64 that does not know FFXI_LSB_SESSION signs in with the password
        cmd.env("FFXI_PASSWORD", &req.password);
        if let Some(session) = lsb_session {
            cmd.env("FFXI_LSB_SESSION", session.env_value());
        }
    }
    // the game's Discord presence keeps the launcher's start time and server name (discord.rs)
    cmd.env("FFXI_DISCORD_START", discord::start_secs().to_string())
        .env("FFXI_DISCORD_SERVER", discord::server_label(account));
    if cfg.game.gpu_probe {
        cmd.env("FFXI_PROBE", "gpu");
    }
    let on_wall = match shared_window(cfg, &host).map(|p| wall::open(app, running, &p, &paths.log_dir.join("wall.log"))) {
        Some(Ok(())) => true,
        Some(Err(e)) => {
            log_line(app, &log, &format!("No shared window: {e}"));
            false
        }
        None => false,
    };
    if on_wall {
        cmd.env("FFXI_WALL", wall::place(id));
    }
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        cmd.creation_flags(0x0800_0000); // CREATE_NO_WINDOW: its output comes here
    }
    let mut child = cmd.spawn().map_err(|e| format!("Cannot start {}: {e}", host.display()))?;
    let answers = child.stdin.take().map(|w| Arc::new(Mutex::new(w)));
    let pipes: Vec<Box<dyn Read + Send>> = vec![
        Box::new(child.stdout.take().unwrap()),
        Box::new(child.stderr.take().unwrap()),
    ];
    for pipe in pipes {
        let (app, log, answers, account_id) = (app.clone(), log.clone(), answers.clone(), account.id.clone());
        thread::spawn(move || {
            for line in BufReader::new(pipe).lines().map_while(Result::ok) {
                log_line(&app, &log, &line);
                if line == "[recomp] loaded" {
                    state(&app, &account_id, "loaded", "");
                }
                if let Some(answers) = &answers {
                    relay_line(&account_id, &line, answers.clone());
                }
            }
        });
    }
    let child = Arc::new(Mutex::new(child));
    if let Some(game) = running.games.lock().unwrap().get_mut(id) {
        game.child = Some(child.clone());
        game.on_wall = on_wall;
    }
    drop(preparing);
    wall::changed(app, running);
    state(app, id, "running", format!("Playing as {}", account.name_or_login()));
    if steps_aside(cfg) {
        show_window(app, false);
    }

    let status = loop {
        if let Some(status) = child.lock().unwrap().try_wait().map_err(|e| e.to_string())? {
            break status;
        }
        thread::sleep(Duration::from_millis(500));
    };
    if !own_addons {
        if let Err(e) = addons::after_game(&paths.config_dir, &account.id) {
            log_line(app, &log, &format!("The account's addons.cfg was not kept: {e}"));
        }
    }
    if account.is_lsb() {
        if running.extend_lsb() {
            let _ = provider::call("lsb.exited", json!({ "account": account, "password": req.password, "otp": req.otp }));
        }
    } else {
        let _ = provider::call("play.exited", json!({ "account": account, "code": status.code() }));
    }
    match status.code() {
        Some(0) => Ok("The game exited.".into()),
        Some(c) => Err(format!("The game exited with code {c}. The log is at {}.", log_path.display())),
        None if crashed(&status) => Err(format!("The game crashed. The log is at {}.", log_path.display())),
        None => Ok("The game was stopped.".into()),
    }
}

/// The program of the shared window, when this game goes in one.
fn shared_window(cfg: &LauncherConfig, host: &Path) -> Option<PathBuf> {
    if cfg.one_window && cfg.accounts.len() > 1 {
        wall::program(host)
    } else {
        None
    }
}

/// Whether an account's games can share a window: its client has one to show them in.
pub fn can_share_window(cfg: &LauncherConfig, paths: &Paths, account: &Account) -> bool {
    let host = ensure_client(cfg, account).ok().map(|h| h.unwrap_or_else(|| paths.host.clone()));
    host.is_some_and(|h| wall::program(&h).is_some())
}

/// Whether a fault ended the program, and not someone who stopped it.
#[cfg(unix)]
pub fn crashed(status: &std::process::ExitStatus) -> bool {
    use std::os::unix::process::ExitStatusExt;
    status.signal().is_some_and(|s| ![libc::SIGHUP, libc::SIGINT, libc::SIGKILL, libc::SIGTERM].contains(&s))
}

#[cfg(not(unix))]
pub fn crashed(_: &std::process::ExitStatus) -> bool {
    false
}

/// The passwords and code typed for a sign-in, as the provider gets them.
fn secrets(req: &LaunchRequest) -> serde_json::Value {
    json!({ "password": req.password, "second_password": req.second_password, "otp": req.otp })
}

/// A LandSandBoat session for Play: the one Login left open, or a new sign-in.
fn lsb_session_for_play(running: &Running, account: &Account, req: &LaunchRequest) -> Result<lsb::Session, String> {
    if running.extend_lsb() {
        let v = provider::call("lsb.play", json!({ "account": account, "password": req.password, "otp": req.otp }))?;
        if let Some(s) = v.get("session").filter(|s| !s.is_null()) {
            if let Ok(session) = serde_json::from_value(s.clone()) {
                return Ok(session);
            }
        }
    }
    lsb::sign_in(&account.server, account.auth_port, &account.login, &req.password, &req.otp)
}

/// Signs in to check an account, without starting the game. A provider's account: its own sign-in,
/// kept open for whatever the provider offers beside it. LandSandBoat: the auth exchange alone
/// (lsb.rs).
pub fn login(app: &AppHandle, running: &Running, cfg: &LauncherConfig, req: &LaunchRequest) -> Result<String, String> {
    let a = &req.account;
    let _preparing = running.prepare();
    running.provider_free(a)?;
    running.drop_idle_sessions(&a.id);
    if a.is_lsb() {
        if a.login.is_empty() {
            return Err("The account has no account name.".into());
        }
        if a.server.is_empty() {
            return Err("The account has no server.".into());
        }
        if Path::new(&a.game_path).join("FFXiMain.dll").exists() {
            ensure_client(cfg, a)?;
        }
        state(app, &a.id, "signing-in", format!("Signing in to {} as {}…", a.server, a.login));
        let session = lsb::sign_in(&a.server, a.auth_port, &a.login, &req.password, &req.otp)?;
        // a provider that extends LandSandBoat accounts keeps the session for what it adds
        let more = if running.extend_lsb() {
            match provider::call("lsb.signed_in", json!({ "account": a, "session": session })) {
                Ok(_) => String::new(),
                Err(e) => format!(" {e}"),
            }
        } else {
            String::new()
        };
        Ok(format!("Signed in to {} as {}.{more}", a.server, a.login))
    } else {
        if let Some(msg) = provider::call("account.check", json!({ "account": a }))?.as_str() {
            return Err(msg.to_string());
        }
        let game = Path::new(&a.game_path);
        if a.game_path.is_empty() || !game.join("FFXiMain.dll").exists() {
            return Err("Set the account's FINAL FANTASY XI folder (the one with FFXiMain.dll).".into());
        }
        // whether host64 can run what is installed, which asks no one
        ensure_client(cfg, a)?;
        let r = provider::call("signin", json!({ "account": a, "secrets": secrets(req) }))?;
        Ok(r["message"].as_str().unwrap_or("Signed in.").to_string())
    }
}

/// Hands one host64 output line to the provider, and its reply (if any) back to host64's stdin.
/// Off the reader's thread, so the game's output keeps flowing while the provider answers.
fn relay_line(account_id: &str, line: &str, answers: Arc<Mutex<std::process::ChildStdin>>) {
    if !provider::available() {
        return;
    }
    let (account_id, line) = (account_id.to_string(), line.to_string());
    thread::spawn(move || {
        let Ok(v) = provider::call("play.line", json!({ "account_id": account_id, "line": line })) else { return };
        if let Some(reply) = v["reply"].as_str() {
            let _ = answers.lock().unwrap().write_all(reply.as_bytes());
        }
    });
}

/// The client for an account: the one the launcher carries for the install's game build. None
/// when the player names their own host64 (Game files › Advanced): that one is used as it is.
pub fn ensure_client(cfg: &LauncherConfig, account: &Account) -> Result<Option<PathBuf>, String> {
    // Android and iOS: the game is in this app, one library per game build
    if !cfg.host_program.is_empty() || cfg!(any(target_os = "android", target_os = "ios")) {
        return Ok(None);
    }
    let status = installer::status(Path::new(&account.game_path));
    match status.install_build {
        None => Err("This version of the game can't be played with the launcher yet.".into()),
        Some(_) if status.has_host => Ok(Some(PathBuf::from(status.host))),
        Some(build) => Err(format!("This launcher has no game for game version {build}: update the launcher.")),
    }
}

pub fn stop(running: &Running, account_id: &str) {
    if let Some(child) = running.games.lock().unwrap().get(account_id).and_then(|g| g.child.as_ref()) {
        running.wall.closing(account_id);
        let _ = child.lock().unwrap().kill();
    }
}

/// The shared window was closed, and its games go with it.
pub fn stop_on_wall(running: &Running) {
    for game in running.games.lock().unwrap().values().filter(|g| g.on_wall) {
        if let Some(child) = &game.child {
            let _ = child.lock().unwrap().kill();
        }
    }
}

/// Whether any account is starting or in the game.
pub fn is_running(running: &Running) -> bool {
    !running.games.lock().unwrap().is_empty()
}

/// The accounts starting or in the game.
pub fn playing(running: &Running) -> Vec<String> {
    running.games.lock().unwrap().keys().cloned().collect()
}

impl Account {
    fn name_or_login(&self) -> &str {
        if self.name.is_empty() {
            &self.login
        } else {
            &self.name
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::config::Profile;

    fn paths() -> Paths {
        Paths { config_dir: "cfg".into(), log_dir: "log".into(), host: "host64".into(), base_registry: "ffxi.reg".into() }
    }

    #[cfg(unix)]
    #[test]
    fn a_fault_is_a_crash_and_a_stop_is_not() {
        let ended = |signal: &str| std::process::Command::new("sh").args(["-c", &format!("kill -{signal} $$")]).status().unwrap();
        assert!(crashed(&ended("SEGV")));
        assert!(crashed(&ended("ABRT")));
        assert!(!crashed(&ended("KILL")));
        assert!(!crashed(&ended("TERM")));
    }

    #[cfg(unix)]
    #[test]
    fn games_are_kept_by_account() {
        let r = Running::default();
        let start = |id: &str| {
            let child = std::process::Command::new("sleep").arg("30").spawn().unwrap();
            r.games.lock().unwrap().get_mut(id).unwrap().child = Some(Arc::new(Mutex::new(child)));
        };
        let account = |id: &str, kind: &str| Account { id: id.into(), kind: kind.into(), ..Default::default() };
        let (a, b) = (account("a", "other"), account("b", crate::config::LSB));
        assert!(r.begin(&a) && !r.begin(&a), "one game for an account");
        assert_eq!(r.log_name("a"), "host64.log");
        assert!(!r.others("b"), "a has not started");
        r.share("a", false).unwrap();
        start("a");

        assert!(r.begin(&b));
        assert_eq!(r.log_name("b"), "host64-2.log");
        assert!(r.others("b") && !r.others("a"));
        assert!(r.share("b", true).is_err(), "an older client plays alone");
        r.share("b", false).unwrap();
        start("b");

        stop(&r, "b");
        let wait = |id: &str| r.games.lock().unwrap()[id].child.clone().unwrap().lock().unwrap().try_wait().unwrap();
        for _ in 0..100 {
            if wait("b").is_some() {
                break;
            }
            thread::sleep(Duration::from_millis(20));
        }
        assert!(wait("b").is_some() && wait("a").is_none(), "only b was stopped");

        // the provider's one session is a's: another account of its kind waits, b does not
        assert_eq!(r.provider_account().as_deref(), Some("a"));
        assert!(r.provider_free(&account("c", "other")).is_err());
        assert!(r.provider_free(&a).is_ok() && r.provider_free(&b).is_ok());

        assert!(!r.finish("b"));
        assert_eq!(playing(&r), ["a"]);
        stop(&r, "a");
        let _ = r.games.lock().unwrap()["a"].child.clone().unwrap().lock().unwrap().wait();
        assert!(r.finish("a") && !is_running(&r));

        // an older client that runs keeps the others out
        r.begin(&a);
        r.share("a", true).unwrap();
        start("a");
        r.begin(&b);
        assert!(r.share("b", false).is_err());
        stop(&r, "a");
        let _ = r.games.lock().unwrap()["a"].child.clone().unwrap().lock().unwrap().wait();
    }

    #[test]
    fn cexi_adds_its_flag_and_needs_its_dats() {
        let mut a = Account { login: "me".into(), server: "server.catseyexi.com".into(), ..Default::default() };
        assert!(!host_args(&paths(), &a, "").contains(&"--cexi".to_string()));
        a.profile = Profile::Phoenix;
        assert!(host_args(&paths(), &a, "").windows(2).any(|w| w[0] == "--cexi" && w[1] == "full"));
        a.profile = Profile::Cexi;
        let args = host_args(&paths(), &a, "");
        assert!(args.windows(2).any(|w| w[0] == "--cexi" && w[1] == "full"));

        let game = std::env::temp_dir().join(format!("cexi-check-{}", std::process::id()));
        std::fs::create_dir_all(&game).unwrap();
        std::fs::write(game.join("FFXiMain.dll"), b"").unwrap();
        let mut p = paths();
        p.host = game.join("FFXiMain.dll"); // any file that exists
        a.game_path = game.to_string_lossy().into_owned();
        assert!(check(&p, &a, true).unwrap_err().contains("pivot"));
        a.dats = vec![game.join("missing").to_string_lossy().into_owned()];
        assert!(check(&p, &a, true).unwrap_err().contains("not there"));
        a.dats = vec![a.game_path.clone()];
        assert!(check(&p, &a, true).is_ok());
        let _ = std::fs::remove_dir_all(&game);
    }

    #[test]
    fn only_japanese_changes_the_game_language() {
        assert!(language_args("").is_empty());
        assert!(language_args("en").is_empty());
        assert!(language_args("zh-Hans").is_empty());
        assert_eq!(language_args("ja"), ["--language", "ja"]);
    }

    #[test]
    fn a_folder_of_overlays_goes_as_its_overlays_less_those_turned_off() {
        let root = std::env::temp_dir().join(format!("pivot-{}", std::process::id()));
        for d in ["DATs/ffxi-hd/ROM2", "DATs/catseyexi/ROM", "DATs/ffxi-lofi/sound", "DATs/ffxi-maps/1024x1024/ROM", "single/ROM"] {
            std::fs::create_dir_all(root.join(d)).unwrap();
        }
        let s = |p: std::path::PathBuf| p.to_string_lossy().into_owned();
        let dats = root.join("DATs");
        let names: Vec<_> = overlays(&dats).into_iter().map(|o| o.name).collect();
        assert_eq!(names, ["catseyexi", "ffxi-hd", "ffxi-lofi"]); // maps holds no ROM folder of its own
        assert!(overlays(&root.join("single")).is_empty());

        let mut a = Account { dats: vec![s(dats.clone()), s(root.join("single"))], ..Default::default() };
        a.overlays_off = vec![s(dats.join("ffxi-hd"))];
        assert_eq!(dat_folders(&a), [s(dats.join("catseyexi")), s(dats.join("ffxi-lofi")), s(root.join("single"))]);
        let _ = std::fs::remove_dir_all(&root);
    }

    #[test]
    fn plain_paths() {
        assert_eq!(plain_path(r"\\?\C:\Program Files (x86)\Games\SquareEnix\FINAL FANTASY XI"), r"C:\Program Files (x86)\Games\SquareEnix\FINAL FANTASY XI");
        assert_eq!(plain_path(r"\\?\E:\XI on Anything\ffxi.reg"), r"E:\XI on Anything\ffxi.reg");
        assert_eq!(plain_path(r"\\?\UNC\nas\games\FFXI"), r"\\nas\games\FFXI");
        assert_eq!(plain_path(r"C:\plain"), r"C:\plain");
        assert_eq!(plain_path(r"\\server\share"), r"\\server\share");
        assert_eq!(plain_path("/home/deck/FFXI"), "/home/deck/FFXI");
        assert_eq!(plain_path(r"\\?\GLOBALROOT\x"), r"\\?\GLOBALROOT\x");
        assert_eq!(plain_path(r"\\?\"), r"\\?\");
    }
}
