//! In-place edits for classic `hyprland.conf` files.
//!
//! Surrounding comments, blank lines, and unrelated keys stay untouched.
//! New entries are appended to the entry file (or into an existing submap).

use std::collections::BTreeMap;
use std::path::Path;

use serde_json::Value;

use crate::bind::{BindCollection, Keybind};
use crate::conf::action::lua_to_classic;
use crate::conf::parse::keys_to_classic;
use crate::env::{EnvVar, Submap};
use crate::settings_config;
use crate::spec::SpecItem;
use crate::startup::StartupEntry;
use crate::variables::ConfigVariable;
use crate::window_rules::WindowRule;
use crate::writer::error::{
    WriteError, WriteMode, WriteResult, ok_result, ok_result_many, write_config_atomic,
};

pub fn save_bind(
    bind: &Keybind,
    name: &str,
    keys: &str,
    action: &str,
    _shared_source: bool,
) -> Result<WriteResult, WriteError> {
    let name = name.trim();
    let keys = keys.trim();
    let action = action.trim();
    if name.is_empty() || keys.is_empty() || action.is_empty() {
        return Err(WriteError::Invalid(
            "name, keys, and action cannot be empty".into(),
        ));
    }
    save_bind_with_flags(bind, name, keys, action, _shared_source, None)
}

pub fn save_bind_with_flags(
    bind: &Keybind,
    name: &str,
    keys: &str,
    action: &str,
    _shared_source: bool,
    flags: Option<&[String]>,
) -> Result<WriteResult, WriteError> {
    let name = name.trim();
    let keys = keys.trim();
    let action = action.trim();
    if name.is_empty() || keys.is_empty() || action.is_empty() {
        return Err(WriteError::Invalid(
            "name, keys, and action cannot be empty".into(),
        ));
    }
    let path = source_path(&bind.source_file, bind.source_line)?;
    let flags = flags.unwrap_or(&bind.flags);
    let keyword = keyword_for_flags(flags, !name.is_empty());
    let line = format_bind_line(&keyword, keys, action, name);
    replace_line(&path, bind.source_line, &line)?;
    Ok(ok_result(path.display().to_string(), WriteMode::InPlace))
}

pub fn delete_bind(bind: &Keybind, _shared_source: bool) -> Result<WriteResult, WriteError> {
    let path = source_path(&bind.source_file, bind.source_line)?;
    delete_line(&path, bind.source_line)?;
    Ok(ok_result(path.display().to_string(), WriteMode::InPlace))
}

pub fn add_bind(
    config_path: &Path,
    name: &str,
    keys: &str,
    action: &str,
    submap: &str,
) -> Result<WriteResult, WriteError> {
    let name = name.trim();
    let keys = keys.trim();
    let action = action.trim();
    if name.is_empty() || keys.is_empty() || action.is_empty() {
        return Err(WriteError::Invalid(
            "name, keys, and action cannot be empty".into(),
        ));
    }
    add_bind_with_flags(config_path, name, keys, action, submap, &[])
}

pub fn add_bind_with_flags(
    config_path: &Path,
    name: &str,
    keys: &str,
    action: &str,
    submap: &str,
    flags: &[String],
) -> Result<WriteResult, WriteError> {
    let name = name.trim();
    let keys = keys.trim();
    let action = action.trim();
    if name.is_empty() || keys.is_empty() || action.is_empty() {
        return Err(WriteError::Invalid(
            "name, keys, and action cannot be empty".into(),
        ));
    }
    ensure_file(config_path)?;
    let keyword = keyword_for_flags(flags, !name.is_empty());
    let line = format_bind_line(&keyword, keys, action, name);
    if submap.trim().is_empty() {
        append_line(config_path, &line)?;
    } else {
        insert_into_submap(config_path, submap.trim(), &line)?;
    }
    Ok(ok_result(
        config_path.display().to_string(),
        WriteMode::Appended,
    ))
}

pub fn add_variable(
    config_path: &Path,
    name: &str,
    value: &str,
) -> Result<WriteResult, WriteError> {
    let name = normalize_var_name(name)?;
    ensure_file(config_path)?;
    let source = std::fs::read_to_string(config_path)?;
    if source
        .lines()
        .any(|l| split_key(l).is_some_and(|k| k.trim_start_matches('$') == name))
    {
        return Err(WriteError::Invalid(format!(
            "variable '{name}' already exists"
        )));
    }
    append_line(config_path, &format!("${name} = {value}"))?;
    Ok(ok_result(
        config_path.display().to_string(),
        WriteMode::Appended,
    ))
}

pub fn save_variable(
    var: &ConfigVariable,
    new_name: &str,
    new_value: &str,
    related_files: &[std::path::PathBuf],
    existing_names: &[String],
) -> Result<WriteResult, WriteError> {
    let new_name = normalize_var_name(new_name)?;
    if new_name != var.name
        && existing_names
            .iter()
            .any(|n| n.trim_start_matches('$') == new_name)
    {
        return Err(WriteError::Invalid(format!(
            "variable '{new_name}' already exists"
        )));
    }
    let path = source_path(&var.source_file, var.source_line.max(1))?;
    replace_line(
        &path,
        var.source_line,
        &format!("${new_name} = {new_value}"),
    )?;
    let mut touched = vec![path.display().to_string()];
    if new_name != var.name {
        let mut files = related_files.to_vec();
        if !files.iter().any(|f| f == &path) {
            files.push(path.clone());
        }
        files.sort();
        files.dedup();
        for file in files {
            if !file.is_file() {
                continue;
            }
            let text = std::fs::read_to_string(&file)?;
            let rewritten = rename_var_tokens(&text, &var.name, &new_name);
            if rewritten != text {
                write_config_atomic(&file, &rewritten)?;
                let display = file.display().to_string();
                if !touched.contains(&display) {
                    touched.push(display);
                }
            }
        }
    }
    Ok(ok_result_many(
        path.display().to_string(),
        WriteMode::InPlace,
        touched,
    ))
}

