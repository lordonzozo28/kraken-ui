//! The mods built into the game (xi-on-anything docs/mods.md), for the Addons view's Mods tab.
//!
//! Which ones a client has comes from the `mods` array of `host64 --features`, and on a phone from
//! the app's game library, which gives the same array. Their switches are in mods.cfg in the data
//! folder, which every account's game shares.
use std::collections::HashMap;
use std::fs;
use std::path::{Path, PathBuf};

use serde::{Deserialize, Serialize};

/// The sections of mods.cfg that hold switches, with the values for on and off.
const SECTIONS: [(&str, &str, &str); 2] = [("mods", "on", "off"), ("touch", "1", "0")];

#[derive(Serialize, Deserialize, Clone, Debug, PartialEq)]
pub struct Mod {
    /// "mods": loads with the game. "touch": replaces a part of its interface.
    pub section: String,
    pub key: String,
    pub title: String,
    #[serde(default)]
    pub about: String,
    /// from the client: what it is with no line in mods.cfg. To the window: what it is.
    pub on: bool,
    /// why this client does not have it, or empty
    #[serde(default)]
    pub why: String,
}

#[derive(Deserialize)]
struct Features {
    mods: Vec<Mod>,
}

fn cfg_path(data: &Path) -> PathBuf {
    data.join("mods.cfg")
}

/// (section, key) -> value
fn read_cfg(text: &str) -> HashMap<(String, String), String> {
    let mut section = "";
    let mut out = HashMap::new();
    for line in text.lines() {
        if let Some(name) = header(line) {
            section = name;
        } else if let Some((k, v)) = setting(line) {
            out.insert((section.to_string(), k.to_string()), v.to_string());
        }
    }
    out
}

fn header(line: &str) -> Option<&str> {
    line.strip_prefix('[').and_then(|l| l.split_once(']')).map(|(name, _)| name)
}

fn setting(line: &str) -> Option<(&str, &str)> {
    line.split_once('=').filter(|_| !line.starts_with(['#', ';']))
}

/// As the game reads a switch: "off" turns a mod off, 0 turns a touch mod off.
fn is_on(section: &str, value: &str) -> bool {
    match section {
        "touch" => value.trim().parse::<i64>().is_ok_and(|n| n != 0),
        _ => value != "off",
    }
}

fn merge(json: &str, cfg: &str) -> Option<Vec<Mod>> {
    let mut mods = serde_json::from_str::<Features>(json.trim()).ok()?.mods;
    let cfg = read_cfg(cfg);
    for m in &mut mods {
        if let Some(v) = cfg.get(&(m.section.clone(), m.key.clone())) {
            m.on = is_on(&m.section, v);
        }
    }
    touch_group(&mut mods, &cfg);
    Some(mods)
}

/// The "touch" mod switches all the touch mods. As the game has it: with no line of its own it is
/// on when one of them is, and with none of them picked it brings them all.
fn touch_group(mods: &mut [Mod], cfg: &HashMap<(String, String), String>) {
    let picked = mods.iter().any(|m| m.section == "touch" && m.on);
    let Some(group) = mods.iter_mut().find(|m| m.section == "mods" && m.key == "touch") else { return };
    if !cfg.contains_key(&("mods".into(), "touch".into())) {
        group.on = picked;
    }
    if group.on && !picked {
        mods.iter_mut().filter(|m| m.section == "touch").for_each(|m| m.on = true);
    }
}

/// The mods of the client at `host`, or None when it does not list them.
pub fn list(host: &Path, data: &Path) -> Option<Vec<Mod>> {
    let json = host.exists().then(|| crate::gfx::features(host)).flatten()?;
    merge(&json, &fs::read_to_string(cfg_path(data)).unwrap_or_default())
}

/// The mods of the phone's game library `lib` (a name or path, as dlopen takes it), or None when it
/// does not list them.
#[cfg(any(target_os = "android", target_os = "ios"))]
pub fn list_library(lib: &Path, data: &Path) -> Option<Vec<Mod>> {
    let json = library_json(lib)?;
    merge(&json, &fs::read_to_string(cfg_path(data)).unwrap_or_default())
}

/// What the library's xi_mods_json (host64.c) writes. It only reads, so a game played later in the
/// same library starts as if this had not run.
#[cfg(any(target_os = "android", target_os = "ios"))]
fn library_json(lib: &Path) -> Option<String> {
    use std::ffi::{c_char, c_int, CString};
    type ModsJson = unsafe extern "C" fn(*mut c_char, c_int) -> c_int;

    let path = CString::new(lib.to_string_lossy().as_bytes()).ok()?;
    let mut buf = vec![0u8; 64 << 10];
    let n = unsafe {
        let handle = libc::dlopen(path.as_ptr(), libc::RTLD_NOW | libc::RTLD_LOCAL);
        if handle.is_null() {
            return None;
        }
        let f = libc::dlsym(handle, c"xi_mods_json".as_ptr());
        if f.is_null() {
            return None;
        }
        std::mem::transmute::<*mut libc::c_void, ModsJson>(f)(buf.as_mut_ptr().cast(), buf.len() as c_int)
    };
    buf.truncate(usize::try_from(n).ok()?);
    String::from_utf8(buf).ok()
}

