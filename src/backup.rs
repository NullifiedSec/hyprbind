//! Persist last-good config snapshots and restore them.

use std::fs;
use std::path::{Path, PathBuf};
use std::time::SystemTime;
use thiserror::Error;

#[derive(Debug, Error)]
pub enum BackupError {
    #[error("source file missing: {0}")]
    Missing(String),
    #[error("no backup found for {0}")]
    NoBackup(String),
    #[error("io error: {0}")]
    Io(#[from] std::io::Error),
}

/// Sidecar next to the config: `hyprland.lua.hyprbinds.bak`
pub fn sidecar_backup(path: &Path) -> PathBuf {
    let mut backup = path.as_os_str().to_owned();
    backup.push(".hyprbinds.bak");
    PathBuf::from(backup)
}

/// Directory for timestamped snapshots: `~/.config/hyprbinds/backups/`
pub fn backups_dir() -> Option<PathBuf> {
    let mut dir = dirs::config_dir()?;
    dir.push("hyprbinds");
    dir.push("backups");
    Some(dir)
}

/// Called before overwriting `path`. Saves sidecar bak + a timestamped snapshot.
pub fn snapshot_before_write(path: &Path) -> Result<(), BackupError> {
    if !path.is_file() {
        return Ok(());
    }
    let bak = sidecar_backup(path);
    fs::copy(path, &bak)?;

    // Timestamped history is best-effort (may fail in sandboxes / missing home).
    if let Some(dir) = backups_dir() {
        if fs::create_dir_all(&dir).is_ok() {
            let stem = path
                .file_name()
                .and_then(|s| s.to_str())
                .unwrap_or("config.lua");
            let ts = timestamp_slug();
            let dest = dir.join(format!("{stem}.{ts}.{}", backup_ext(path)));
            let _ = fs::copy(path, &dest);
            let _ = prune_old_backups(&dir, stem, 12);
        }
    }
    Ok(())
}

/// Restore the most recent good snapshot over `path`.
/// Prefers the newest timestamped backup; falls back to the sidecar `.bak`.
pub fn restore_last_good(path: &Path) -> Result<PathBuf, BackupError> {
    if !path.is_file() && !sidecar_backup(path).is_file() {
        // allow restore even if current missing, if bak exists
    }
    let source =
        newest_backup(path).ok_or_else(|| BackupError::NoBackup(path.display().to_string()))?;
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent)?;
    }
    // Keep a safety copy of whatever we're about to overwrite.
    if path.is_file() {
        let mut pre = path.as_os_str().to_owned();
        pre.push(".hyprbinds.prerestore");
        let _ = fs::copy(path, PathBuf::from(pre));
    }
    fs::copy(&source, path)?;
    Ok(source)
}

pub fn has_backup(path: &Path) -> bool {
    newest_backup(path).is_some()
}

/// Config files that belong to a Hyprland entry, including `require()` modules
/// or classic `source =` includes.
pub fn related_config_files(entry: &Path) -> Vec<PathBuf> {
    let mut files = Vec::new();
    push_unique(&mut files, entry.to_path_buf());

    if crate::conf::is_conf_path(entry) {
        for path in crate::conf::collect_source_files(entry) {
            push_unique(&mut files, path);
        }
        if let Some(dir) = entry.parent() {
            collect_conf_tree(dir, &mut files);
        }
        return files;
    }

    if let Ok(collection) = crate::config::load_binds(Some(entry.to_path_buf())) {
        for path in collection.files {
            push_unique(&mut files, path);
        }
    }

    if let Some(dir) = entry.parent() {
        collect_lua_tree(dir, &mut files);
    }
    files
}

/// Lua files that belong to a Hyprland entry config, including `require()` modules.
pub fn related_lua_files(entry: &Path) -> Vec<PathBuf> {
    related_config_files(entry)
}

/// True when the entry file or any related Lua module has a snapshot.
pub fn has_config_backup(entry: &Path) -> bool {
    related_config_files(entry)
        .iter()
        .any(|path| has_backup(path) || sidecar_backup(path).is_file())
}

