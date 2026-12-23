//! Classic `hyprland.conf` support: discovery helpers, `source =` resolution,
//! collection into [`BindCollection`], and health diagnostics.

mod action;
mod parse;
mod write;

use std::path::{Path, PathBuf};

pub use parse::{ConfDiagnostic, ConfReport, collect, validate};
pub use write::*;

/// True when `path` uses the classic Hyprland `.conf` extension.
pub fn is_conf_path(path: &Path) -> bool {
    path.extension()
        .and_then(|ext| ext.to_str())
        .is_some_and(|ext| ext.eq_ignore_ascii_case("conf"))
}

/// Expand a leading `~/` using the current user's home directory.
pub fn expand_home(raw: &str) -> PathBuf {
    let raw = raw.trim();
    if raw == "~" {
        return dirs::home_dir().unwrap_or_else(|| PathBuf::from("~"));
    }
    if let Some(rest) = raw.strip_prefix("~/")
        && let Some(home) = dirs::home_dir()
    {
        return home.join(rest);
    }
    PathBuf::from(raw)
}

/// Resolve a `source =` target relative to the file that declared it.
pub fn resolve_source_path(from_file: &Path, raw: &str) -> PathBuf {
    let expanded = expand_home(raw);
    if expanded.is_absolute() {
        return expanded;
    }
    from_file
        .parent()
        .unwrap_or_else(|| Path::new("."))
        .join(expanded)
}

/// Collect the entry `.conf` plus every reachable `source =` target.
pub fn collect_source_files(entry: &Path) -> Vec<PathBuf> {
    parse::collect_source_files(entry)
}

#[cfg(test)]
pub(crate) mod tests {
    use super::*;
    use std::fs;
    use std::time::{SystemTime, UNIX_EPOCH};

    pub(crate) struct ConfFixture {
        pub dir: PathBuf,
        pub entry: PathBuf,
        pub binds: PathBuf,
        pub look: PathBuf,
    }

    impl Drop for ConfFixture {
        fn drop(&mut self) {
            let _ = fs::remove_dir_all(&self.dir);
        }
    }

    pub(crate) fn write_multifile_conf_fixture() -> ConfFixture {
        let unique = format!(
            "hyprbind-conf-fixture-{}-{}",
            std::process::id(),
            SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        );
        let dir = std::env::temp_dir().join(&unique);
        fs::create_dir_all(dir.join("conf.d")).unwrap();
        let entry = dir.join("hyprland.conf");
        let binds = dir.join("conf.d").join("binds.conf");
        let look = dir.join("look.conf");

        fs::write(
            &entry,
            concat!(
                "# entry classic config\n",
                "$mod = SUPER\n",
                "$terminal = kitty\n",
                "source = conf.d/*.conf\n",
                "source = look.conf\n",
                "monitor = DP-1, 1920x1080@60, 0x0, 1\n",
                "exec-once = waybar\n",
                "env = XCURSOR_SIZE,24\n",
            ),
        )
        .unwrap();
        fs::write(
            &binds,
            concat!(
                "# binds module\n",
                "bind = $mod, Return, exec, $terminal\n",
                "binde = , XF86AudioRaiseVolume, exec, wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%+\n",
                "bindl = $mod, Escape, exec, hyprlock\n",
                "bindr = SUPER, SUPER_L, exec, pkill wofi\n",
                "bindm = $mod, mouse:272, movewindow\n",
                "bindd = $mod, Q, Close window, killactive,\n",
                "submap = resize\n",
                "bind = , right, resizeactive, 10 0\n",
                "bind = , escape, submap, reset\n",
                "submap = reset\n",
            ),
        )
        .unwrap();
        fs::write(
            &look,
            concat!(
                "# look and feel\n",
                "general {\n",
                "    gaps_in = 5\n",
                "    gaps_out = 10\n",
                "    border_size = 2\n",
                "    col.active_border = rgba(33ccffee)\n",
                "    col.inactive_border = rgba(595959aa)\n",
                "}\n",
                "decoration {\n",
                "    rounding = 10\n",
                "    active_opacity = 1.0\n",
                "    inactive_opacity = 0.9\n",
                "    blur {\n",
                "        enabled = true\n",
                "        size = 3\n",
                "        passes = 1\n",
                "    }\n",
                "}\n",
                "device {\n",
                "    name = epic-mouse\n",
                "    sensitivity = -0.5\n",
                "}\n",
                "bezier = ease, 0.05, 0.9, 0.1, 1.05\n",
                "animation = windows, 1, 4, ease\n",
                "gesture = 3, horizontal, workspace\n",
                "windowrulev2 = float, class:^(pavucontrol)$\n",
                "workspace = 1, monitor:DP-1\n",
                "layerrule = blur, waybar\n",
            ),
        )
        .unwrap();

        ConfFixture {
            dir,
            entry,
            binds,
            look,
        }
    }

    #[test]
    fn detects_conf_and_lua_extensions() {
        assert!(is_conf_path(Path::new("/tmp/hyprland.conf")));
        assert!(!is_conf_path(Path::new("/tmp/hyprland.lua")));
    }

