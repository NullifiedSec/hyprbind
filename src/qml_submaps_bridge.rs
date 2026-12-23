use cxx_qt_lib::QString;
use serde_json::json;

#[cxx_qt::bridge]
mod qobject {
    unsafe extern "C++" {
        include!("cxx-qt-lib/qstring.h");
        type QString = cxx_qt_lib::QString;
    }

    unsafe extern "RustQt" {
        #[qobject]
        #[qml_element]
        type SubmapsBridge = super::SubmapsBridgeRust;

        #[qinvokable]
        #[rust_name = "snapshot"]
        fn snapshot(self: &SubmapsBridge) -> QString;

        #[qinvokable]
        #[rust_name = "add_submap"]
        fn addSubmap(self: &SubmapsBridge, name: &QString) -> QString;

        #[qinvokable]
        #[rust_name = "delete_submap"]
        fn deleteSubmap(self: &SubmapsBridge, id: i32) -> QString;

        #[qinvokable]
        #[rust_name = "rename_submap"]
        fn renameSubmap(self: &SubmapsBridge, id: i32, name: &QString) -> QString;

        #[qinvokable]
        #[rust_name = "edit_submap_reset"]
        fn editSubmapReset(self: &SubmapsBridge, id: i32, reset: &QString) -> QString;
    }
}

#[derive(Default)]
pub struct SubmapsBridgeRust;

impl qobject::SubmapsBridge {
    fn snapshot(&self) -> QString {
        match crate::config::load_binds(None) {
            Ok(mut collection) => {
                collection.finalize();
                let submaps = collection
                    .submaps
                    .iter()
                    .map(|item| {
                        json!({
                            "entryId": item.id,
                            "name": item.name,
                            "reset": item.reset,
                            "bindCount": item.bind_count,
                            "sourceFile": item.source_file,
                            "sourceLine": item.source_line,
                        })
                    })
                    .collect::<Vec<_>>();
                to_qstring(json!({
                    "ok": true,
                    "configPath": collection.config_path.display().to_string(),
                    "submaps": submaps,
                    "warning": collection.error.clone().unwrap_or_default(),
                }))
            }
            Err(error) => to_qstring(json!({
                "ok": false,
                "configPath": crate::config::default_config_path()
                    .map(|path| path.display().to_string())
                    .unwrap_or_default(),
                "submaps": [],
                "error": error.to_string(),
            })),
        }
    }

    fn add_submap(&self, name: &QString) -> QString {
        let name = String::from(name);
        let Some(path) = crate::config::default_config_path() else {
            return action_error("Could not determine the Hyprland config path.");
        };
        match crate::writer::add_submap(&path, &name) {
            Ok(result) => action_ok(format!("Added submap {name} in {}", result.path)),
            Err(error) => action_error(error.to_string()),
        }
    }

    fn delete_submap(&self, id: i32) -> QString {
        if id < 0 {
            return action_error("Invalid submap id.");
        }
        let mut collection = match crate::config::load_binds(None) {
            Ok(collection) => collection,
            Err(error) => return action_error(error.to_string()),
        };
        collection.finalize();
        let Some(submap) = collection.submap_by_id(id as usize) else {
            return action_error(format!("Submap `{id}` is no longer present."));
        };
        match crate::writer::delete_submap(submap) {
            Ok(result) => action_ok(format!(
                "Deleted submap {} from {}",
                submap.name, result.path
            )),
            Err(error) => action_error(error.to_string()),
        }
    }

    fn rename_submap(&self, id: i32, name: &QString) -> QString {
        rename_submap_result(id, &String::from(name))
    }

    fn edit_submap_reset(&self, id: i32, reset: &QString) -> QString {
        edit_submap_reset_result(id, &String::from(reset))
    }
}

fn load_submap(id: i32) -> Result<crate::env::Submap, String> {
    if id < 0 {
        return Err("Invalid submap id.".into());
    }
    let mut collection = crate::config::load_binds(None).map_err(|error| error.to_string())?;
    collection.finalize();
    collection
        .submap_by_id(id as usize)
        .cloned()
        .ok_or_else(|| format!("Submap `{id}` is no longer present."))
}

pub(crate) fn rename_submap_at_path(
    submap: &crate::env::Submap,
    name: &str,
) -> Result<String, String> {
    crate::writer::rename_submap(submap, name)
        .map(|result| {
            format!(
                "Renamed submap {} to {name} in {}",
                submap.name, result.path
            )
        })
        .map_err(|error| error.to_string())
}