/// Age label for the newest snapshot among the entry file and its modules.
pub fn config_backup_age_label(entry: &Path) -> Option<String> {
    let mut newest: Option<(SystemTime, PathBuf)> = None;
    for path in related_lua_files(entry) {
        if let Some(bak) = newest_backup(&path)
            && let Ok(mtime) = bak.metadata().and_then(|m| m.modified())
        {
            match &newest {
                Some((current, _)) if *current >= mtime => {}
                _ => newest = Some((mtime, path)),
            }
        }
    }
    newest.and_then(|(_, path)| backup_age_label(&path))
}

#[derive(Debug, Clone)]
pub struct RestoreReport {
    pub restored: Vec<(PathBuf, PathBuf)>,
}

impl RestoreReport {
    pub fn summary(&self) -> String {
        match self.restored.as_slice() {
            [] => "No snapshots restored.".into(),
            [(path, source)] => format!("Restored {} from {}", path.display(), source.display()),
            many => {
                let names = many
                    .iter()
                    .map(|(path, _)| {
                        path.file_name()
                            .and_then(|n| n.to_str())
                            .unwrap_or("config.lua")
                            .to_string()
                    })
                    .collect::<Vec<_>>()
                    .join(", ");
                format!("Restored {} file(s): {names}", many.len())
            }
        }
    }
}

/// Restore the entry config and every related `require()` module that has a snapshot.
pub fn restore_config_tree(entry: &Path) -> Result<RestoreReport, BackupError> {
    let mut restored = Vec::new();
    let mut last_missing = None;
    for path in related_config_files(entry) {
        if !has_backup(&path) && !sidecar_backup(&path).is_file() {
            continue;
        }
        match restore_last_good(&path) {
            Ok(source) => restored.push((path, source)),
            Err(BackupError::NoBackup(name)) => last_missing = Some(name),
            Err(err) => return Err(err),
        }
    }
    if restored.is_empty() {
        return Err(BackupError::NoBackup(
            last_missing.unwrap_or_else(|| entry.display().to_string()),
        ));
    }
    Ok(RestoreReport { restored })
}

fn push_unique(files: &mut Vec<PathBuf>, path: PathBuf) {
    if !files.iter().any(|existing| existing == &path) {
        files.push(path);
    }
}

fn collect_lua_tree(dir: &Path, files: &mut Vec<PathBuf>) {
    let Ok(entries) = fs::read_dir(dir) else {
        return;
    };
    for ent in entries.flatten() {
        let path = ent.path();
        if path.is_dir() {
            collect_lua_tree(&path, files);
            continue;
        }
        let Some(name) = path.file_name().and_then(|s| s.to_str()) else {
            continue;
        };
        if name.ends_with(".lua") && !name.ends_with(".hyprbinds.bak") {
            push_unique(files, path);
        } else if let Some(original) = name.strip_suffix(".hyprbinds.bak")
            && original.ends_with(".lua")
        {
            push_unique(files, dir.join(original));
        }
    }
}

fn collect_conf_tree(dir: &Path, files: &mut Vec<PathBuf>) {
    let Ok(entries) = fs::read_dir(dir) else {
        return;
    };
    for ent in entries.flatten() {
        let path = ent.path();
        if path.is_dir() {
            collect_conf_tree(&path, files);
            continue;
        }
        let Some(name) = path.file_name().and_then(|s| s.to_str()) else {
            continue;
        };
        if name.ends_with(".conf") && !name.ends_with(".hyprbinds.bak") {
            push_unique(files, path);
        } else if let Some(original) = name.strip_suffix(".hyprbinds.bak")
            && original.ends_with(".conf")
        {
            push_unique(files, dir.join(original));
        }
    }
}

fn backup_ext(path: &Path) -> &str {
    path.extension()
        .and_then(|ext| ext.to_str())
        .filter(|ext| !ext.is_empty())
        .unwrap_or("lua")
}

fn backup_matches(name: &str, stem: &str, ext: &str) -> bool {
    let prefix = format!("{stem}.");
    name.starts_with(&prefix) && (name.ends_with(&format!(".{ext}")) || name.ends_with(".lua"))
}

