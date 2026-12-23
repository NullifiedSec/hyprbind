use cxx_qt_lib::QString;
use serde_json::{Value, json};
use std::collections::BTreeMap;

#[cxx_qt::bridge]
mod qobject {
    unsafe extern "C++" {
        include!("cxx-qt-lib/qstring.h");
        type QString = cxx_qt_lib::QString;
    }

    unsafe extern "RustQt" {
        #[qobject]
        #[qml_element]
        type CatalogBridge = super::CatalogBridgeRust;

        #[qinvokable]
        #[rust_name = "snapshot"]
        fn snapshot(self: &CatalogBridge, kind: &QString) -> QString;

        #[qinvokable]
        #[rust_name = "save_item"]
        fn saveItem(self: &CatalogBridge, kind: &QString, id: i32, payload: &QString) -> QString;

        #[qinvokable]
        #[rust_name = "delete_item"]
        fn deleteItem(self: &CatalogBridge, kind: &QString, id: i32) -> QString;

        #[qinvokable]
        #[rust_name = "config_snapshot"]
        fn configSnapshot(self: &CatalogBridge) -> QString;

        #[qinvokable]
        #[rust_name = "save_config"]
        fn saveConfig(self: &CatalogBridge, payload: &QString) -> QString;

        #[qinvokable]
        #[rust_name = "dispatchers_catalog"]
        fn dispatchersCatalog(self: &CatalogBridge) -> QString;

        #[qinvokable]
        #[rust_name = "parse_action"]
        fn parseAction(self: &CatalogBridge, raw: &QString) -> QString;

        #[qinvokable]
        #[rust_name = "generate_action"]
        fn generateAction(
            self: &CatalogBridge,
            dispatcher: &QString,
            args_json: &QString,
        ) -> QString;
    }
}

#[derive(Default)]
pub struct CatalogBridgeRust;

impl qobject::CatalogBridge {
    fn snapshot(&self, kind: &QString) -> QString {
        let kind = String::from(kind);
        let mut collection = match crate::config::load_binds(None) {
            Ok(collection) => collection,
            Err(error) => return action_error(error.to_string()),
        };
        collection.finalize();

        let items = match kind.as_str() {
            "binds" => {
                let conflicts = crate::conflicts::conflicting_ids(&collection.binds);
                collection
                    .binds
                    .iter()
                    .map(|item| {
                        json!({
                            "entryId": item.id,
                            "displayName": item.name,
                            "name": item.name,
                            "keys": item.keys,
                            "action": item.action,
                            "category": crate::dispatchers::action_category(&item.action)
                                .map(|category| category.label())
                                .unwrap_or("Other"),
                            "flags": item.flags,
                            "flagsLabel": item.flags_label(),
                            "submap": item.submap,
                            "sourceFile": item.source_file,
                            "sourceLine": item.source_line,
                            "sourceLabel": item.source_label(),
                            "sharedSource": collection.source_share_count(item) > 1,
                            "conflict": conflicts.contains(&item.id),
                        })
                    })
                    .collect::<Vec<_>>()
            }
            "window_rules" => rule_rows(&collection.window_rules),
            "layer_rules" => rule_rows(&collection.layer_rules),
            "workspace_rules" => spec_rows(&collection.workspace_rules),
            "monitors" => spec_rows(&collection.monitors),
            "devices" => spec_rows(&collection.devices),
            "animations" => spec_rows(&collection.animations),
            "curves" => spec_rows(&collection.curves),
            "gestures" => spec_rows(&collection.gestures),
            _ => return action_error(format!("Unknown catalog kind `{kind}`")),
        };

        to_qstring(json!({
            "ok": true,
            "configPath": collection.config_path.display().to_string(),
            "items": items,
            "submaps": collection.submap_names(),
            "warning": collection.error.unwrap_or_default(),
        }))
    }