pub(crate) fn edit_submap_reset_at_path(
    submap: &crate::env::Submap,
    reset: &str,
) -> Result<String, String> {
    crate::writer::edit_submap_reset(submap, reset)
        .map(|result| {
            if reset.trim().is_empty() {
                format!(
                    "Cleared reset for submap {} in {}",
                    submap.name, result.path
                )
            } else {
                format!(
                    "Set reset `{reset}` for submap {} in {}",
                    submap.name, result.path
                )
            }
        })
        .map_err(|error| error.to_string())
}

fn rename_submap_result(id: i32, name: &str) -> QString {
    match load_submap(id).and_then(|submap| rename_submap_at_path(&submap, name)) {
        Ok(message) => action_ok(message),
        Err(error) => action_error(error),
    }
}

fn edit_submap_reset_result(id: i32, reset: &str) -> QString {
    match load_submap(id).and_then(|submap| edit_submap_reset_at_path(&submap, reset)) {
        Ok(message) => action_ok(message),
        Err(error) => action_error(error),
    }
}

fn to_qstring(value: serde_json::Value) -> QString {
    QString::from(value.to_string())
}

fn action_ok(message: String) -> QString {
    to_qstring(json!({ "ok": true, "message": message }))
}

fn action_error(message: impl Into<String>) -> QString {
    to_qstring(json!({ "ok": false, "error": message.into() }))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::config::load_binds;
    use std::fs;
    use std::time::{SystemTime, UNIX_EPOCH};

    fn temp_config(contents: &str) -> std::path::PathBuf {
        let unique = format!(
            "hyprbind-submap-{}-{}.lua",
            std::process::id(),
            SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        );
        let path = std::env::temp_dir().join(unique);
        fs::write(&path, contents).unwrap();
        path
    }

    fn cleanup(path: &std::path::Path) {
        let _ = fs::remove_file(crate::backup::sidecar_backup(path));
        let _ = fs::remove_file(path);
    }

    #[test]
    fn rename_submap_rewrites_define_and_dispatcher() {
        let path = temp_config(concat!(
            "hl.bind(\"SUPER + R\", hl.dsp.submap(\"resize\"))\n",
            "hl.define_submap(\"resize\", function()\n",
            "  hl.bind(\"left\", hl.dsp.window.move({ direction = \"left\" }))\n",
            "end)\n",
        ));
        let mut collection = load_binds(Some(path.clone())).expect("collect");
        collection.finalize();
        let submap = collection
            .submaps
            .iter()
            .find(|item| item.name == "resize")
            .cloned()
            .expect("resize submap");
        rename_submap_at_path(&submap, "scale").expect("rename");
        let written = fs::read_to_string(&path).unwrap();
        assert!(written.contains("hl.define_submap(\"scale\""), "{written}");
        assert!(written.contains("hl.dsp.submap(\"scale\")"), "{written}");
        assert!(!written.contains("define_submap(\"resize\""), "{written}");
        cleanup(&path);
    }

    #[test]
    fn edit_submap_reset_sets_and_clears_reset() {
        let path = temp_config(concat!(
            "hl.define_submap(\"resize\", function()\n",
            "  -- binds for resize\n",
            "end)\n",
        ));
        let mut collection = load_binds(Some(path.clone())).expect("collect");
        collection.finalize();
        let submap = collection
            .submaps
            .iter()
            .find(|item| item.name == "resize")
            .cloned()
            .expect("resize submap");
        edit_submap_reset_at_path(&submap, "reset").expect("set reset");
        let written = fs::read_to_string(&path).unwrap();
        assert!(
            written.contains("hl.define_submap(\"resize\", \"reset\", function()"),
            "{written}"
        );

        let mut collection = load_binds(Some(path.clone())).expect("reload");
        collection.finalize();
        let submap = collection
            .submaps
            .iter()
            .find(|item| item.name == "resize")
            .cloned()
            .expect("renamed collect");
        assert_eq!(submap.reset, "reset");
        edit_submap_reset_at_path(&submap, "").expect("clear reset");
        let cleared = fs::read_to_string(&path).unwrap();
        assert!(
            cleared.contains("hl.define_submap(\"resize\", function()"),
            "{cleared}"
        );
        assert!(!cleared.contains("\"reset\", function()"), "{cleared}");
        cleanup(&path);
    }
}