pub fn delete_variable(var: &ConfigVariable) -> Result<WriteResult, WriteError> {
    let path = source_path(&var.source_file, var.source_line)?;
    delete_line(&path, var.source_line)?;
    Ok(ok_result(path.display().to_string(), WriteMode::InPlace))
}

pub fn add_env(config_path: &Path, name: &str, value: &str) -> Result<WriteResult, WriteError> {
    let name = name.trim();
    if name.is_empty() {
        return Err(WriteError::Invalid("env name cannot be empty".into()));
    }
    ensure_file(config_path)?;
    append_line(config_path, &format!("env = {name},{value}"))?;
    Ok(ok_result(
        config_path.display().to_string(),
        WriteMode::Appended,
    ))
}

pub fn save_env(var: &EnvVar, name: &str, value: &str) -> Result<WriteResult, WriteError> {
    let name = name.trim();
    if name.is_empty() {
        return Err(WriteError::Invalid("env name cannot be empty".into()));
    }
    let path = source_path(&var.source_file, var.source_line)?;
    let keyword = original_keyword(&path, var.source_line).unwrap_or_else(|| "env".into());
    replace_line(
        &path,
        var.source_line,
        &format!("{keyword} = {name},{value}"),
    )?;
    Ok(ok_result(path.display().to_string(), WriteMode::InPlace))
}

pub fn delete_env(var: &EnvVar) -> Result<WriteResult, WriteError> {
    let path = source_path(&var.source_file, var.source_line)?;
    delete_line(&path, var.source_line)?;
    Ok(ok_result(path.display().to_string(), WriteMode::InPlace))
}

pub fn add_startup(
    config_path: &Path,
    command: &str,
    when: &str,
    _workspace: &str,
) -> Result<WriteResult, WriteError> {
    let command = command.trim();
    if command.is_empty() {
        return Err(WriteError::Invalid("command cannot be empty".into()));
    }
    ensure_file(config_path)?;
    let keyword = match when.trim().to_ascii_lowercase().as_str() {
        "reload" | "exec" => "exec",
        "shutdown" | "exit" => "exec-shutdown",
        _ => "exec-once",
    };
    append_line(config_path, &format!("{keyword} = {command}"))?;
    Ok(ok_result(
        config_path.display().to_string(),
        WriteMode::Appended,
    ))
}

pub fn save_startup(
    entry: &StartupEntry,
    command: &str,
    when: &str,
    _workspace: &str,
) -> Result<WriteResult, WriteError> {
    let command = command.trim();
    if command.is_empty() {
        return Err(WriteError::Invalid("command cannot be empty".into()));
    }
    let path = source_path(&entry.source_file, entry.source_line)?;
    let keyword = match when.trim().to_ascii_lowercase().as_str() {
        "reload" | "exec" => "exec",
        "shutdown" | "exit" => "exec-shutdown",
        _ => "exec-once",
    };
    replace_line(&path, entry.source_line, &format!("{keyword} = {command}"))?;
    Ok(ok_result(path.display().to_string(), WriteMode::InPlace))
}

pub fn delete_startup(entry: &StartupEntry) -> Result<WriteResult, WriteError> {
    let path = source_path(&entry.source_file, entry.source_line)?;
    delete_line(&path, entry.source_line)?;
    Ok(ok_result(path.display().to_string(), WriteMode::InPlace))
}

pub fn add_window_rule(
    config_path: &Path,
    _name: &str,
    match_props: &BTreeMap<String, Value>,
    effects: &BTreeMap<String, Value>,
) -> Result<WriteResult, WriteError> {
    ensure_file(config_path)?;
    append_line(config_path, &format_window_rule(match_props, effects))?;
    Ok(ok_result(
        config_path.display().to_string(),
        WriteMode::Appended,
    ))
}

pub fn save_window_rule(
    rule: &WindowRule,
    _name: &str,
    match_props: &BTreeMap<String, Value>,
    effects: &BTreeMap<String, Value>,
) -> Result<WriteResult, WriteError> {
    let path = source_path(&rule.source_file, rule.source_line)?;
    replace_line(
        &path,
        rule.source_line,
        &format_window_rule(match_props, effects),
    )?;
    Ok(ok_result(path.display().to_string(), WriteMode::InPlace))
}

pub fn delete_window_rule(rule: &WindowRule) -> Result<WriteResult, WriteError> {
    let path = source_path(&rule.source_file, rule.source_line)?;
    delete_line(&path, rule.source_line)?;
    Ok(ok_result(path.display().to_string(), WriteMode::InPlace))
}

pub fn add_layer_rule(
    config_path: &Path,
    _name: &str,
    match_props: &BTreeMap<String, Value>,
    effects: &BTreeMap<String, Value>,
) -> Result<WriteResult, WriteError> {
    ensure_file(config_path)?;
    append_line(config_path, &format_layer_rule(match_props, effects))?;
    Ok(ok_result(
        config_path.display().to_string(),
        WriteMode::Appended,
    ))
}