    fn save_item(&self, kind: &QString, id: i32, payload: &QString) -> QString {
        let kind = String::from(kind);
        let input = match parse_payload(payload) {
            Ok(value) => value,
            Err(error) => return action_error(error),
        };
        let mut collection = match crate::config::load_binds(None) {
            Ok(collection) => collection,
            Err(error) => return action_error(error.to_string()),
        };
        collection.finalize();
        let adding = id < 0;

        let result = match kind.as_str() {
            "binds" => {
                let name = text(&input, "name");
                let keys = text(&input, "keys");
                let action = text(&input, "action");
                let submap = text(&input, "submap");
                let flags = bind_flags_from_payload(&input);
                if adding {
                    crate::writer::add_bind_with_flags(
                        &collection.config_path,
                        &name,
                        &keys,
                        &action,
                        &submap,
                        &flags,
                    )
                } else {
                    let Some(item) = collection.bind_by_id(id as usize) else {
                        return action_error("The selected bind is no longer present.");
                    };
                    let shared = collection.source_share_count(item) > 1;
                    if submap != item.submap {
                        match crate::writer::delete_bind(item, shared) {
                            Ok(_) => crate::writer::add_bind_with_flags(
                                &collection.config_path,
                                &name,
                                &keys,
                                &action,
                                &submap,
                                &flags,
                            ),
                            Err(error) => Err(error),
                        }
                    } else {
                        crate::writer::save_bind_with_flags(
                            item,
                            &name,
                            &keys,
                            &action,
                            shared,
                            Some(&flags),
                        )
                    }
                }
            }
            "window_rules" | "layer_rules" => {
                let name = text(&input, "name");
                let match_props = match object_map(&input, "match") {
                    Ok(map) => map,
                    Err(error) => return action_error(error),
                };
                let effects = match object_map(&input, "effects") {
                    Ok(map) => map,
                    Err(error) => return action_error(error),
                };
                if kind == "window_rules" {
                    if adding {
                        crate::writer::add_window_rule(
                            &collection.config_path,
                            &name,
                            &match_props,
                            &effects,
                        )
                    } else {
                        let Some(item) = collection.rule_by_id(id as usize) else {
                            return action_error("The selected window rule is no longer present.");
                        };
                        crate::writer::save_window_rule(item, &name, &match_props, &effects)
                    }
                } else if adding {
                    crate::writer::add_layer_rule(
                        &collection.config_path,
                        &name,
                        &match_props,
                        &effects,
                    )
                } else {
                    let Some(item) = collection.layer_rule_by_id(id as usize) else {
                        return action_error("The selected layer rule is no longer present.");
                    };
                    crate::writer::save_layer_rule(item, &name, &match_props, &effects)
                }
            }
            "workspace_rules" | "monitors" | "devices" | "animations" | "curves" | "gestures" => {
                let fields = match object_map(&input, "fields") {
                    Ok(map) => map,
                    Err(error) => return action_error(error),
                };
                save_spec_kind(&collection, &kind, id, adding, &input, &fields)
            }
            _ => return action_error(format!("Unknown catalog kind `{kind}`")),
        };

        match result {
            Ok(result) => action_ok(format!("Saved to {}", result.path)),
            Err(error) => action_error(error.to_string()),
        }
    }

    fn delete_item(&self, kind: &QString, id: i32) -> QString {
        if id < 0 {
            return action_error("Select an item first.");
        }
        let kind = String::from(kind);
        let mut collection = match crate::config::load_binds(None) {
            Ok(collection) => collection,
            Err(error) => return action_error(error.to_string()),
        };
        collection.finalize();
        let id = id as usize;

        let result = match kind.as_str() {
            "binds" => {
                let Some(item) = collection.bind_by_id(id) else {
                    return action_error("Bind not found.");
                };
                crate::writer::delete_bind(item, collection.source_share_count(item) > 1)
            }
            "window_rules" => {
                let Some(item) = collection.rule_by_id(id) else {
                    return action_error("Window rule not found.");
                };
                crate::writer::delete_window_rule(item)
            }
            "layer_rules" => {
                let Some(item) = collection.layer_rule_by_id(id) else {
                    return action_error("Layer rule not found.");
                };
                crate::writer::delete_layer_rule(item)
            }
            "workspace_rules" => delete_spec(
                collection.workspace_rule_by_id(id),
                crate::writer::delete_workspace_rule,
            ),
            "monitors" => delete_spec(collection.monitor_by_id(id), crate::writer::delete_monitor),
            "devices" => delete_spec(collection.device_by_id(id), crate::writer::delete_device),
            "animations" => delete_spec(
                collection.animation_by_id(id),
                crate::writer::delete_animation,
            ),
            "curves" => delete_spec(collection.curve_by_id(id), crate::writer::delete_curve),
            "gestures" => delete_spec(collection.gesture_by_id(id), crate::writer::delete_gesture),
            _ => return action_error(format!("Unknown catalog kind `{kind}`")),
        };

        match result {
            Ok(result) => action_ok(format!("Deleted from {}", result.path)),
            Err(error) => action_error(error.to_string()),
        }
    }

