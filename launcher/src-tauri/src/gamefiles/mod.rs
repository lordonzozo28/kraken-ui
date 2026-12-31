//! Installing the game's own files: FINAL FANTASY XI and the PlayOnline Viewer, from Square Enix's
//! installer set, either a copy the player already has or one the launcher downloads from Square
//! Enix. The set is FFXI_US.p01 and on (fxpk.rs), which Square Enix's own downloader fetches, or the
//! one it published before (FFXIFullSetup_US.part1.exe, then part2.rar to part5.rar: rar5.rs).
//!
//! Nothing of Square Enix's is run. Both sets hold the same folder, with two Windows Installer
//! packages; the packages' tables say where each file goes (msi.rs) and their cabinets
//! hold the files (cab.rs). Each cabinet is unpacked as it comes out of the archive, so they never
//! touch the disk: what is written is the game itself, about 15.2 GB, checked against the sizes and
//! MD5s the packages list.
//!
//! The install root is Program Files' "PlayOnline" on Windows (msi.rs has its name in the packages):
//! the game ends up in <root>/SquareEnix/FINAL FANTASY XI, the Viewer beside it.

pub mod cab;
pub mod fxpk;
pub mod lzms;
pub mod lzx;
pub mod msi;
pub mod rar5;

use crate::installer::Progress;
use sha2::Digest;
use std::io::{Read, Write};
use std::path::{Path, PathBuf};
use std::sync::mpsc::{sync_channel, Receiver, SyncSender};
use std::time::Duration;

const GAME_MSI: &str = "FINAL_FANTASY_XI.msi";
const VIEWER_MSI: &str = "PlayOnlineViewer.msi";
/// in the install root while an install is under way: an install that stopped is redone over it
const MARK: &str = ".xi-installing";
/// What an install that the player stopped fails with (installs_cancel sets the flag).
pub const STOPPED: &str = "Stopped.";

fn stopped() -> bool {
    crate::installs::CANCEL.load(std::sync::atomic::Ordering::SeqCst)
}

/// What Square Enix's downloader (FFXIDownloaderUS.exe, from
/// https://www.playonline.com/ff11us/download/media/install_win.html) reads first: the set's parts,
/// with their sizes and SHA-256s. The parts are beside it.
const MANIFEST_URL: &str = "https://download.playonline.com/installer/us/manifest_us.json";
/// The downloader's name for itself: the server refuses any other.
const AGENT: &str = "FFXIDownloader/1.0";

/// The set's size and its largest part's (payload 20261029), to say what an install needs before
/// the manifest is read.
pub const DOWNLOAD_BYTES: u64 = 6_785_015_270;
const LARGEST_PART: u64 = 1_572_864_000;

#[derive(serde::Deserialize)]
#[serde(rename_all = "camelCase")]
struct Manifest {
    format_version: u32,
    archive: String,
    compression: String,
    parts: Vec<Part>,
}

#[derive(serde::Deserialize)]
struct Part {
    name: String,
    size: u64,
    sha256: String,
}

/// How many volumes the RAR set has, and its first.
const RAR_PARTS: usize = 5;
const RAR_FIRST: &str = "FFXIFullSetup_US.part1.exe";

/// An installer set of either kind.
enum Set {
    Fxpk(fxpk::Archive),
    Rar(rar5::Archive),
}

/// A file in a set: its place in the set's list, and its path.
struct SetFile {
    index: usize,
    name: String,
}

impl Set {
    fn open(first: &Path) -> Result<Set, String> {
        if first.file_name().and_then(|n| n.to_str()).is_some_and(fxpk::is_first) {
            return Ok(Set::Fxpk(fxpk::Archive::open(first)?));
        }
        Ok(Set::Rar(rar5::Archive::open(first)?))
    }

    fn files(&self) -> Vec<SetFile> {
        let file = |(index, (name, dir)): (usize, (&String, bool))| (!dir).then(|| SetFile { index, name: name.clone() });
        match self {
            Set::Fxpk(a) => a.entries().iter().map(|e| (&e.name, e.dir)).enumerate().filter_map(file).collect(),
            Set::Rar(a) => a.entries().iter().map(|e| (&e.name, e.dir)).enumerate().filter_map(file).collect(),
        }
    }

    fn volumes(&self) -> &[PathBuf] {
        match self {
            Set::Fxpk(a) => a.volumes(),
            Set::Rar(a) => a.volumes(),
        }
    }

    fn volumes_of(&self, f: &SetFile) -> Vec<usize> {
        match self {
            Set::Fxpk(a) => a.volumes_of(&a.entries()[f.index]).collect(),
            Set::Rar(a) => a.volumes_of(&a.entries()[f.index]).collect(),
        }
    }