pub fn save_layer_rule(
    rule: &WindowRule,
    _name: &str,
    match_props: &BTreeMap<String, Value>,
    effects: &BTreeMap<String, Value>,
) -> Result<WriteResult, WriteError> {
    let path = source_path(&rule.source_file, rule.source_line)?;
    replace_line(
        &path,
        rule.source_line,
        &format_layer_rule(match_props, effects),
    )?;
    Ok(ok_result(path.display().to_string(), WriteMode::InPlace))
}

pub fn delete_layer_rule(rule: &WindowRule) -> Result<WriteResult, WriteError> {
    let path = source_path(&rule.source_file, rule.source_line)?;
    delete_line(&path, rule.source_line)?;
    Ok(ok_result(path.display().to_string(), WriteMode::InPlace))
}

pub fn add_monitor(
    config_path: &Path,
    fields: &BTreeMap<String, Value>,
) -> Result<WriteResult, WriteError> {
    ensure_file(config_path)?;
    append_line(config_path, &format_monitor(fields))?;
    Ok(ok_result(
        config_path.display().to_string(),
        WriteMode::Appended,
    ))
}

pub fn save_monitor(
    item: &SpecItem,
    fields: &BTreeMap<String, Value>,
) -> Result<WriteResult, WriteError> {
    let path = source_path(&item.source_file, item.source_line)?;
    replace_line(&path, item.source_line, &format_monitor(fields))?;
    Ok(ok_result(path.display().to_string(), WriteMode::InPlace))
}

pub fn delete_monitor(item: &SpecItem) -> Result<WriteResult, WriteError> {
    delete_spec_line(item)
}

pub fn add_device(
    config_path: &Path,
    fields: &BTreeMap<String, Value>,
) -> Result<WriteResult, WriteError> {
    ensure_file(config_path)?;
    append_block(config_path, &format_device_block(fields))?;
    Ok(ok_result(
        config_path.display().to_string(),
        WriteMode::Appended,
    ))
}

pub fn save_device(
    item: &SpecItem,
    fields: &BTreeMap<String, Value>,
) -> Result<WriteResult, WriteError> {
    let path = source_path(&item.source_file, item.source_line)?;
    replace_device_block(&path, item.source_line, fields)?;
    Ok(ok_result(path.display().to_string(), WriteMode::InPlace))
}

pub fn delete_device(item: &SpecItem) -> Result<WriteResult, WriteError> {
    let path = source_path(&item.source_file, item.source_line)?;
    delete_device_block(&path, item.source_line)?;
    Ok(ok_result(path.display().to_string(), WriteMode::InPlace))
}

pub fn add_gesture(
    config_path: &Path,
    fields: &BTreeMap<String, Value>,
) -> Result<WriteResult, WriteError> {
    ensure_file(config_path)?;
    append_line(config_path, &format_gesture(fields))?;
    Ok(ok_result(
        config_path.display().to_string(),
        WriteMode::Appended,
    ))
}

pub fn save_gesture(
    item: &SpecItem,
    fields: &BTreeMap<String, Value>,
) -> Result<WriteResult, WriteError> {
    let path = source_path(&item.source_file, item.source_line)?;
    replace_line(&path, item.source_line, &format_gesture(fields))?;
    Ok(ok_result(path.display().to_string(), WriteMode::InPlace))
}

pub fn delete_gesture(item: &SpecItem) -> Result<WriteResult, WriteError> {
    delete_spec_line(item)
}

pub fn add_animation(
    config_path: &Path,
    fields: &BTreeMap<String, Value>,
) -> Result<WriteResult, WriteError> {
    ensure_file(config_path)?;
    append_line(config_path, &format_animation(fields))?;
    Ok(ok_result(
        config_path.display().to_string(),
        WriteMode::Appended,
    ))
}

pub fn save_animation(
    item: &SpecItem,
    fields: &BTreeMap<String, Value>,
) -> Result<WriteResult, WriteError> {
    let path = source_path(&item.source_file, item.source_line)?;
    replace_line(&path, item.source_line, &format_animation(fields))?;
    Ok(ok_result(path.display().to_string(), WriteMode::InPlace))
}

pub fn delete_animation(item: &SpecItem) -> Result<WriteResult, WriteError> {
    delete_spec_line(item)
}

pub fn add_curve(
    config_path: &Path,
    name: &str,
    fields: &BTreeMap<String, Value>,
) -> Result<WriteResult, WriteError> {
    ensure_file(config_path)?;
    append_line(config_path, &format_bezier(name, fields))?;
    Ok(ok_result(
        config_path.display().to_string(),
        WriteMode::Appended,
    ))
}

pub fn save_curve(
    item: &SpecItem,
    name: &str,
    fields: &BTreeMap<String, Value>,
) -> Result<WriteResult, WriteError> {
    let path = source_path(&item.source_file, item.source_line)?;
    replace_line(&path, item.source_line, &format_bezier(name, fields))?;
    Ok(ok_result(path.display().to_string(), WriteMode::InPlace))
}

pub fn delete_curve(item: &SpecItem) -> Result<WriteResult, WriteError> {
    delete_spec_line(item)
}