    fn config_snapshot(&self) -> QString {
        let mut collection = match crate::config::load_binds(None) {
            Ok(collection) => collection,
            Err(error) => return action_error(error.to_string()),
        };
        collection.finalize();
        to_qstring(json!({
            "ok": true,
            "configPath": collection.config_path.display().to_string(),
            "config": collection.config_merged,
            "warning": collection.error.unwrap_or_default(),
        }))
    }

    fn save_config(&self, payload: &QString) -> QString {
        let input = match parse_payload(payload) {
            Ok(value) => value,
            Err(error) => return action_error(error),
        };
        let Some(config) = input.get("config") else {
            return action_error("Missing config object.");
        };
        if !config.is_object() {
            return action_error("Config must be a JSON object.");
        }
        let Some(path) = crate::config::default_config_path() else {
            return action_error("Could not determine the Hyprland config path.");
        };
        match crate::writer::save_config_override(&path, config) {
            Ok(result) => action_ok(format!("Saved config override to {}", result.path)),
            Err(error) => action_error(error.to_string()),
        }
    }

    fn dispatchers_catalog(&self) -> QString {
        to_qstring(dispatchers_catalog_value())
    }

    fn parse_action(&self, raw: &QString) -> QString {
        to_qstring(parse_action_value(&String::from(raw)))
    }

    fn generate_action(&self, dispatcher: &QString, args_json: &QString) -> QString {
        to_qstring(generate_action_value(
            &String::from(dispatcher),
            &String::from(args_json),
        ))
    }
}

fn rule_rows(items: &[crate::window_rules::WindowRule]) -> Vec<Value> {
    items
        .iter()
        .map(|item| {
            json!({
                "entryId": item.id,
                "displayName": item.display_name,
                "name": item.name,
                "match": item.match_props,
                "effects": item.effects,
                "matchLabel": item.match_label(),
                "effectsLabel": item.effects_label(),
                "sourceFile": item.source_file,
                "sourceLine": item.source_line,
                "sourceLabel": item.source_label(),
            })
        })
        .collect()
}

fn spec_rows(items: &[crate::spec::SpecItem]) -> Vec<Value> {
    items
        .iter()
        .map(|item| {
            json!({
                "entryId": item.id,
                "displayName": item.display_name,
                "name": item.name,
                "fields": item.fields,
                "fieldsLabel": item.fields_label(),
                "sourceFile": item.source_file,
                "sourceLine": item.source_line,
                "sourceLabel": item.source_label(),
            })
        })
        .collect()
}

fn save_spec_kind(
    collection: &crate::bind::BindCollection,
    kind: &str,
    id: i32,
    adding: bool,
    input: &Value,
    fields: &BTreeMap<String, Value>,
) -> Result<crate::writer::WriteResult, crate::writer::WriteError> {
    match kind {
        "workspace_rules" => {
            if adding {
                crate::writer::add_workspace_rule(&collection.config_path, fields)
            } else {
                let item = collection
                    .workspace_rule_by_id(id as usize)
                    .ok_or_else(|| {
                        crate::writer::WriteError::Invalid("workspace rule not found".into())
                    })?;
                crate::writer::save_workspace_rule(item, fields)
            }
        }
        "monitors" => {
            if adding {
                crate::writer::add_monitor(&collection.config_path, fields)
            } else {
                let item = collection.monitor_by_id(id as usize).ok_or_else(|| {
                    crate::writer::WriteError::Invalid("monitor not found".into())
                })?;
                crate::writer::save_monitor(item, fields)
            }
        }
        "devices" => {
            if adding {
                crate::writer::add_device(&collection.config_path, fields)
            } else {
                let item = collection
                    .device_by_id(id as usize)
                    .ok_or_else(|| crate::writer::WriteError::Invalid("device not found".into()))?;
                crate::writer::save_device(item, fields)
            }
        }
        "animations" => {
            if adding {
                crate::writer::add_animation(&collection.config_path, fields)
            } else {
                let item = collection.animation_by_id(id as usize).ok_or_else(|| {
                    crate::writer::WriteError::Invalid("animation not found".into())
                })?;
                crate::writer::save_animation(item, fields)
            }
        }
        "curves" => {
            let name = text(input, "name");
            if adding {
                crate::writer::add_curve(&collection.config_path, &name, fields)
            } else {
                let item = collection
                    .curve_by_id(id as usize)
                    .ok_or_else(|| crate::writer::WriteError::Invalid("curve not found".into()))?;
                crate::writer::save_curve(item, &name, fields)
            }
        }
        "gestures" => {
            if adding {
                crate::writer::add_gesture(&collection.config_path, fields)
            } else {
                let item = collection.gesture_by_id(id as usize).ok_or_else(|| {
                    crate::writer::WriteError::Invalid("gesture not found".into())
                })?;
                crate::writer::save_gesture(item, fields)
            }
        }
        _ => Err(crate::writer::WriteError::Invalid(format!(
            "unsupported catalog kind `{kind}`"
        ))),
    }
}