    fn unpack(&self, f: &SetFile, out: &mut dyn Write) -> Result<(), String> {
        match self {
            Set::Fxpk(a) => a.unpack(&a.entries()[f.index], out, &mut |_| {}),
            Set::Rar(a) => a.unpack(&a.entries()[f.index], out, &mut |_| {}),
        }
    }
}

/// Where the launcher installs the game unless told otherwise: ~/Games/PlayOnline; on iOS, under the
/// app's Library; on Android, PlayOnline in the app's own folder on shared storage (no permission
/// needed).
pub fn default_root() -> PathBuf {
    #[cfg(target_os = "android")]
    if let Some(dir) = crate::android_game::external_files_dir() {
        return dir.join("PlayOnline");
    }
    let home = std::env::var_os("HOME").or_else(|| std::env::var_os("USERPROFILE")).map(PathBuf::from).unwrap_or_default();
    // The app's container root is read-only on iOS: new folders go under Library.
    #[cfg(target_os = "ios")]
    return home.join("Library").join("Application Support").join("PlayOnline");
    #[cfg(not(target_os = "ios"))]
    home.join("Games").join("PlayOnline")
}

/// Where the game's folder is under an install root.
pub fn game_dir(root: &Path) -> PathBuf {
    root.join("SquareEnix").join("FINAL FANTASY XI")
}

/// Whether the install of `game` (a game_dir) stopped while unpacking. Its FFXiMain.dll may be
/// there without the rest, until install() runs over it again.
pub fn unfinished(game: &Path) -> bool {
    game.parent().and_then(Path::parent).is_some_and(|root| root.join(MARK).exists())
}

/// Where the launcher keeps a downloaded set: beside the install root.
pub fn default_download_dir(root: &Path) -> PathBuf {
    root.parent().unwrap_or(root).join("FFXI installer")
}

/// The set's first volume in `dir`: FFXI_US.p01, FFXIFullSetup_US.part1.exe, or another "*.p01",
/// "*.part1.exe" or "*.part1.rar" (part01 and so on too). `dir` may be that file itself.
pub fn first_volume(dir: &Path) -> Option<PathBuf> {
    if dir.is_file() {
        return Some(dir.to_path_buf());
    }
    let is_first = |name: &str| {
        let n = name.to_ascii_lowercase();
        if fxpk::is_first(&n) {
            return true;
        }
        let Some(at) = n.rfind(".part") else { return false };
        let rest = &n[at + 5..];
        let digits: String = rest.chars().take_while(|c| c.is_ascii_digit()).collect();
        digits.parse::<u32>().ok() == Some(1) && (rest.ends_with(".exe") || rest.ends_with(".rar"))
    };
    let mut found: Vec<PathBuf> = std::fs::read_dir(dir)
        .ok()?
        .flatten()
        .map(|e| e.path())
        .filter(|p| p.file_name().and_then(|n| n.to_str()).is_some_and(is_first))
        .collect();
    // the newer set first, then Square Enix's own name
    let name = |p: &PathBuf| p.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default();
    found.sort_by_key(|p| (!fxpk::is_first(&name(p)), name(p) != RAR_FIRST));
    found.into_iter().next()
}

/// Checks that `first` starts FINAL FANTASY XI's installer set, all of it there. Returns its volumes.
pub fn inspect(first: &Path) -> Result<Vec<String>, String> {
    let a = Set::open(first)?;
    if !a.files().iter().any(|e| e.name.ends_with(GAME_MSI)) {
        return Err(format!("{} is not FINAL FANTASY XI's installer (it has no {GAME_MSI}).", first.display()));
    }
    if matches!(a, Set::Rar(_)) && a.volumes().len() != RAR_PARTS {
        return Err(format!("The installer has {} parts of {RAR_PARTS}: put them all in one folder.", a.volumes().len()));
    }
    Ok(a.volumes().iter().map(|v| v.display().to_string()).collect())
}