pub fn add_workspace_rule(
    config_path: &Path,
    fields: &BTreeMap<String, Value>,
) -> Result<WriteResult, WriteError> {
    ensure_file(config_path)?;
    append_line(config_path, &format_workspace(fields))?;
    Ok(ok_result(
        config_path.display().to_string(),
        WriteMode::Appended,
    ))
}

pub fn save_workspace_rule(
    item: &SpecItem,
    fields: &BTreeMap<String, Value>,
) -> Result<WriteResult, WriteError> {
    let path = source_path(&item.source_file, item.source_line)?;
    replace_line(&path, item.source_line, &format_workspace(fields))?;
    Ok(ok_result(path.display().to_string(), WriteMode::InPlace))
}

pub fn delete_workspace_rule(item: &SpecItem) -> Result<WriteResult, WriteError> {
    delete_spec_line(item)
}

pub fn add_submap(config_path: &Path, name: &str) -> Result<WriteResult, WriteError> {
    let name = name.trim();
    if name.is_empty() || name == "reset" || name == "global" {
        return Err(WriteError::Invalid("invalid submap name".into()));
    }
    ensure_file(config_path)?;
    append_block(
        config_path,
        &format!("submap = {name}\n# binds for {name}\nsubmap = reset\n"),
    )?;
    Ok(ok_result(
        config_path.display().to_string(),
        WriteMode::Appended,
    ))
}

pub fn delete_submap(submap: &Submap) -> Result<WriteResult, WriteError> {
    if submap.bind_count > 0 {
        return Err(WriteError::Invalid(format!(
            "submap '{}' still has {} bind(s); move or delete them first",
            submap.name, submap.bind_count
        )));
    }
    let path = source_path(&submap.source_file, submap.source_line.max(1))?;
    delete_line(&path, submap.source_line)?;
    Ok(ok_result(path.display().to_string(), WriteMode::InPlace))
}

pub fn rename_submap(submap: &Submap, new_name: &str) -> Result<WriteResult, WriteError> {
    let old_name = submap.name.trim();
    let new_name = new_name.trim();
    if old_name.is_empty() {
        return Err(WriteError::Invalid("submap name empty".into()));
    }
    if new_name.is_empty() || new_name == "reset" || new_name == "global" {
        return Err(WriteError::Invalid("invalid submap name".into()));
    }
    if old_name == new_name {
        return Err(WriteError::Invalid("submap name is unchanged".into()));
    }
    let path = source_path(&submap.source_file, submap.source_line.max(1))?;
    let source = std::fs::read_to_string(&path)?;
    let mut updated = String::with_capacity(source.len());
    let mut renamed = false;
    for line in source.lines() {
        let rewritten = rewrite_conf_submap_line(line, old_name, new_name);
        if rewritten != line {
            renamed = true;
        }
        updated.push_str(&rewritten);
        updated.push('\n');
    }
    if source.is_empty() || !source.ends_with('\n') {
        updated.pop();
    }
    if !renamed {
        return Err(WriteError::Invalid(format!(
            "could not find submap = {old_name}"
        )));
    }
    write_config_atomic(&path, &updated)?;
    Ok(ok_result(path.display().to_string(), WriteMode::InPlace))
}

pub fn edit_submap_reset(_submap: &Submap, _reset: &str) -> Result<WriteResult, WriteError> {
    Err(WriteError::Invalid(
        "classic hyprland.conf uses `submap = reset` to leave a mode; per-submap reset targets are Lua-only".into(),
    ))
}

fn rewrite_conf_submap_line(line: &str, old_name: &str, new_name: &str) -> String {
    let trimmed = line.trim_start();
    if let Some(value) = keyword_value(trimmed, "submap")
        && value.trim() == old_name
    {
        let indent_len = line.len() - trimmed.len();
        return format!("{}submap = {new_name}", &line[..indent_len]);
    }
    let needle = format!("submap, {old_name}");
    let compact = format!("submap,{old_name}");
    if line.contains(&needle) {
        line.replace(&needle, &format!("submap, {new_name}"))
    } else if line.contains(&compact) {
        line.replace(&compact, &format!("submap,{new_name}"))
    } else {
        line.to_string()
    }
}

pub fn save_config_override(config_path: &Path, merged: &Value) -> Result<WriteResult, WriteError> {
    ensure_file(config_path)?;
    let filtered = settings_config::filter_mvp(merged);
    let mut source = std::fs::read_to_string(config_path)?;
    source = apply_merged_settings(&source, &filtered);
    write_config_atomic(config_path, &source)?;
    Ok(ok_result(
        config_path.display().to_string(),
        WriteMode::InPlace,
    ))
}

