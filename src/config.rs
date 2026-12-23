use crate::bind::BindCollection;
use std::io::Write;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::sync::OnceLock;
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::{SystemTime, UNIX_EPOCH};
use thiserror::Error;

const COLLECT_SCRIPT: &str = include_str!("lua/collect_binds.lua");
const CONFIG_ENV: &str = "HYPRBINDS_CONFIG";

static CONFIG_OVERRIDE: OnceLock<PathBuf> = OnceLock::new();
static TEMP_SEQ: AtomicU64 = AtomicU64::new(0);

#[derive(Debug, Error)]
pub enum ConfigError {
    #[error("could not determine Hyprland config path")]
    MissingConfigPath,
    #[error("config not found: {0}")]
    NotFound(PathBuf),
    #[error("failed to create temporary collector script: {0}")]
    TempScript(std::io::Error),
    #[error("failed to run lua collector: {0}")]
    Spawn(std::io::Error),
    #[error("lua collector exited with status {status}: {stderr}")]
    CollectorFailed { status: i32, stderr: String },
    #[error("failed to parse collector output: {0}")]
    Parse(#[from] serde_json::Error),
    #[error("failed to read classic config: {0}")]
    Io(#[from] std::io::Error),
    #[error("{0}")]
    Conf(String),
}

/// Record a `--config` path for the rest of the process.
pub fn set_config_override(path: PathBuf) {
    let _ = CONFIG_OVERRIDE.set(path);
}

/// XDG discovery: prefer `~/.config/hypr/hyprland.lua` when it exists,
/// otherwise fall back to `~/.config/hypr/hyprland.conf`. If neither exists,
/// keep the Lua path so existing setups still get a stable default.
pub fn xdg_config_path() -> Option<PathBuf> {
    discover_xdg_config(dirs::config_dir())
}

pub fn discover_xdg_config(config_dir: Option<PathBuf>) -> Option<PathBuf> {
    let dir = config_dir?.join("hypr");
    let lua = dir.join("hyprland.lua");
    if lua.is_file() {
        return Some(lua);
    }
    let conf = dir.join("hyprland.conf");
    if conf.is_file() {
        return Some(conf);
    }
    Some(lua)
}

/// Resolve the Hyprland entry file (`.lua` or `.conf`).
///
/// Order: CLI `--config`, `HYPRBINDS_CONFIG`, then [`xdg_config_path`].
pub fn default_config_path() -> Option<PathBuf> {
    resolve_config_path(
        CONFIG_OVERRIDE.get().map(PathBuf::as_path),
        std::env::var(CONFIG_ENV).ok().as_deref(),
        xdg_config_path(),
    )
}

pub fn resolve_config_path(
    cli: Option<&Path>,
    env: Option<&str>,
    xdg: Option<PathBuf>,
) -> Option<PathBuf> {
    if let Some(path) = cli {
        return Some(absolutize(path));
    }
    if let Some(raw) = env {
        let trimmed = raw.trim();
        if !trimmed.is_empty() {
            return Some(absolutize(Path::new(trimmed)));
        }
    }
    xdg
}

fn absolutize(path: &Path) -> PathBuf {
    if path.is_absolute() {
        return path.to_path_buf();
    }
    std::env::current_dir()
        .map(|cwd| cwd.join(path))
        .unwrap_or_else(|_| path.to_path_buf())
}

pub fn load_binds(config_path: Option<PathBuf>) -> Result<BindCollection, ConfigError> {
    let path = config_path
        .or_else(default_config_path)
        .ok_or(ConfigError::MissingConfigPath)?;

    if !path.is_file() {
        return Err(ConfigError::NotFound(path));
    }

    if crate::conf::is_conf_path(&path) {
        return crate::conf::collect(&path).map_err(ConfigError::Conf);
    }

    let mut script = tempfile("hyprbinds-collect-", ".lua")?;
    script
        .file
        .write_all(COLLECT_SCRIPT.as_bytes())
        .map_err(ConfigError::TempScript)?;
    script.file.flush().map_err(ConfigError::TempScript)?;

    let output = Command::new("lua")
        .arg(&script.path)
        .arg(&path)
        .output()
        .map_err(ConfigError::Spawn)?;

    // Keep the temp file until the command finishes.
    drop(script);

    if !output.status.success() {
        return Err(ConfigError::CollectorFailed {
            status: output.status.code().unwrap_or(-1),
            stderr: String::from_utf8_lossy(&output.stderr).trim().to_string(),
        });
    }

    let collection: BindCollection = serde_json::from_slice(&output.stdout)?;
    Ok(collection)
}

struct TempScript {
    path: PathBuf,
    file: std::fs::File,
}

impl Drop for TempScript {
    fn drop(&mut self) {
        let _ = std::fs::remove_file(&self.path);
    }
}

fn tempfile(prefix: &str, suffix: &str) -> Result<TempScript, ConfigError> {
    let seq = TEMP_SEQ.fetch_add(1, Ordering::Relaxed);
    let nanos = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_nanos())
        .unwrap_or(0);
    let name = format!("{prefix}{}-{nanos}-{seq}{suffix}", std::process::id());
    let path = std::env::temp_dir().join(name);
    let file = std::fs::OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(&path)
        .map_err(ConfigError::TempScript)?;
    Ok(TempScript { path, file })
}

#[cfg(test)]
pub(crate) mod tests {
    use super::*;
    use std::fs;
    use std::path::Path;