fn backup_age_label_for(bak: &Path) -> Option<String> {
    let meta = bak.metadata().ok()?;
    let mtime = meta.modified().ok()?;
    let age = SystemTime::now().duration_since(mtime).ok()?;
    let secs = age.as_secs();
    let label = if secs < 60 {
        format!("{secs}s ago")
    } else if secs < 3600 {
        format!("{}m ago", secs / 60)
    } else if secs < 86400 {
        format!("{}h ago", secs / 3600)
    } else {
        format!("{}d ago", secs / 86400)
    };
    Some(format!("{} ({label})", bak.display()))
}

pub fn newest_backup(path: &Path) -> Option<PathBuf> {
    let mut candidates: Vec<(SystemTime, PathBuf)> = Vec::new();

    let bak = sidecar_backup(path);
    if bak.is_file() {
        if let Ok(meta) = bak.metadata() {
            if let Ok(mtime) = meta.modified() {
                candidates.push((mtime, bak));
            }
        }
    }

    if let Some(dir) = backups_dir() {
        let stem = path
            .file_name()
            .and_then(|s| s.to_str())
            .unwrap_or("config.lua");
        let ext = backup_ext(path);
        if let Ok(entries) = fs::read_dir(dir) {
            for ent in entries.flatten() {
                let p = ent.path();
                let name = p.file_name().and_then(|s| s.to_str()).unwrap_or("");
                if backup_matches(name, stem, ext) {
                    if let Ok(meta) = ent.metadata() {
                        if let Ok(mtime) = meta.modified() {
                            candidates.push((mtime, p));
                        }
                    }
                }
            }
        }
    }

    candidates.sort_by(|a, b| b.0.cmp(&a.0));
    candidates.into_iter().next().map(|(_, p)| p)
}

pub fn backup_age_label(path: &Path) -> Option<String> {
    let bak = newest_backup(path)?;
    backup_age_label_for(&bak)
}

fn timestamp_slug() -> String {
    std::process::Command::new("date")
        .args(["+%Y%m%d-%H%M%S"])
        .output()
        .ok()
        .and_then(|o| {
            if o.status.success() {
                Some(String::from_utf8_lossy(&o.stdout).trim().to_string())
            } else {
                None
            }
        })
        .unwrap_or_else(|| format!("{}", unix_secs()))
}