pub fn apply_collection(
    config_path: &Path,
    collection: &BindCollection,
) -> Result<WriteResult, WriteError> {
    if let Some(parent) = config_path.parent() {
        std::fs::create_dir_all(parent)?;
    }
    if !config_path.is_file() {
        std::fs::write(config_path, "# Generated by hyprbinds import\n")?;
    }
    let mut source = std::fs::read_to_string(config_path)?;
    if !source.ends_with('\n') {
        source.push('\n');
    }
    source.push_str("\n# >>> hyprbinds import\n");
    for var in &collection.variables {
        source.push_str(&format!(
            "${} = {}\n",
            var.name.trim_start_matches('$'),
            var.value
        ));
    }
    for env in &collection.env {
        source.push_str(&format!("env = {},{}\n", env.name, env.value));
    }
    for entry in &collection.startup {
        let keyword = match entry.when.as_str() {
            "reload" => "exec",
            "shutdown" => "exec-shutdown",
            _ => "exec-once",
        };
        source.push_str(&format!("{keyword} = {}\n", entry.command));
    }
    for bind in collection
        .binds
        .iter()
        .filter(|b| b.submap.trim().is_empty())
    {
        let keyword = keyword_for_flags(
            &bind.flags,
            !bind.description.is_empty() || !bind.name.is_empty(),
        );
        source.push_str(&format_bind_line(
            &keyword,
            &bind.keys,
            &bind.action,
            if bind.name.is_empty() {
                &bind.description
            } else {
                &bind.name
            },
        ));
        source.push('\n');
    }
    for sub in &collection.submaps {
        source.push_str(&format!("submap = {}\n", sub.name));
        for bind in collection.binds.iter().filter(|b| b.submap == sub.name) {
            let keyword = keyword_for_flags(
                &bind.flags,
                !bind.description.is_empty() || !bind.name.is_empty(),
            );
            source.push_str(&format_bind_line(
                &keyword,
                &bind.keys,
                &bind.action,
                if bind.name.is_empty() {
                    &bind.description
                } else {
                    &bind.name
                },
            ));
            source.push('\n');
        }
        source.push_str("submap = reset\n");
    }
    for rule in &collection.window_rules {
        source.push_str(&format_window_rule(&rule.match_props, &rule.effects));
        source.push('\n');
    }
    for rule in &collection.layer_rules {
        source.push_str(&format_layer_rule(&rule.match_props, &rule.effects));
        source.push('\n');
    }
    for item in &collection.workspace_rules {
        source.push_str(&format_workspace(&item.fields));
        source.push('\n');
    }
    for item in &collection.monitors {
        source.push_str(&format_monitor(&item.fields));
        source.push('\n');
    }
    for item in &collection.devices {
        source.push_str(&format_device_block(&item.fields));
    }
    for item in &collection.curves {
        let name = if item.name.is_empty() {
            item.display_name.as_str()
        } else {
            item.name.as_str()
        };
        source.push_str(&format_bezier(name, &item.fields));
        source.push('\n');
    }
    for item in &collection.animations {
        source.push_str(&format_animation(&item.fields));
        source.push('\n');
    }
    for item in &collection.gestures {
        source.push_str(&format_gesture(&item.fields));
        source.push('\n');
    }
    source = apply_merged_settings(&source, &collection.config_merged);
    source.push_str("# <<< hyprbinds import\n");
    write_config_atomic(config_path, &source)?;
    Ok(ok_result(
        config_path.display().to_string(),
        WriteMode::Materialized,
    ))
}

pub fn scale_animation_speeds(
    items: &[SpecItem],
    base_speeds: &[f64],
    duration_factor: f64,
) -> Result<(usize, Vec<String>), WriteError> {
    let mut count = 0usize;
    let mut files = Vec::new();
    for (item, base) in items.iter().zip(base_speeds.iter()) {
        if item.get_f64("speed").is_none() {
            continue;
        }
        let scaled = (base * duration_factor).round();
        let new_speed = if scaled < 1.0 { 1 } else { scaled as i64 };
        let mut fields = item.fields.clone();
        fields.insert("speed".into(), Value::from(new_speed));
        save_animation(item, &fields)?;
        count += 1;
        if !files.contains(&item.source_file) {
            files.push(item.source_file.clone());
        }
    }
    Ok((count, files))
}

fn delete_spec_line(item: &SpecItem) -> Result<WriteResult, WriteError> {
    let path = source_path(&item.source_file, item.source_line)?;
    delete_line(&path, item.source_line)?;
    Ok(ok_result(path.display().to_string(), WriteMode::InPlace))
}

fn source_path(source_file: &str, source_line: u32) -> Result<std::path::PathBuf, WriteError> {
    if source_file.is_empty() || source_line == 0 {
        return Err(WriteError::Invalid(
            "entry has no source location to write back to".into(),
        ));
    }
    let path = Path::new(source_file);
    if !path.is_file() {
        return Err(WriteError::Missing(source_file.to_string()));
    }
    Ok(path.to_path_buf())
}

fn ensure_file(path: &Path) -> Result<(), WriteError> {
    if !path.is_file() {
        return Err(WriteError::Missing(path.display().to_string()));
    }
    Ok(())
}

fn replace_line(path: &Path, line_no: u32, replacement: &str) -> Result<(), WriteError> {
    let source = std::fs::read_to_string(path)?;
    let updated = map_line(&source, line_no, |line| {
        let indent = leading_ws(line);
        let ending = line_ending(line);
        let comment = trailing_comment(line);
        format!("{indent}{replacement}{comment}{ending}")
    })?;
    write_config_atomic(path, &updated)
}

fn delete_line(path: &Path, line_no: u32) -> Result<(), WriteError> {
    let source = std::fs::read_to_string(path)?;
    let updated = drop_line(&source, line_no)?;
    write_config_atomic(path, &updated)
}

fn append_line(path: &Path, line: &str) -> Result<(), WriteError> {
    let mut source = std::fs::read_to_string(path)?;
    if !source.is_empty() && !source.ends_with('\n') {
        source.push('\n');
    }
    source.push_str(line);
    if !line.ends_with('\n') {
        source.push('\n');
    }
    write_config_atomic(path, &source)
}

fn append_block(path: &Path, block: &str) -> Result<(), WriteError> {
    append_line(path, block.trim_end_matches('\n'))
}