/// Installs the game and the Viewer from the set `first` starts into `root`. Returns the game's
/// folder. Its steps are first_step to first_step + 3 of `steps` (a download may come before).
///
/// `consume`: the set is the launcher's own download, which goes volume by volume as soon as
/// nothing still to unpack is in it (with its .checked mark, so a later install downloads it again).
/// The set and the game never take their full room at once: 6.8 GB and 15.2 GB peak at about
/// 16.8 GB rather than 22 GB, which on a phone is the difference. A set the player brought is
/// theirs, and stays.
pub fn install(first: &Path, root: &Path, first_step: u32, steps: u32, consume: bool, report: &mut dyn FnMut(Progress)) -> Result<PathBuf, String> {
    let game = game_dir(root);
    let mark = root.join(MARK);
    if game.join("FFXiMain.dll").exists() && !mark.exists() {
        return Err(format!("There is a game in {} already.", game.display()));
    }
    let step = |n: u32, label: &str| Progress { step: first_step + n, steps, label: label.into(), ..Default::default() };
    report(step(0, "Reading the installer"));
    let archive = Set::open(first)?;
    let files = archive.files();
    std::fs::create_dir_all(root).map_err(|e| format!("{}: {e}", root.display()))?;
    std::fs::write(&mark, b"").map_err(|e| format!("{}: {e}", mark.display()))?;

    // the two packages, small, into a work folder
    let work = root.join(".xi-setup");
    std::fs::create_dir_all(&work).map_err(|e| format!("{}: {e}", work.display()))?;
    let package = |want: &str| -> Result<PathBuf, String> {
        let f = files.iter().find(|f| file_name(&f.name) == want).ok_or(format!("the installer has no {want}"))?;
        let path = work.join(want);
        let show = |e: std::io::Error| format!("{}: {e}", path.display());
        let mut out = std::io::BufWriter::with_capacity(1 << 20, std::fs::File::create(&path).map_err(show)?);
        archive.unpack(f, &mut out)?;
        out.flush().map_err(show)?;
        Ok(path)
    };
    let (game_msi, viewer_msi) = (package(GAME_MSI)?, package(VIEWER_MSI)?);
    let game_pkg = msi::read(&game_msi, root)?;
    let viewer_pkg = msi::read(&viewer_msi, root)?;
    let total = (game_pkg.bytes() + viewer_pkg.bytes()).max(1);
    let mut done = 0u64;

    // the game: each cabinet beside its package in the archive, streamed out of it
    let label = "Installing FINAL FANTASY XI";
    let msi_dir = files.iter().find(|f| file_name(&f.name) == GAME_MSI).map_or("", |f| archive_dir_of(&f.name));
    let mut cabs = Vec::new();
    for cab_name in &game_pkg.cabinets {
        let entry = files
            .iter()
            .find(|e| archive_dir_of(&e.name) == msi_dir && file_name(&e.name).eq_ignore_ascii_case(cab_name))
            .ok_or_else(|| format!("the installer has no {cab_name}"))?;
        cabs.push((cab_name, entry));
    }
    let mut gone = vec![false; archive.volumes().len()];
    for (i, (cab_name, entry)) in cabs.iter().enumerate() {
        if stopped() {
            return Err(STOPPED.into());
        }
        let base = done;
        let written = stream_cab(&archive, entry, &game_pkg, &mut |n| {
            report(Progress { fraction: Some((base + n) as f32 / total as f32), detail: (*cab_name).clone(), ..step(1, label) })
        })?;
        done += verify(&written, &game_pkg)?;
        if consume {
            // a volume no cabinet still to come reads from (the packages came out first)
            let needed: std::collections::HashSet<usize> = cabs[i + 1..].iter().flat_map(|(_, e)| archive.volumes_of(e)).collect();
            for (v, path) in archive.volumes().iter().enumerate() {
                if !gone[v] && !needed.contains(&v) && archive.volumes_of(entry).iter().any(|&u| u >= v) {
                    let _ = std::fs::remove_file(checked_mark(path));
                    let _ = std::fs::remove_file(path);
                    gone[v] = true;
                }
            }
        }
    }
    // the Viewer: its cabinet is inside its package
    let label = "Installing the PlayOnline Viewer";
    for cab_name in &viewer_pkg.cabinets {
        let name = cab_name.strip_prefix('#').ok_or_else(|| format!("{VIEWER_MSI}: {cab_name} is not inside it"))?;
        let base = done;
        let written = msi::with_stream(&viewer_msi, name, |r| {
            let place = &mut |f: &cab::CabFile| viewer_pkg.files.get(&f.name).map(|t| t.path.clone());
            cab::extract(std::io::BufReader::with_capacity(1 << 20, r), place, &mut |n| {
                report(Progress { fraction: Some((base + n) as f32 / total as f32), detail: name.into(), ..step(2, label) })
            })
        })?;
        done += verify(&written, &viewer_pkg)?;
    }

    report(step(3, "Checking the install"));
    for pkg in [&game_pkg, &viewer_pkg] {
        if let Some(t) = pkg.files.values().find(|t| !t.path.is_file()) {
            return Err(format!("{} was not in the installer", t.path.display()));
        }
    }
    let _ = std::fs::remove_dir_all(&work);
    let _ = std::fs::remove_file(&mark);
    Ok(game)
}

fn file_name(entry: &str) -> &str {
    entry.rsplit('/').next().unwrap_or(entry)
}

fn archive_dir_of(entry: &str) -> &str {
    entry.rsplit_once('/').map_or("", |(d, _)| d)
}