    pub(crate) struct Fixture {
        pub dir: PathBuf,
        pub entry: PathBuf,
        pub binds: PathBuf,
        pub monitors: PathBuf,
    }

    impl Drop for Fixture {
        fn drop(&mut self) {
            let _ = fs::remove_dir_all(&self.dir);
        }
    }

    pub(crate) fn write_multifile_fixture() -> Fixture {
        let unique = format!(
            "hyprbind-fixture-{}-{}",
            std::process::id(),
            SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        );
        let dir = std::env::temp_dir().join(&unique);
        fs::create_dir_all(&dir).unwrap();
        let entry = dir.join("hyprland.lua");
        let binds = dir.join(format!("binds_{unique}.lua"));
        let monitors = dir.join(format!("monitors_{unique}.lua"));
        let binds_mod = binds.file_stem().unwrap().to_string_lossy();
        let monitors_mod = monitors.file_stem().unwrap().to_string_lossy();
        fs::write(
            &entry,
            format!(
                "-- entry config\nrequire(\"{binds_mod}\")\nrequire(\"{monitors_mod}\")\nhl.bind(\"SUPER + Return\", hl.dsp.exec_cmd(\"kitty\"))\n"
            ),
        )
        .unwrap();
        fs::write(
            &binds,
            "-- binds module\nhl.bind(\"SUPER + Q\", hl.dsp.window.close())\n",
        )
        .unwrap();
        fs::write(
            &monitors,
            concat!(
                "-- monitors module\n",
                "hl.monitor({ output = \"DP-1\", mode = \"1920x1080@60\", position = \"0x0\", scale = 1 })\n",
                "hl.device({ name = \"epic-mouse\", sensitivity = -0.5 })\n",
                "hl.workspace_rule({ workspace = \"1\", monitor = \"DP-1\" })\n",
                "hl.animation({ leaf = \"windows\", enabled = true, speed = 4, bezier = \"default\" })\n",
                "hl.gesture({ fingers = 3, direction = \"horizontal\", action = \"workspace\" })\n",
            ),
        )
        .unwrap();
        Fixture {
            dir,
            entry,
            binds,
            monitors,
        }
    }

    fn assert_source(path: &str, expected: &Path, line: u32, label: &str) {
        let actual = Path::new(path);
        assert_eq!(
            actual, expected,
            "{label} source_file should be the user Lua file, got {path}"
        );
        assert!(
            !path.contains("hyprbinds-collect-"),
            "{label} attributed to the temporary collector: {path}"
        );
        let text = fs::read_to_string(expected).unwrap();
        let got = text
            .lines()
            .nth((line as usize).saturating_sub(1))
            .unwrap_or("");
        assert!(
            !got.trim().is_empty(),
            "{label} line {line} is empty in {}",
            expected.display()
        );
    }