fn insert_into_submap(path: &Path, name: &str, line: &str) -> Result<(), WriteError> {
    let source = std::fs::read_to_string(path)?;
    let mut lines: Vec<String> = source.lines().map(|l| l.to_string()).collect();
    let mut start = None;
    for (idx, raw) in lines.iter().enumerate() {
        if let Some(value) = keyword_value(raw, "submap") {
            if value.trim() == name {
                start = Some(idx);
            } else if start.is_some()
                && (value.trim().eq_ignore_ascii_case("reset") || value.trim() != name)
            {
                lines.insert(idx, line.to_string());
                let mut out = lines.join("\n");
                if source.ends_with('\n') {
                    out.push('\n');
                }
                write_config_atomic(path, &out)?;
                return Ok(());
            }
        }
    }
    if start.is_some() {
        lines.push(line.to_string());
        lines.push("submap = reset".into());
        let mut out = lines.join("\n");
        out.push('\n');
        write_config_atomic(path, &out)?;
        return Ok(());
    }
    append_block(path, &format!("submap = {name}\n{line}\nsubmap = reset\n"))
}

fn replace_device_block(
    path: &Path,
    start_line: u32,
    fields: &BTreeMap<String, Value>,
) -> Result<(), WriteError> {
    let source = std::fs::read_to_string(path)?;
    let (start, end) = device_block_range(&source, start_line)?;
    let mut updated = String::new();
    updated.push_str(&source[..start]);
    updated.push_str(&format_device_block(fields));
    updated.push_str(&source[end..]);
    write_config_atomic(path, &updated)
}

fn delete_device_block(path: &Path, start_line: u32) -> Result<(), WriteError> {
    let source = std::fs::read_to_string(path)?;
    let (start, end) = device_block_range(&source, start_line)?;
    let mut updated = String::new();
    updated.push_str(&source[..start]);
    updated.push_str(&source[end..]);
    write_config_atomic(path, &updated)
}

fn device_block_range(source: &str, start_line: u32) -> Result<(usize, usize), WriteError> {
    let starts = line_starts(source);
    let idx = start_line.saturating_sub(1) as usize;
    if idx >= starts.len() {
        return Err(WriteError::CallNotFound { line: start_line });
    }
    let start = starts[idx];
    let mut depth = 0i32;
    let mut end = source.len();
    for (i, line) in source[start..].lines().enumerate() {
        let trimmed = line.trim();
        if trimmed.ends_with('{') {
            depth += 1;
        }
        if trimmed == "}" {
            depth -= 1;
            if depth <= 0 {
                let line_idx = idx + i;
                end = if line_idx + 1 < starts.len() {
                    starts[line_idx + 1]
                } else {
                    source.len()
                };
                break;
            }
        }
    }
    Ok((start, end))
}

fn apply_merged_settings(source: &str, merged: &Value) -> String {
    let Some(obj) = merged.as_object() else {
        return source.to_string();
    };
    let mut out = source.to_string();
    for (section, value) in obj {
        out = apply_section_settings(&out, section, value, &[]);
    }
    out
}

fn apply_section_settings(source: &str, section: &str, value: &Value, prefix: &[&str]) -> String {
    let Some(obj) = value.as_object() else {
        return source.to_string();
    };
    let mut out = source.to_string();
    for (key, val) in obj {
        if val.is_object() {
            let mut next = prefix.to_vec();
            next.push(key);
            out = apply_section_settings(&out, section, val, &next);
            continue;
        }
        let dotted = if prefix.is_empty() {
            key.clone()
        } else {
            format!("{}.{}", prefix.join("."), key)
        };
        out = upsert_section_key(&out, section, &dotted, &value_to_conf(val));
    }
    out
}

fn upsert_section_key(source: &str, section: &str, key: &str, value: &str) -> String {
    let mut lines: Vec<String> = source.lines().map(|l| l.to_string()).collect();
    let mut in_section = false;
    let mut depth = 0i32;
    let mut section_end = None;
    let mut found = false;
    for (idx, line) in lines.iter_mut().enumerate() {
        let trimmed = strip_comment_owned(line);
        let trimmed = trimmed.trim();
        if !in_section {
            if trimmed == format!("{section} {{") || trimmed == format!("{section}{{") {
                in_section = true;
                depth = 1;
            }
            continue;
        }
        if trimmed.ends_with('{') {
            depth += 1;
        }
        if trimmed == "}" {
            depth -= 1;
            if depth == 0 {
                section_end = Some(idx);
                break;
            }
            continue;
        }
        if (depth == 1 || (depth > 1 && key.contains('.')))
            && let Some((k, _)) = split_kv_owned(line)
            && k == key
        {
            let indent = leading_ws(line).to_string();
            *line = format!("{indent}{key} = {value}");
            found = true;
            break;
        }
    }
    if found {
        let mut out = lines.join("\n");
        if source.ends_with('\n') {
            out.push('\n');
        }
        return out;
    }
    if let Some(end) = section_end {
        lines.insert(end, format!("    {key} = {value}"));
        let mut out = lines.join("\n");
        if source.ends_with('\n') {
            out.push('\n');
        }
        return out;
    }
    let mut out = source.to_string();
    if !out.ends_with('\n') {
        out.push('\n');
    }
    out.push_str(&format!("\n{section} {{\n    {key} = {value}\n}}\n"));
    out
}