/// Each file unpacked as big as the package says and, where it lists one, with its MD5. Returns
/// the bytes written.
fn verify(written: &[cab::Written], pkg: &msi::Package) -> Result<u64, String> {
    let mut bytes = 0;
    for w in written {
        let Some(t) = pkg.files.get(&w.name) else { continue };
        let size = w.path.metadata().map_err(|e| format!("{}: {e}", w.path.display()))?.len();
        if size != t.size {
            return Err(format!("{}: {size} bytes, should be {}", w.path.display(), t.size));
        }
        if t.md5.is_some_and(|m| m != w.md5) {
            return Err(format!("{}: damaged (its MD5 is not the installer's)", w.path.display()));
        }
        bytes += size;
    }
    Ok(bytes)
}

/// One cabinet from the archive, unpacked as it is decoded: the decoder on a thread of its own
/// writing into a pipe the cabinet reader reads.
fn stream_cab(archive: &Set, entry: &SetFile, pkg: &msi::Package, progress: &mut dyn FnMut(u64)) -> Result<Vec<cab::Written>, String> {
    let (tx, rx) = sync_channel::<Vec<u8>>(16);
    std::thread::scope(|s| {
        let decoder = s.spawn(move || {
            let mut w = PipeWriter { tx, buf: Vec::with_capacity(PIPE_CHUNK) };
            archive.unpack(entry, &mut w)?;
            w.flush().map_err(|e| e.to_string())
        });
        let reader = PipeReader { rx, cur: Vec::new(), at: 0 };
        let got = cab::extract(reader, &mut |f| pkg.files.get(&f.name).map(|t| t.path.clone()), progress);
        // the reader is gone now: a decoder still writing stops at its next chunk
        let decoded = decoder.join().unwrap_or_else(|_| Err("the decoder stopped".into()));
        // a damaged archive shows in the cabinet as one that ends early: the decoder's error says why
        match (decoded, got) {
            (Err(e), _) if !e.contains(PIPE_CLOSED) => Err(e),
            (_, got) => got,
        }
    })
}

const PIPE_CHUNK: usize = 1 << 20;
const PIPE_CLOSED: &str = "pipe closed";

struct PipeWriter {
    tx: SyncSender<Vec<u8>>,
    buf: Vec<u8>,
}

impl Write for PipeWriter {
    fn write(&mut self, b: &[u8]) -> std::io::Result<usize> {
        self.buf.extend_from_slice(b);
        if self.buf.len() >= PIPE_CHUNK {
            self.flush()?;
        }
        Ok(b.len())
    }
    fn flush(&mut self) -> std::io::Result<()> {
        if self.buf.is_empty() {
            return Ok(());
        }
        let chunk = std::mem::replace(&mut self.buf, Vec::with_capacity(PIPE_CHUNK));
        self.tx.send(chunk).map_err(|_| std::io::Error::other(PIPE_CLOSED))
    }
}

struct PipeReader {
    rx: Receiver<Vec<u8>>,
    cur: Vec<u8>,
    at: usize,
}

impl Read for PipeReader {
    fn read(&mut self, out: &mut [u8]) -> std::io::Result<usize> {
        while self.at == self.cur.len() {
            match self.rx.recv() {
                Ok(next) => (self.cur, self.at) = (next, 0),
                Err(_) => return Ok(0), // the writer is done
            }
        }
        let n = out.len().min(self.cur.len() - self.at);
        out[..n].copy_from_slice(&self.cur[self.at..self.at + n]);
        self.at += n;
        Ok(n)
    }
}

/* --- downloading the set --------------------------------------------------------------------- */

/// Downloads the set into `dir`, carrying on from where an earlier download stopped, each volume
/// checked against its size and SHA-256. Returns the first volume and the steps it took, one a
/// volume; `after` more are to come. A RAR set an earlier launcher downloaded whole is used as it is.
pub fn download(dir: &Path, after: u32, report: &mut dyn FnMut(Progress)) -> Result<(PathBuf, u32), String> {
    std::fs::create_dir_all(dir).map_err(|e| format!("{}: {e}", dir.display()))?;
    if let Some(first) = earlier_set(dir) {
        return Ok((first, 0));
    }
    report(Progress { step: 1, steps: 1 + after, label: "Asking Square Enix for the installer".into(), ..Default::default() });
    let parts = manifest()?;
    let steps = parts.len() as u32 + after;
    let total: u64 = parts.iter().map(|p| p.size).sum();
    let mut before = 0u64;
    for (i, part) in parts.iter().enumerate() {
        let label = format!("Downloading the game ({} of {})", i + 1, parts.len());
        let step = i as u32 + 1;
        let path = dir.join(&part.name);
        let checked = checked_mark(&path);
        if stopped() {
            return Err(STOPPED.into());
        }
        let is_checked = std::fs::read_to_string(&checked).is_ok_and(|c| c == part.sha256);
        if !(is_checked && path.metadata().map(|m| m.len()).ok() == Some(part.size)) {
            let mut tries = 0;
            loop {
                let base = before;
                let r = fetch(part, &path, &mut |got| {
                    report(Progress {
                        step,
                        steps,
                        label: label.clone(),
                        fraction: Some((base + got) as f32 / total as f32),
                        detail: format!("{:.1} of {:.1} GB", (base + got) as f64 / 1e9, total as f64 / 1e9),
                    })
                });
                match r {
                    Ok(()) => break,
                    Err(Fetch::Again(e)) if tries < 5 => {
                        tries += 1;
                        report(Progress { step, steps, label: label.clone(), detail: format!("{e}; trying again"), ..Default::default() });
                        std::thread::sleep(Duration::from_secs(2 << tries));
                    }
                    Err(Fetch::Again(e) | Fetch::Fail(e)) => return Err(e),
                }
            }
            report(Progress { step, steps, label: format!("Checking the download ({} of {})", i + 1, parts.len()), ..Default::default() });
            let sha256 = sha256_of(&path)?;
            if sha256 != part.sha256 {
                let _ = std::fs::remove_file(&path);
                return Err(format!("{}: the download is damaged (SHA-256 {sha256}); it has been removed, try again", part.name));
            }
            std::fs::write(&checked, sha256).map_err(|e| e.to_string())?;
        }
        before += part.size;
    }
    Ok((dir.join(&parts[0].name), parts.len() as u32))
}