    #[test]
    fn resolve_prefers_cli_then_env_then_xdg() {
        let xdg = Some(PathBuf::from("/xdg/hyprland.lua"));
        assert_eq!(
            resolve_config_path(
                Some(Path::new("/cli/hyprland.lua")),
                Some("/env/hyprland.lua"),
                xdg.clone()
            ),
            Some(PathBuf::from("/cli/hyprland.lua"))
        );
        assert_eq!(
            resolve_config_path(None, Some("/env/hyprland.lua"), xdg.clone()),
            Some(PathBuf::from("/env/hyprland.lua"))
        );
        assert_eq!(
            resolve_config_path(None, Some("  "), xdg.clone()),
            xdg.clone()
        );
        assert_eq!(resolve_config_path(None, None, xdg.clone()), xdg);
    }

    #[test]
    fn discover_prefers_lua_then_conf() {
        let unique = format!(
            "hyprbind-discover-{}-{}",
            std::process::id(),
            SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        );
        let root = std::env::temp_dir().join(&unique);
        let hypr = root.join("hypr");
        fs::create_dir_all(&hypr).unwrap();
        let lua = hypr.join("hyprland.lua");
        let conf = hypr.join("hyprland.conf");

        fs::write(&conf, "bind = SUPER, Q, killactive,\n").unwrap();
        assert_eq!(discover_xdg_config(Some(root.clone())), Some(conf.clone()));

        fs::write(&lua, "-- lua\n").unwrap();
        assert_eq!(discover_xdg_config(Some(root.clone())), Some(lua));

        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn collector_attributes_multifile_sources() {
        let fixture = write_multifile_fixture();
        let mut collection = load_binds(Some(fixture.entry.clone())).expect("collect fixture");
        collection.finalize();

        assert!(
            collection.error.is_none(),
            "collector error: {:?}",
            collection.error
        );
        assert_eq!(collection.binds.len(), 2);
        assert_eq!(collection.monitors.len(), 1);
        assert_eq!(collection.devices.len(), 1);
        assert_eq!(collection.workspace_rules.len(), 1);
        assert_eq!(collection.animations.len(), 1);
        assert_eq!(collection.gestures.len(), 1);

        let entry_bind = collection
            .binds
            .iter()
            .find(|b| b.keys.contains("Return"))
            .expect("entry bind");
        assert_source(
            &entry_bind.source_file,
            &fixture.entry,
            entry_bind.source_line,
            "entry bind",
        );
        assert_eq!(entry_bind.source_line, 4);

        let module_bind = collection
            .binds
            .iter()
            .find(|b| b.keys.contains("Q"))
            .expect("module bind");
        assert_source(
            &module_bind.source_file,
            &fixture.binds,
            module_bind.source_line,
            "module bind",
        );
        assert_eq!(module_bind.source_line, 2);

        let monitor = &collection.monitors[0];
        assert_source(
            &monitor.source_file,
            &fixture.monitors,
            monitor.source_line,
            "monitor",
        );
        assert_eq!(monitor.source_line, 2);

        let device = &collection.devices[0];
        assert_source(
            &device.source_file,
            &fixture.monitors,
            device.source_line,
            "device",
        );
        assert_eq!(device.source_line, 3);

        let workspace = &collection.workspace_rules[0];
        assert_source(
            &workspace.source_file,
            &fixture.monitors,
            workspace.source_line,
            "workspace rule",
        );
        assert_eq!(workspace.source_line, 4);

        let animation = &collection.animations[0];
        assert_source(
            &animation.source_file,
            &fixture.monitors,
            animation.source_line,
            "animation",
        );
        assert_eq!(animation.source_line, 5);

        let gesture = &collection.gestures[0];
        assert_source(
            &gesture.source_file,
            &fixture.monitors,
            gesture.source_line,
            "gesture",
        );
        assert_eq!(gesture.source_line, 6);

        let files: Vec<_> = collection
            .files
            .iter()
            .map(|p| p.file_name().unwrap().to_string_lossy().into_owned())
            .collect();
        assert!(files.iter().any(|n| n == "hyprland.lua"));
        assert!(files.iter().any(|n| n.starts_with("binds_")));
        assert!(files.iter().any(|n| n.starts_with("monitors_")));
    }
}