fn delete_spec(
    item: Option<&crate::spec::SpecItem>,
    delete: fn(
        &crate::spec::SpecItem,
    ) -> Result<crate::writer::WriteResult, crate::writer::WriteError>,
) -> Result<crate::writer::WriteResult, crate::writer::WriteError> {
    let item = item.ok_or_else(|| crate::writer::WriteError::Invalid("item not found".into()))?;
    delete(item)
}

fn object_map(input: &Value, key: &str) -> Result<BTreeMap<String, Value>, String> {
    let Some(object) = input.get(key).and_then(Value::as_object) else {
        return Err(format!("`{key}` must be a JSON object."));
    };
    Ok(object
        .iter()
        .map(|(key, value)| (key.clone(), value.clone()))
        .collect())
}

fn text(input: &Value, key: &str) -> String {
    input
        .get(key)
        .and_then(Value::as_str)
        .unwrap_or_default()
        .trim()
        .to_string()
}

fn parse_payload(payload: &QString) -> Result<Value, String> {
    serde_json::from_str::<Value>(&String::from(payload)).map_err(|error| error.to_string())
}

fn to_qstring(value: Value) -> QString {
    QString::from(value.to_string())
}

fn action_ok(message: String) -> QString {
    to_qstring(json!({ "ok": true, "message": message }))
}

fn action_error(message: impl Into<String>) -> QString {
    to_qstring(json!({ "ok": false, "error": message.into() }))
}

pub(crate) fn dispatchers_catalog_value() -> Value {
    let items = crate::dispatchers::catalog()
        .iter()
        .map(|def| {
            json!({
                "id": def.id,
                "name": def.label,
                "label": def.label,
                "description": format!("{} ({})", def.label, def.path),
                "category": def.category.label(),
                "path": def.path,
                "positional": def.positional,
                "fields": def.fields.iter().map(field_schema).collect::<Vec<_>>(),
            })
        })
        .collect::<Vec<_>>();
    json!({
        "ok": true,
        "count": items.len(),
        "categories": ["General", "Window", "Workspace", "Group", "Cursor", "Other"],
        "items": items,
    })
}

fn field_schema(field: &crate::dispatchers::FieldDef) -> Value {
    use crate::dispatchers::FieldKind;
    let mut schema = json!({
        "key": field.key,
        "label": field.label,
        "required": field.required,
    });
    match field.kind {
        FieldKind::Text { placeholder } => {
            schema["kind"] = json!("text");
            schema["placeholder"] = json!(placeholder);
        }
        FieldKind::Command => {
            schema["kind"] = json!("command");
            schema["placeholder"] = json!("command or {{variable}}");
        }
        FieldKind::Number {
            min,
            max,
            step,
            default,
        } => {
            schema["kind"] = json!("number");
            schema["min"] = json!(min);
            schema["max"] = json!(max);
            schema["step"] = json!(step);
            schema["default"] = json!(default);
        }
        FieldKind::Choice { options } => {
            schema["kind"] = json!("choice");
            schema["options"] = json!(options);
        }
        FieldKind::Bool { default } => {
            schema["kind"] = json!("bool");
            schema["default"] = json!(default);
        }
        FieldKind::Workspace => {
            schema["kind"] = json!("workspace");
            schema["placeholder"] = json!("1 / e+1 / previous");
        }
        FieldKind::Direction => {
            schema["kind"] = json!("direction");
            schema["options"] = json!(["left", "right", "up", "down"]);
        }
        FieldKind::Action => {
            schema["kind"] = json!("action");
            schema["options"] = json!(["toggle", "enable", "disable"]);
        }
    }
    schema
}