fn agent() -> ureq::Agent {
    ureq::Agent::config_builder()
        .timeout_connect(Some(Duration::from_secs(20)))
        .timeout_recv_body(Some(Duration::from_secs(60)))
        .user_agent(AGENT)
        .build()
        .into()
}

/// The parts of the set Square Enix has up.
fn manifest() -> Result<Vec<Part>, String> {
    let show = |e: ureq::Error| format!("Square Enix's download server did not give its file list ({MANIFEST_URL}: {e})");
    let text = agent().get(MANIFEST_URL).call().map_err(show)?.body_mut().read_to_string().map_err(show)?;
    parse_manifest(&text)
}

fn parse_manifest(text: &str) -> Result<Vec<Part>, String> {
    let m: Manifest = serde_json::from_str(text).map_err(|e| format!("Square Enix's file list could not be read: {e}"))?;
    if m.format_version != 1 || m.archive != "tar" || m.compression != "lzms-block" {
        return Err("Square Enix has changed how the installer is packed: the launcher needs an update.".into());
    }
    // the names become files here, and fxpk.rs finds the parts by their numbers
    let stem = m.parts.first().and_then(|p| p.name.strip_suffix(".p01")).unwrap_or_default();
    let plain = !stem.is_empty() && stem.chars().all(|c| c.is_ascii_alphanumeric() || c == '_' || c == '-');
    if !plain || m.parts.iter().enumerate().any(|(i, p)| p.name != format!("{stem}.p{:02}", i + 1)) {
        return Err("Square Enix's file list names parts the launcher does not know.".into());
    }
    Ok(m.parts)
}

/// The RAR set an earlier launcher left in `dir`: its first volume when it is whole. What is left of
/// one that is not is deleted. Only volumes with the launcher's mark, or part-way down, are its own.
fn earlier_set(dir: &Path) -> Option<PathBuf> {
    let first = dir.join(RAR_FIRST);
    let volumes: Vec<PathBuf> = std::iter::once(first.clone()).chain((2..=RAR_PARTS).map(|n| dir.join(format!("FFXIFullSetup_US.part{n}.rar")))).collect();
    if volumes.iter().all(|v| v.is_file() && checked_mark(v).is_file()) {
        return Some(first);
    }
    for v in &volumes {
        let mark = checked_mark(v);
        if mark.is_file() {
            let _ = std::fs::remove_file(v);
            let _ = std::fs::remove_file(mark);
        }
        let _ = std::fs::remove_file(v.with_extension("download"));
    }
    None
}

/// Where a volume is while it comes down.
fn part_way(volume: &Path) -> PathBuf {
    let name = volume.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default();
    volume.with_file_name(format!("{name}.download"))
}

/// Beside a downloaded volume: its checksum, written once it checked out.
fn checked_mark(volume: &Path) -> PathBuf {
    let name = volume.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default();
    volume.with_file_name(format!("{name}.checked"))
}

/// The game and the Viewer, installed (the packages' file sizes: about 15.2 GB).
pub const INSTALLED_BYTES: u64 = 15_200_000_000;

/// The room an install from Square Enix takes at its peak (see install's `consume`), with 1 GB over
/// for the update after it.
pub fn needed_bytes(consume: bool) -> u64 {
    INSTALLED_BYTES + if consume { LARGEST_PART } else { DOWNLOAD_BYTES } + 1_000_000_000
}

/// The free room an install still takes, given what a stopped one left. The volumes it dropped are
/// downloaded again before unpacking goes over the old files, so the whole set and those files are
/// on disk together.
pub fn room_left(consume: bool, left: &Partial) -> u64 {
    let peak = needed_bytes(consume).max(left.unpacked + DOWNLOAD_BYTES);
    peak.saturating_sub(left.unpacked + left.downloaded)
}