fn format_bind_line(keyword: &str, keys: &str, action: &str, description: &str) -> String {
    let (mods, key) = keys_to_classic(keys);
    let (dispatcher, params) = lua_to_classic(action);
    let mut parts = vec![mods, key];
    if keyword.contains('d') {
        parts.push(description.to_string());
    }
    parts.push(dispatcher);
    if !params.is_empty() {
        parts.push(params);
    } else {
        parts.push(String::new());
    }
    format!("{keyword} = {}", parts.join(", "))
}

fn keyword_for_flags(flags: &[String], with_description: bool) -> String {
    let mut keyword = String::from("bind");
    for flag in flags {
        match flag.as_str() {
            "locked" => keyword.push('l'),
            "release" => keyword.push('r'),
            "repeating" => keyword.push('e'),
            "non_consuming" => keyword.push('n'),
            "mouse" => keyword.push('m'),
            "transparent" => keyword.push('t'),
            "ignore_mods" => keyword.push('i'),
            "long_press" => keyword.push('o'),
            "dont_inhibit" => keyword.push('p'),
            "click" => keyword.push('c'),
            "drag" => keyword.push('g'),
            "submap_universal" => keyword.push('u'),
            _ => {}
        }
    }
    if with_description {
        keyword.push('d');
    }
    keyword
}

fn format_window_rule(
    match_props: &BTreeMap<String, Value>,
    effects: &BTreeMap<String, Value>,
) -> String {
    let effect = effects
        .iter()
        .next()
        .map(|(k, v)| format_effect(k, v))
        .unwrap_or_else(|| "float".into());
    let mut parts = vec![effect];
    for (k, v) in match_props {
        parts.push(format!("{k}:{}", value_to_conf(v)));
    }
    format!("windowrulev2 = {}", parts.join(", "))
}

fn format_layer_rule(
    match_props: &BTreeMap<String, Value>,
    effects: &BTreeMap<String, Value>,
) -> String {
    let effect = effects
        .iter()
        .next()
        .map(|(k, v)| format_effect(k, v))
        .unwrap_or_else(|| "blur".into());
    let ns = match_props
        .get("namespace")
        .map(value_to_conf)
        .unwrap_or_default();
    if ns.is_empty() {
        format!("layerrule = {effect}")
    } else {
        format!("layerrule = {effect}, {ns}")
    }
}

fn format_effect(key: &str, value: &Value) -> String {
    match value {
        Value::Bool(true) => key.to_string(),
        other => format!("{key} {}", value_to_conf(other)),
    }
}

fn format_monitor(fields: &BTreeMap<String, Value>) -> String {
    let output = field_str(fields, "output")
        .unwrap_or_else(|| field_str(fields, "name").unwrap_or_default());
    if fields.get("disabled").and_then(Value::as_bool) == Some(true) {
        return format!("monitor = {output}, disable");
    }
    let mode = field_str(fields, "mode").unwrap_or_else(|| "preferred".into());
    let position = field_str(fields, "position").unwrap_or_else(|| "auto".into());
    let scale = field_str(fields, "scale").unwrap_or_else(|| "1".into());
    format!("monitor = {output}, {mode}, {position}, {scale}")
}

fn format_device_block(fields: &BTreeMap<String, Value>) -> String {
    let mut lines = vec!["device {".to_string()];
    for (k, v) in fields {
        lines.push(format!("    {k} = {}", value_to_conf(v)));
    }
    lines.push("}".into());
    lines.push(String::new());
    lines.join("\n")
}

fn format_gesture(fields: &BTreeMap<String, Value>) -> String {
    let fingers = field_str(fields, "fingers").unwrap_or_else(|| "3".into());
    let direction = field_str(fields, "direction").unwrap_or_else(|| "horizontal".into());
    let action = field_str(fields, "action").unwrap_or_else(|| "workspace".into());
    format!("gesture = {fingers}, {direction}, {action}")
}

fn format_animation(fields: &BTreeMap<String, Value>) -> String {
    let leaf =
        field_str(fields, "leaf").unwrap_or_else(|| field_str(fields, "name").unwrap_or_default());
    let enabled = match fields.get("enabled") {
        Some(Value::Bool(false)) => "0",
        _ => "1",
    };
    let speed = field_str(fields, "speed").unwrap_or_else(|| "4".into());
    let bezier = field_str(fields, "bezier").unwrap_or_else(|| "default".into());
    if let Some(style) = field_str(fields, "style") {
        format!("animation = {leaf}, {enabled}, {speed}, {bezier}, {style}")
    } else {
        format!("animation = {leaf}, {enabled}, {speed}, {bezier}")
    }
}

fn format_bezier(name: &str, fields: &BTreeMap<String, Value>) -> String {
    let x0 = field_str(fields, "x0").unwrap_or_else(|| point_coord(fields, 0, 0));
    let y0 = field_str(fields, "y0").unwrap_or_else(|| point_coord(fields, 0, 1));
    let x1 = field_str(fields, "x1").unwrap_or_else(|| point_coord(fields, 1, 0));
    let y1 = field_str(fields, "y1").unwrap_or_else(|| point_coord(fields, 1, 1));
    format!("bezier = {name}, {x0}, {y0}, {x1}, {y1}")
}

fn point_coord(fields: &BTreeMap<String, Value>, point: usize, axis: usize) -> String {
    fields
        .get("points")
        .and_then(Value::as_array)
        .and_then(|pts| pts.get(point))
        .and_then(Value::as_array)
        .and_then(|p| p.get(axis))
        .map(value_to_conf)
        .unwrap_or_else(|| "0".into())
}