pub(crate) fn parse_action_value(raw: &str) -> Value {
    match crate::dispatchers::parse(raw) {
        Some(parsed) => {
            let def = crate::dispatchers::find(&parsed.dispatcher_id);
            json!({
                "ok": true,
                "parsed": true,
                "dispatcher": parsed.dispatcher_id,
                "name": def.map(|d| d.label).unwrap_or(""),
                "category": def.map(|d| d.category.label()).unwrap_or("Other"),
                "args": parsed.values,
                "raw": parsed.raw,
                "generated": def
                    .map(|d| crate::dispatchers::generate(d, &parsed.values))
                    .unwrap_or_else(|| raw.trim().to_string()),
            })
        }
        None => json!({
            "ok": true,
            "parsed": false,
            "dispatcher": "",
            "args": {},
            "raw": raw,
            "generated": raw,
        }),
    }
}

pub(crate) fn generate_action_value(dispatcher: &str, args_json: &str) -> Value {
    let Some(def) = crate::dispatchers::find(dispatcher) else {
        return json!({ "ok": false, "error": format!("Unknown dispatcher `{dispatcher}`") });
    };
    let values = match parse_args_json(args_json) {
        Ok(values) => values,
        Err(error) => return json!({ "ok": false, "error": error }),
    };
    let action = crate::dispatchers::generate(def, &values);
    json!({
        "ok": true,
        "dispatcher": def.id,
        "action": action,
        "description": crate::dispatchers::describe_action(&action).unwrap_or_else(|| def.label.to_string()),
    })
}

fn parse_args_json(args_json: &str) -> Result<std::collections::HashMap<String, String>, String> {
    let trimmed = args_json.trim();
    if trimmed.is_empty() {
        return Ok(std::collections::HashMap::new());
    }
    let value: Value = serde_json::from_str(trimmed).map_err(|error| error.to_string())?;
    let Some(object) = value.as_object() else {
        return Err("Dispatcher arguments must be a JSON object.".into());
    };
    Ok(object
        .iter()
        .map(|(key, value)| {
            let rendered = match value {
                Value::String(text) => text.clone(),
                Value::Bool(flag) => flag.to_string(),
                Value::Number(number) => number.to_string(),
                Value::Null => String::new(),
                other => other.to_string(),
            };
            (key.clone(), rendered)
        })
        .collect())
}

pub(crate) fn bind_flags_from_payload(input: &Value) -> Vec<String> {
    let Some(raw) = input.get("flags") else {
        return Vec::new();
    };
    let items: Vec<String> = if let Some(array) = raw.as_array() {
        array
            .iter()
            .filter_map(|value| value.as_str().map(str::to_string))
            .collect()
    } else if let Some(text) = raw.as_str() {
        text.split(|ch: char| ch == ',' || ch.is_whitespace())
            .map(str::trim)
            .filter(|part| !part.is_empty())
            .map(str::to_string)
            .collect()
    } else {
        Vec::new()
    };
    let mut flags = Vec::new();
    for item in items {
        if let Some(flag) = normalize_bind_flag(&item) {
            if !flags.iter().any(|existing| existing == &flag) {
                flags.push(flag);
            }
        }
    }
    flags
}