/// Bytes free where `path` is (the nearest folder of it that exists); None where that cannot be told.
pub fn free_bytes(path: &Path) -> Option<u64> {
    #[cfg(unix)]
    {
        let mut at = path;
        while !at.exists() {
            at = at.parent()?;
        }
        let c = std::ffi::CString::new(at.as_os_str().to_string_lossy().as_bytes()).ok()?;
        let mut st: libc::statvfs = unsafe { std::mem::zeroed() };
        if unsafe { libc::statvfs(c.as_ptr(), &mut st) } != 0 {
            return None;
        }
        Some(st.f_bavail as u64 * st.f_frsize as u64)
    }
    #[cfg(not(unix))]
    {
        let _ = path;
        None
    }
}

/// How far an install into `root` has come, for one that stopped (the app closed, the phone
/// restarted): the volumes downloaded (whole, and the bytes of one under way), and whether the
/// unpacking had begun. Install again picks up from it.
/// Clears away what a stopped install left: the downloaded set (when this install downloaded it, not
/// the player's own installer) and, if unpacking had begun, everything it unpacked.
pub fn discard(root: &Path, downloaded: bool) {
    if downloaded {
        let _ = std::fs::remove_dir_all(default_download_dir(root));
    }
    if root.join(MARK).exists() {
        let _ = std::fs::remove_dir_all(root);
    } else {
        let _ = std::fs::remove_dir_all(root.join(".xi-setup"));
    }
}

/// Deletes what an install under `root` put there: the root (the game and the PlayOnline Viewer)
/// and the installer set downloaded beside it, whole or in part. Returns the bytes freed.
pub fn remove(root: &Path) -> Result<u64, String> {
    fn size(p: &Path) -> u64 {
        match std::fs::symlink_metadata(p) {
            Ok(m) if m.is_dir() => std::fs::read_dir(p).map(|d| d.flatten().map(|e| size(&e.path())).sum()).unwrap_or(0),
            Ok(m) => m.len(),
            Err(_) => 0,
        }
    }
    let mut freed = 0;
    for dir in [default_download_dir(root), root.to_path_buf()] {
        if !dir.exists() {
            continue;
        }
        freed += size(&dir);
        std::fs::remove_dir_all(&dir).map_err(|e| format!("{}: {e}", dir.display()))?;
    }
    Ok(freed)
}

#[derive(serde::Serialize, Default)]
pub struct Partial {
    pub downloaded: u64,
    /// bytes under the install root, when unpacking had begun
    pub unpacked: u64,
    pub unpacking: bool,
}

pub fn partial(root: &Path) -> Partial {
    let dir = default_download_dir(root);
    let is_part = |name: &str| {
        let name = name.strip_suffix(".download").unwrap_or(name);
        name.rsplit_once(".p").is_some_and(|(_, n)| n.len() == 2 && n.bytes().all(|c| c.is_ascii_digit()))
    };
    let downloaded = std::fs::read_dir(dir)
        .into_iter()
        .flatten()
        .flatten()
        .filter(|e| is_part(&e.file_name().to_string_lossy()))
        .filter_map(|e| e.metadata().ok())
        .map(|m| m.len())
        .sum();
    let unpacking = root.join(MARK).exists();
    let unpacked = if unpacking { crate::installs::size(root) } else { 0 };
    Partial { downloaded, unpacked, unpacking }
}

enum Fetch {
    /// worth another try (the connection dropped): what has come so far stays
    Again(String),
    Fail(String),
}