/// mods.cfg with one value changed. The other lines stay as they are.
fn with(text: &str, section: &str, key: &str, value: &str) -> String {
    let mut lines: Vec<String> = Vec::new();
    let mut inside = false;
    let mut found = false;
    let mut end = None; // after the section's last line that is not blank
    for line in text.lines() {
        if let Some(name) = header(line) {
            inside = name == section;
        }
        if inside && setting(line).is_some_and(|(k, _)| k == key) {
            lines.push(format!("{key}={value}"));
            found = true;
        } else {
            lines.push(line.to_string());
        }
        if inside && !line.trim().is_empty() {
            end = Some(lines.len());
        }
    }
    match end {
        _ if found => {}
        Some(at) => lines.insert(at, format!("{key}={value}")),
        None => {
            if !lines.is_empty() {
                lines.push(String::new());
            }
            lines.push(format!("[{section}]"));
            lines.push(format!("{key}={value}"));
        }
    }
    lines.join("\n") + "\n"
}

/// A mod's switch, set.
#[derive(Deserialize)]
pub struct Switch {
    pub section: String,
    pub key: String,
    pub on: bool,
}

/// Turns mods on or off from the game's next start.
pub fn enable(data: &Path, switches: &[Switch]) -> Result<(), String> {
    let path = cfg_path(data);
    let text = match fs::read_to_string(&path) {
        Err(e) if e.kind() != std::io::ErrorKind::NotFound => return Err(format!("Cannot read {}: {e}", path.display())),
        r => r.unwrap_or_default(),
    };
    let mut out = text;
    for Switch { section, key, on } in switches {
        let plain = !key.is_empty() && key.chars().all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == '_');
        let values = SECTIONS.iter().find(|(s, ..)| s == section).filter(|_| plain);
        let (_, yes, no) = values.ok_or_else(|| format!("No mod {key}."))?;
        out = with(&out, section, key, if *on { yes } else { no });
    }
    fs::create_dir_all(data).map_err(|e| e.to_string())?;
    let tmp = path.with_extension("cfg.launcher");
    fs::write(&tmp, out).map_err(|e| e.to_string())?;
    fs::rename(&tmp, &path).map_err(|e| e.to_string())
}

#[cfg(test)]
mod tests {
    use super::*;

    const JSON: &str = r#"{"features": [], "mods": [
        {"section": "mods", "key": "mapbox", "title": "Map box", "about": "A map.", "on": true, "why": ""},
        {"section": "mods", "key": "timers", "title": "Timers", "about": "", "on": true, "why": "no site"},
        {"section": "touch", "key": "chat", "title": "Chat", "about": "", "on": false, "why": ""}]}"#;

    fn on(cfg: &str) -> Vec<bool> {
        merge(JSON, cfg).unwrap().iter().map(|m| m.on).collect()
    }

    #[test]
    fn the_switches_come_from_mods_cfg() {
        assert_eq!(on(""), [true, true, false]);
        assert_eq!(on("[mods]\nmapbox=off\n\n[touch]\nchat=1\n"), [false, true, true]);
        // a key of the same name in another section is not the switch
        assert_eq!(on("[chat]\nchat=1\nmapbox=off\n"), [true, true, false]);
        assert_eq!(on("[mods]\r\nmapbox=off\r\n"), [false, true, false]);
        assert!(merge(r#"{"features": []}"#, "").is_none(), "an older client lists none");
    }

    #[test]
    fn the_touch_mods_are_one_group() {
        let json = JSON.replace(
            r#"{"section": "touch""#,
            r#"{"section": "mods", "key": "touch", "title": "Touch UI", "on": false},
               {"section": "touch", "key": "party", "title": "Party", "on": false},
               {"section": "touch""#,
        );
        // the group, then its two parts
        let on = |cfg: &str| merge(&json, cfg).unwrap()[2..].iter().map(|m| m.on).collect::<Vec<_>>();
        assert_eq!(on(""), [false, false, false]);
        assert_eq!(on("[touch]\nchat=1\n"), [true, false, true], "a file from before the group");
        assert_eq!(on("[touch]\nchat=1\n[mods]\ntouch=off\n"), [false, false, true]);
        assert_eq!(on("[touch]\nchat=0\n[mods]\ntouch=on\n"), [true, true, true]);
        assert_eq!(on("[touch]\nchat=1\n[mods]\ntouch=on\n"), [true, false, true]);
    }

    #[test]
    fn a_change_keeps_the_rest() {
        assert_eq!(with("", "mods", "mapbox", "off"), "[mods]\nmapbox=off\n");
        let text = "[mapbox]\non=1\n\n[mods]\ntimers=off\n\n[touch]\nchat=1\n";
        assert_eq!(
            with(text, "mods", "mapbox", "off"),
            "[mapbox]\non=1\n\n[mods]\ntimers=off\nmapbox=off\n\n[touch]\nchat=1\n"
        );
        assert_eq!(with(text, "touch", "chat", "0"), text.replace("chat=1", "chat=0"));
    }

    #[test]
    fn only_a_mods_own_switch_is_written() {
        let dir = std::env::temp_dir().join(format!("xi-mods-test-{}", std::process::id()));
        let set = |section: &str, key: &str, on| Switch { section: section.into(), key: key.into(), on };
        enable(&dir, &[set("touch", "chat", true), set("mods", "mapbox", false)]).unwrap();
        assert_eq!(fs::read_to_string(cfg_path(&dir)).unwrap(), "[touch]\nchat=1\n\n[mods]\nmapbox=off\n");
        assert!(enable(&dir, &[set("minimap", "shown", false)]).is_err());
        assert!(enable(&dir, &[set("mods", "timers", false), set("mods", "a=b\n[x]", true)]).is_err());
        assert!(!fs::read_to_string(cfg_path(&dir)).unwrap().contains("timers"), "all or nothing");
        fs::remove_dir_all(&dir).unwrap();
    }
}