fn format_workspace(fields: &BTreeMap<String, Value>) -> String {
    let workspace = field_str(fields, "workspace").unwrap_or_default();
    let mut parts = vec![workspace];
    for (k, v) in fields {
        if k == "workspace" {
            continue;
        }
        parts.push(format!("{k}:{}", value_to_conf(v)));
    }
    format!("workspace = {}", parts.join(", "))
}

fn field_str(fields: &BTreeMap<String, Value>, key: &str) -> Option<String> {
    fields.get(key).map(value_to_conf)
}

fn value_to_conf(value: &Value) -> String {
    match value {
        Value::String(s) => s.clone(),
        Value::Bool(b) => {
            if *b {
                "true".into()
            } else {
                "false".into()
            }
        }
        Value::Number(n) => n.to_string(),
        Value::Null => String::new(),
        other => other.to_string(),
    }
}

fn normalize_var_name(name: &str) -> Result<String, WriteError> {
    let name = name.trim().trim_start_matches('$');
    if name.is_empty() {
        return Err(WriteError::Invalid("variable name cannot be empty".into()));
    }
    if !name.chars().all(|c| c.is_ascii_alphanumeric() || c == '_') {
        return Err(WriteError::Invalid(format!(
            "invalid variable name '{name}'"
        )));
    }
    Ok(name.to_string())
}

fn rename_var_tokens(text: &str, old: &str, new: &str) -> String {
    let old = old.trim_start_matches('$');
    let new = new.trim_start_matches('$');
    text.replace(&format!("${old}"), &format!("${new}"))
}

fn original_keyword(path: &Path, line_no: u32) -> Option<String> {
    let source = std::fs::read_to_string(path).ok()?;
    let line = source.lines().nth(line_no.saturating_sub(1) as usize)?;
    split_key(line).map(|k| k.to_string())
}

fn keyword_value<'a>(line: &'a str, keyword: &str) -> Option<&'a str> {
    let (k, v) = split_kv_line(line)?;
    if k == keyword { Some(v) } else { None }
}

fn split_key(line: &str) -> Option<&str> {
    split_kv_line(line).map(|(k, _)| k)
}

fn split_kv_line(line: &str) -> Option<(&str, &str)> {
    let trimmed = line.trim();
    if trimmed.is_empty() || trimmed.starts_with('#') {
        return None;
    }
    let eq = trimmed.find('=')?;
    Some((trimmed[..eq].trim(), trimmed[eq + 1..].trim()))
}

fn split_kv_owned(line: &str) -> Option<(String, String)> {
    split_kv_line(line).map(|(k, v)| (k.to_string(), v.to_string()))
}

fn map_line(
    source: &str,
    line_no: u32,
    f: impl FnOnce(&str) -> String,
) -> Result<String, WriteError> {
    let starts = line_starts(source);
    let idx = line_no.saturating_sub(1) as usize;
    if idx >= starts.len() {
        return Err(WriteError::CallNotFound { line: line_no });
    }
    let start = starts[idx];
    let end = if idx + 1 < starts.len() {
        starts[idx + 1]
    } else {
        source.len()
    };
    let mut out = String::new();
    out.push_str(&source[..start]);
    out.push_str(&f(&source[start..end]));
    out.push_str(&source[end..]);
    Ok(out)
}

fn drop_line(source: &str, line_no: u32) -> Result<String, WriteError> {
    let starts = line_starts(source);
    let idx = line_no.saturating_sub(1) as usize;
    if idx >= starts.len() {
        return Err(WriteError::CallNotFound { line: line_no });
    }
    let start = starts[idx];
    let end = if idx + 1 < starts.len() {
        starts[idx + 1]
    } else {
        source.len()
    };
    let mut out = String::new();
    out.push_str(&source[..start]);
    out.push_str(&source[end..]);
    Ok(out)
}

fn line_starts(source: &str) -> Vec<usize> {
    let mut starts = vec![0];
    for (idx, ch) in source.char_indices() {
        if ch == '\n' && idx + 1 < source.len() {
            starts.push(idx + 1);
        }
    }
    if source.is_empty() {
        starts.clear();
    }
    starts
}

fn leading_ws(line: &str) -> &str {
    let trimmed = line.trim_start_matches([' ', '\t']);
    &line[..line.len() - trimmed.len()]
}

fn line_ending(line: &str) -> &str {
    if line.ends_with("\r\n") {
        "\r\n"
    } else if line.ends_with('\n') {
        "\n"
    } else {
        ""
    }
}

fn trailing_comment(line: &str) -> String {
    let mut quote = None;
    for (idx, ch) in line.char_indices() {
        if let Some(q) = quote {
            if ch == q {
                quote = None;
            }
            continue;
        }
        match ch {
            '"' | '\'' => quote = Some(ch),
            '#' => {
                let comment = line[idx..].trim_end_matches(['\r', '\n']);
                return format!(" {comment}");
            }
            _ => {}
        }
    }
    String::new()
}

fn strip_comment_owned(line: &str) -> String {
    let mut quote = None;
    for (idx, ch) in line.char_indices() {
        if let Some(q) = quote {
            if ch == q {
                quote = None;
            }
            continue;
        }
        match ch {
            '"' | '\'' => quote = Some(ch),
            '#' => return line[..idx].to_string(),
            _ => {}
        }
    }
    line.to_string()
}