/// One volume into `path`, carrying on from what an earlier try left when the server takes a range
/// (it does not always: then it starts over).
fn fetch(part: &Part, path: &Path, on: &mut dyn FnMut(u64)) -> Result<(), Fetch> {
    let url = format!("{}{}", MANIFEST_URL.trim_end_matches("manifest_us.json"), part.name);
    let tmp = part_way(path);
    let have = tmp.metadata().map(|m| m.len()).unwrap_or(0).min(part.size);
    let mut req = agent().get(&url);
    if have > 0 {
        req = req.header("Range", &format!("bytes={have}-"));
    }
    let mut r = req.call().map_err(|e| Fetch::Again(format!("{url}: {e}")))?;
    let resumed = r.status().as_u16() == 206
        && r.headers().get("content-range").and_then(|v| v.to_str().ok()).is_some_and(|v| v.starts_with(&format!("bytes {have}-")));
    let mut got = if resumed { have } else { 0 };
    let mut f = std::fs::OpenOptions::new()
        .create(true)
        .write(true)
        .append(resumed)
        .truncate(!resumed)
        .open(&tmp)
        .map_err(|e| Fetch::Fail(format!("{}: {e}", tmp.display())))?;
    let mut body = r.body_mut().as_reader();
    let mut buf = vec![0u8; 1 << 20];
    let mut last = std::time::Instant::now();
    loop {
        if stopped() {
            return Err(Fetch::Fail(STOPPED.into()));
        }
        let n = body.read(&mut buf).map_err(|e| Fetch::Again(format!("{url}: {e}")))?;
        if n == 0 {
            break;
        }
        f.write_all(&buf[..n]).map_err(|e| Fetch::Fail(format!("{}: {e}", tmp.display())))?;
        got += n as u64;
        if got > part.size {
            let _ = std::fs::remove_file(&tmp);
            return Err(Fetch::Fail(format!("{url}: bigger than it should be")));
        }
        if last.elapsed() > Duration::from_millis(250) {
            last = std::time::Instant::now();
            on(got);
        }
    }
    drop(f);
    if got != part.size {
        return Err(Fetch::Again(format!("{url}: the connection closed at {got} of {} bytes", part.size)));
    }
    std::fs::rename(&tmp, path).map_err(|e| Fetch::Fail(format!("{}: {e}", path.display())))
}