pub(crate) fn normalize_bind_flag(raw: &str) -> Option<String> {
    let key = raw.trim().to_ascii_lowercase().replace('-', "_");
    let flag = match key.as_str() {
        "repeat" | "repeating" => "repeating",
        "non_consuming" | "nonconsuming" => "non_consuming",
        "locked" | "release" | "mouse" | "transparent" | "click" | "drag" | "long_press"
        | "auto_consuming" | "ignore_mods" | "dont_inhibit" | "submap_universal" | "device" => {
            key.as_str()
        }
        _ => return None,
    };
    Some(flag.to_string())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::config::load_binds;
    use std::fs;
    use std::time::{SystemTime, UNIX_EPOCH};

    fn temp_config(contents: &str) -> std::path::PathBuf {
        let unique = format!(
            "hyprbind-catalog-{}-{}.lua",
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
    fn dispatchers_catalog_lists_43_schema_items() {
        let catalog = dispatchers_catalog_value();
        assert_eq!(catalog["ok"], true);
        assert_eq!(catalog["count"], 43);
        let items = catalog["items"].as_array().expect("items");
        assert_eq!(items.len(), 43);
        assert_eq!(crate::dispatchers::catalog().len(), 43);
        for item in items {
            assert!(item["id"].as_str().unwrap().len() > 0);
            assert!(item["name"].as_str().unwrap().len() > 0);
            assert!(item["description"].as_str().unwrap().len() > 0);
            assert!(item["category"].as_str().unwrap().len() > 0);
            assert!(item["fields"].is_array());
        }
        let categories: Vec<_> = items
            .iter()
            .map(|item| item["category"].as_str().unwrap())
            .collect();
        for expected in ["General", "Window", "Workspace", "Group", "Cursor"] {
            assert!(categories.contains(&expected), "missing {expected}");
        }
    }

    #[test]
    fn parse_and_generate_action_round_trip() {
        let parsed = parse_action_value("hl.dsp.window.close()");
        assert_eq!(parsed["ok"], true);
        assert_eq!(parsed["parsed"], true);
        assert_eq!(parsed["dispatcher"], "window.close");

        let generated = generate_action_value("focus.direction", r#"{ "direction": "left" }"#);
        assert_eq!(generated["ok"], true);
        let action = generated["action"].as_str().unwrap();
        assert!(action.contains("hl.dsp.focus"));
        assert!(action.contains("left"));

        let again = parse_action_value(action);
        assert_eq!(again["dispatcher"], "focus.direction");
        assert_eq!(again["args"]["direction"], "left");

        let unknown = parse_action_value("kitty");
        assert_eq!(unknown["parsed"], false);
        let bad = generate_action_value("not-a-dispatcher", "{}");
        assert_eq!(bad["ok"], false);
    }

    #[test]
    fn bind_flags_save_round_trip() {
        let path = temp_config("hl.bind(\"SUPER + Q\", hl.dsp.window.close())\n");
        crate::writer::add_bind_with_flags(
            &path,
            "Close",
            "SUPER + W",
            "hl.dsp.window.close()",
            "",
            &bind_flags_from_payload(&json!({
                "flags": ["locked", "repeat", "release", "mouse", "non-consuming", "transparent"]
            })),
        )
        .expect("add bind with flags");

        let written = fs::read_to_string(&path).unwrap();
        assert!(written.contains("locked = true"), "{written}");
        assert!(written.contains("repeating = true"), "{written}");
        assert!(written.contains("release = true"), "{written}");
        assert!(written.contains("mouse = true"), "{written}");
        assert!(written.contains("non_consuming = true"), "{written}");
        assert!(written.contains("transparent = true"), "{written}");

        let mut collection = load_binds(Some(path.clone())).expect("reload");
        collection.finalize();
        let bind = collection
            .binds
            .iter()
            .find(|item| item.keys.contains("SUPER + W") || item.keys.contains("W"))
            .cloned()
            .expect("saved bind");
        for flag in [
            "locked",
            "repeating",
            "release",
            "mouse",
            "non_consuming",
            "transparent",
        ] {
            assert!(
                bind.flags.iter().any(|item| item == flag),
                "missing {flag} in {:?}",
                bind.flags
            );
        }

        crate::writer::save_bind_with_flags(
            &bind,
            "Close",
            &bind.keys,
            "hl.dsp.window.close()",
            false,
            Some(&["locked".into(), "repeating".into()]),
        )
        .expect("save reduced flags");
        let rewritten = fs::read_to_string(&path).unwrap();
        assert!(rewritten.contains("locked = true"));
        assert!(rewritten.contains("repeating = true"));
        assert!(!rewritten.contains("transparent = true"));
        cleanup(&path);
    }
}