    #[test]
    fn expands_home_and_relative_sources() {
        let home = dirs::home_dir().expect("home");
        assert_eq!(
            expand_home("~/hypr/binds.conf"),
            home.join("hypr/binds.conf")
        );
        let from = Path::new("/tmp/hypr/hyprland.conf");
        assert_eq!(
            resolve_source_path(from, "binds.conf"),
            PathBuf::from("/tmp/hypr/binds.conf")
        );
    }

    fn assert_source(path: &str, expected: &Path, line: u32, label: &str) {
        assert_eq!(
            Path::new(path),
            expected,
            "{label} source_file should be the user conf file, got {path}"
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
    fn collector_parses_multifile_classic_conf() {
        let fixture = write_multifile_conf_fixture();
        let mut collection = collect(&fixture.entry).expect("collect conf fixture");
        collection.finalize();

        assert!(
            collection.error.is_none(),
            "collector error: {:?}",
            collection.error
        );
        assert_eq!(collection.variables.len(), 2);
        assert_eq!(collection.binds.len(), 8);
        assert_eq!(collection.monitors.len(), 1);
        assert_eq!(collection.devices.len(), 1);
        assert_eq!(collection.env.len(), 1);
        assert_eq!(collection.startup.len(), 1);
        assert_eq!(collection.window_rules.len(), 1);
        assert_eq!(collection.workspace_rules.len(), 1);
        assert_eq!(collection.layer_rules.len(), 1);
        assert_eq!(collection.curves.len(), 1);
        assert_eq!(collection.animations.len(), 1);
        assert_eq!(collection.gestures.len(), 1);
        assert!(collection.submaps.iter().any(|s| s.name == "resize"));

        let terminal = collection
            .binds
            .iter()
            .find(|b| b.keys.contains("Return"))
            .expect("terminal bind");
        assert_eq!(terminal.keys, "SUPER + Return");
        assert_eq!(terminal.action, "hl.dsp.exec_cmd(\"kitty\")");
        assert_source(
            &terminal.source_file,
            &fixture.binds,
            terminal.source_line,
            "terminal bind",
        );
        assert_eq!(terminal.source_line, 2);

        let repeat = collection
            .binds
            .iter()
            .find(|b| b.keys.contains("XF86AudioRaiseVolume"))
            .expect("repeat bind");
        assert!(repeat.flags.iter().any(|f| f == "repeating"));

        let locked = collection
            .binds
            .iter()
            .find(|b| b.keys.contains("Escape") && b.submap.is_empty())
            .expect("locked bind");
        assert!(locked.flags.iter().any(|f| f == "locked"));

        let described = collection
            .binds
            .iter()
            .find(|b| b.description == "Close window")
            .expect("described bind");
        assert_eq!(described.action, "hl.dsp.window.close()");

        let submap_bind = collection
            .binds
            .iter()
            .find(|b| b.submap == "resize" && b.keys.contains("right"))
            .expect("submap bind");
        assert_eq!(submap_bind.source_line, 9);

        let mouse = collection
            .binds
            .iter()
            .find(|b| b.flags.iter().any(|f| f == "mouse"))
            .expect("mouse bind");
        assert!(mouse.flags.iter().any(|f| f == "mouse"));

        assert_eq!(
            crate::settings_config::get_i64(&collection.config_merged, &["general", "gaps_in"], -1),
            5
        );
        assert_eq!(
            crate::settings_config::get_i64(
                &collection.config_merged,
                &["decoration", "rounding"],
                -1
            ),
            10
        );
        assert!(crate::settings_config::get_bool(
            &collection.config_merged,
            &["decoration", "blur", "enabled"],
            false
        ));
        assert_eq!(
            crate::settings_config::get_string(
                &collection.config_merged,
                &["general", "col", "active_border"],
                ""
            ),
            "rgba(33ccffee)"
        );

        let files: Vec<_> = collection
            .files
            .iter()
            .map(|p| p.file_name().unwrap().to_string_lossy().into_owned())
            .collect();
        assert!(files.iter().any(|n| n == "hyprland.conf"));
        assert!(files.iter().any(|n| n == "binds.conf"));
        assert!(files.iter().any(|n| n == "look.conf"));
    }

    #[test]
    fn inplace_edit_and_delete_preserve_comments() {
        let fixture = write_multifile_conf_fixture();
        let original = fs::read_to_string(&fixture.binds).unwrap();
        let mut collection = collect(&fixture.entry).unwrap();
        collection.finalize();
        let bind = collection
            .binds
            .iter()
            .find(|b| b.description == "Close window")
            .cloned()
            .unwrap();

        crate::writer::save_bind(
            &bind,
            "Close window",
            "SUPER + W",
            "hl.dsp.window.close()",
            false,
        )
        .expect("save bind");
        let edited = fs::read_to_string(&fixture.binds).unwrap();
        assert!(edited.contains("# binds module"));
        assert!(edited.contains("SUPER, W"));
        assert!(!edited.contains("bindd = $mod, Q, Close window, killactive"));

        let mut collection = collect(&fixture.entry).unwrap();
        collection.finalize();
        let bind = collection
            .binds
            .iter()
            .find(|b| b.keys.contains("W"))
            .cloned()
            .unwrap();
        crate::writer::delete_bind(&bind, false).expect("delete bind");
        let deleted = fs::read_to_string(&fixture.binds).unwrap();
        assert!(deleted.contains("# binds module"));
        assert!(!deleted.contains("SUPER, W"));
        assert_ne!(deleted, original);
    }
}