fn sha256_of(path: &Path) -> Result<String, String> {
    let mut f = std::fs::File::open(path).map_err(|e| format!("{}: {e}", path.display()))?;
    let mut h = sha2::Sha256::new();
    let mut buf = vec![0u8; 1 << 20];
    loop {
        if stopped() {
            return Err(STOPPED.into());
        }
        let n = f.read(&mut buf).map_err(|e| e.to_string())?;
        if n == 0 {
            break;
        }
        h.update(&buf[..n]);
    }
    Ok(h.finalize().iter().map(|b| format!("{b:02x}")).collect())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn pipe_carries_bytes_in_order() {
        let (tx, rx) = sync_channel(2);
        let t = std::thread::spawn(move || {
            let mut w = PipeWriter { tx, buf: Vec::new() };
            for i in 0..3_000_000u32 {
                w.write_all(&[(i % 251) as u8]).unwrap();
            }
            w.flush().unwrap();
        });
        let mut all = Vec::new();
        PipeReader { rx, cur: Vec::new(), at: 0 }.read_to_end(&mut all).unwrap();
        t.join().unwrap();
        assert_eq!(all.len(), 3_000_000);
        assert!(all.iter().enumerate().all(|(i, &b)| b == (i % 251) as u8));
    }

    /// The whole install from a real set of either kind (XI_TEST_SET: its first volume) into
    /// XI_TEST_ROOT. Writes about 15 GB. XI_TEST_CONSUME=1 deletes the set as it goes, as on a phone:
    ///   XI_TEST_SET=~/Downloads/FFXI_US.p01 XI_TEST_ROOT=/tmp/PlayOnline cargo test --release real_install -- --ignored --nocapture
    #[test]
    #[ignore]
    fn real_install() {
        let first = PathBuf::from(std::env::var("XI_TEST_SET").expect("XI_TEST_SET"));
        let root = PathBuf::from(std::env::var("XI_TEST_ROOT").expect("XI_TEST_ROOT"));
        let started = std::time::Instant::now();
        let mut last = String::new();
        let game = install(&first, &root, 1, 4, std::env::var("XI_TEST_CONSUME").is_ok(), &mut |p| {
            let line = format!("[{}/{}] {} {}", p.step, p.steps, p.label, p.fraction.map_or(String::new(), |f| format!("{:.0}%", f * 100.0)));
            if line != last {
                eprintln!("{line}  {}", p.detail);
                last = line;
            }
        })
        .unwrap();
        println!("installed {} in {:.0} s", game.display(), started.elapsed().as_secs_f64());
        assert!(game.join("FFXiMain.dll").is_file());
    }

    #[test]
    fn a_stopped_unpack_is_unfinished_until_its_mark_goes() {
        let root = std::env::temp_dir().join(format!("gf-unfinished-{}", std::process::id())).join("PlayOnline");
        let game = game_dir(&root);
        std::fs::create_dir_all(&game).unwrap();
        std::fs::write(game.join("FFXiMain.dll"), [0u8; 10]).unwrap();
        std::fs::write(root.join(MARK), b"").unwrap();
        assert!(unfinished(&game));
        std::fs::remove_file(root.join(MARK)).unwrap();
        assert!(!unfinished(&game));
        assert!(!unfinished(Path::new("")), "no folder is not an install");
        let _ = std::fs::remove_dir_all(root.parent().unwrap());
    }

    #[test]
    fn a_stopped_install_needs_only_the_room_it_has_not_taken() {
        let set = DOWNLOAD_BYTES;
        let left = |downloaded, unpacked| Partial { downloaded, unpacked, unpacking: unpacked > 0 };
        assert_eq!(room_left(true, &left(0, 0)), needed_bytes(true));
        assert_eq!(room_left(true, &left(set, 0)), needed_bytes(true) - set);
        assert_eq!(room_left(true, &left(set, 2_000_000_000)), needed_bytes(true) - set - 2_000_000_000);
        // nearly done, its volumes dropped: they all come down again beside the unpacked files
        assert_eq!(room_left(true, &left(0, 14_000_000_000)), set);
        assert_eq!(room_left(true, &left(set, 14_000_000_000)), 0);
    }

    #[test]
    fn unpacked_bytes_count_only_while_the_mark_is_there() {
        let base = std::env::temp_dir().join(format!("gf-unpacked-{}", std::process::id()));
        let root = base.join("PlayOnline");
        std::fs::create_dir_all(game_dir(&root)).unwrap();
        std::fs::write(game_dir(&root).join("FFXiMain.dll"), [0u8; 100]).unwrap();
        assert_eq!(partial(&root).unpacked, 0);
        std::fs::write(root.join(MARK), b"").unwrap();
        assert_eq!(partial(&root).unpacked, 100);
        let _ = std::fs::remove_dir_all(&base);
    }

    #[test]
    fn removing_takes_the_install_and_the_download_and_nothing_beside_them() {
        let base = std::env::temp_dir().join(format!("gf-remove-{}", std::process::id()));
        let root = base.join("PlayOnline");
        std::fs::create_dir_all(game_dir(&root)).unwrap();
        std::fs::write(game_dir(&root).join("FFXiMain.dll"), [0u8; 100]).unwrap();
        std::fs::create_dir_all(default_download_dir(&root)).unwrap();
        std::fs::write(default_download_dir(&root).join("FFXI_US.p01.download"), [0u8; 50]).unwrap();
        std::fs::create_dir_all(base.join("DATs")).unwrap();
        assert_eq!(partial(&root).downloaded, 50);
        assert_eq!(remove(&root).unwrap(), 150);
        assert!(!root.exists() && !default_download_dir(&root).exists());
        assert!(base.join("DATs").exists(), "the player's own folders stay");
        assert_eq!(remove(&root).unwrap(), 0, "nothing there is fine");
        let _ = std::fs::remove_dir_all(&base);
    }

    /// Downloads the set as the launcher does into XI_TEST_DOWNLOAD (6.8 GB, or what is not there yet):
    ///   XI_TEST_DOWNLOAD=/tmp/set cargo test --release real_download -- --ignored --nocapture
    #[test]
    #[ignore]
    fn real_download() {
        let dir = PathBuf::from(std::env::var("XI_TEST_DOWNLOAD").expect("XI_TEST_DOWNLOAD"));
        let mut last = String::new();
        let (first, took) = download(&dir, 4, &mut |p| {
            let line = format!("[{}/{}] {} {}", p.step, p.steps, p.label, p.detail);
            if line != last {
                eprintln!("{line}");
                last = line;
            }
        })
        .unwrap();
        inspect(&first).unwrap();
        assert_eq!(took as usize, fxpk::volumes(&first).len());
    }

    #[test]
    fn manifests() {
        let text = |format: u32, second: &str| {
            format!(
                r#"{{"formatVersion": {format}, "archive": "tar", "compression": "lzms-block", "parts": [
                {{"index": 1, "name": "FFXI_US.p01", "size": 5, "sha256": "aa"}}, {{"index": 2, "name": "{second}", "size": 6, "sha256": "bb"}}]}}"#
            )
        };
        assert_eq!(parse_manifest(&text(1, "FFXI_US.p02")).unwrap()[1].size, 6);
        assert!(parse_manifest(&text(2, "FFXI_US.p02")).is_err());
        assert!(parse_manifest(&text(1, "../FFXI_US.p02")).is_err());
        assert!(parse_manifest("<html>").is_err());
    }

    #[test]
    fn an_earlier_launchers_rar_set_is_used_whole_and_cleared_in_part() {
        let dir = std::env::temp_dir().join(format!("gf-earlier-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let first = dir.join(RAR_FIRST);
        let mut volumes = vec![first.clone()];
        volumes.extend((2..=RAR_PARTS).map(|n| dir.join(format!("FFXIFullSetup_US.part{n}.rar"))));
        for v in &volumes {
            std::fs::write(v, b"x").unwrap();
            std::fs::write(checked_mark(v), b"x").unwrap();
        }
        assert_eq!(earlier_set(&dir), Some(first.clone()));
        std::fs::remove_file(&volumes[4]).unwrap();
        std::fs::remove_file(checked_mark(&volumes[1])).unwrap();
        assert_eq!(earlier_set(&dir), None);
        assert!(!first.exists() && volumes[1].exists(), "one without the launcher's mark is the player's");
        let _ = std::fs::remove_dir_all(&dir);
    }
}