fn unix_secs() -> u64 {
    SystemTime::now()
        .duration_since(SystemTime::UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

fn prune_old_backups(dir: &Path, stem: &str, keep: usize) -> Result<(), BackupError> {
    let mut files: Vec<(SystemTime, PathBuf)> = Vec::new();
    for ent in fs::read_dir(dir)? {
        let ent = ent?;
        let p = ent.path();
        let name = p.file_name().and_then(|s| s.to_str()).unwrap_or("");
        if backup_matches(name, stem, "lua") || backup_matches(name, stem, "conf") {
            if let Ok(meta) = ent.metadata() {
                if let Ok(mtime) = meta.modified() {
                    files.push((mtime, p));
                }
            }
        }
    }
    files.sort_by(|a, b| b.0.cmp(&a.0));
    for (_, p) in files.into_iter().skip(keep) {
        let _ = fs::remove_file(p);
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::config::tests::write_multifile_fixture;
    use std::collections::BTreeMap;
    use std::fs;

    fn cleanup_sidecars(paths: &[&Path]) {
        for path in paths {
            let _ = fs::remove_file(sidecar_backup(path));
            let mut pre = path.as_os_str().to_owned();
            pre.push(".hyprbinds.prerestore");
            let _ = fs::remove_file(PathBuf::from(pre));
        }
    }

    #[test]
    fn round_trip_edit_write_backup_restore_covers_required_modules() {
        let fixture = write_multifile_fixture();
        let original_entry = fs::read_to_string(&fixture.entry).unwrap();
        let original_binds = fs::read_to_string(&fixture.binds).unwrap();
        let original_monitors = fs::read_to_string(&fixture.monitors).unwrap();

        let mut collection =
            crate::config::load_binds(Some(fixture.entry.clone())).expect("collect fixture");
        collection.finalize();

        let bind = collection
            .binds
            .iter()
            .find(|b| b.source_file == fixture.binds.display().to_string())
            .cloned()
            .expect("module bind");
        crate::writer::save_bind(
            &bind,
            "Close window",
            "SUPER + W",
            "hl.dsp.window.close()",
            false,
        )
        .expect("save bind in required module");

        let mut monitor = collection.monitors[0].clone();
        monitor
            .fields
            .insert("scale".into(), serde_json::json!(1.25));
        crate::writer::save_monitor(&monitor, &monitor.fields).expect("save monitor in module");

        let edited_binds = fs::read_to_string(&fixture.binds).unwrap();
        let edited_monitors = fs::read_to_string(&fixture.monitors).unwrap();
        assert_ne!(edited_binds, original_binds);
        assert_ne!(edited_monitors, original_monitors);
        assert!(sidecar_backup(&fixture.binds).is_file());
        assert!(sidecar_backup(&fixture.monitors).is_file());
        assert!(has_config_backup(&fixture.entry));

        let report = restore_config_tree(&fixture.entry).expect("restore tree");
        assert!(
            report.restored.len() >= 2,
            "expected module snapshots to restore, got {:?}",
            report.restored
        );
        assert_eq!(fs::read_to_string(&fixture.binds).unwrap(), original_binds);
        assert_eq!(
            fs::read_to_string(&fixture.monitors).unwrap(),
            original_monitors
        );
        assert_eq!(fs::read_to_string(&fixture.entry).unwrap(), original_entry);

        cleanup_sidecars(&[&fixture.entry, &fixture.binds, &fixture.monitors]);
    }

    #[test]
    fn round_trip_conf_edit_write_backup_restore_covers_sourced_files() {
        let fixture = crate::conf::tests::write_multifile_conf_fixture();
        let original_entry = fs::read_to_string(&fixture.entry).unwrap();
        let original_binds = fs::read_to_string(&fixture.binds).unwrap();
        let original_look = fs::read_to_string(&fixture.look).unwrap();

        let mut collection =
            crate::config::load_binds(Some(fixture.entry.clone())).expect("collect conf fixture");
        collection.finalize();

        let bind = collection
            .binds
            .iter()
            .find(|b| b.source_file == fixture.binds.display().to_string())
            .cloned()
            .expect("sourced bind");
        crate::writer::save_bind(
            &bind,
            "Launch terminal",
            "SUPER + Return",
            "hl.dsp.exec_cmd(\"alacritty\")",
            false,
        )
        .expect("save bind in sourced conf");

        let mut monitor = collection.monitors[0].clone();
        monitor
            .fields
            .insert("scale".into(), serde_json::json!(1.25));
        crate::writer::save_monitor(&monitor, &monitor.fields).expect("save monitor in entry conf");

        assert_ne!(fs::read_to_string(&fixture.binds).unwrap(), original_binds);
        assert_ne!(fs::read_to_string(&fixture.entry).unwrap(), original_entry);
        assert!(sidecar_backup(&fixture.binds).is_file());
        assert!(sidecar_backup(&fixture.entry).is_file());
        assert!(has_config_backup(&fixture.entry));

        let report = restore_config_tree(&fixture.entry).expect("restore conf tree");
        assert!(
            report.restored.len() >= 2,
            "expected sourced snapshots to restore, got {:?}",
            report.restored
        );
        assert_eq!(fs::read_to_string(&fixture.binds).unwrap(), original_binds);
        assert_eq!(fs::read_to_string(&fixture.entry).unwrap(), original_entry);
        assert_eq!(fs::read_to_string(&fixture.look).unwrap(), original_look);

        cleanup_sidecars(&[&fixture.entry, &fixture.binds, &fixture.look]);
    }

    #[test]
    fn restore_tree_errors_when_no_snapshots_exist() {
        let fixture = write_multifile_fixture();
        let err = restore_config_tree(&fixture.entry).unwrap_err();
        match err {
            BackupError::NoBackup(_) => {}
            other => panic!("expected NoBackup, got {other}"),
        }
    }

    #[test]
    fn save_monitor_fails_when_source_is_missing() {
        let item = crate::spec::SpecItem {
            name: String::new(),
            fields: BTreeMap::new(),
            source_file: "/tmp/hyprbinds-collect-missing.lua".into(),
            source_line: 390,
            id: 0,
            display_name: String::new(),
        };
        let err = crate::writer::save_monitor(&item, &item.fields).unwrap_err();
        let message = err.to_string();
        assert!(
            message.contains("source file missing") || message.contains("no fields"),
            "{message}"
        );
    }
}
