//! Disk-write layer for the Hyprland config.
//!
//! Every save/add/delete goes through [`write_config_atomic`] which snapshots
//! the file via `crate::backup` and renames a temp file into place.
//!
//! Lua configs keep the managed-section layout documented in `section.rs`.
//! Classic `.conf` files are edited in place by [`crate::conf`].

mod apply;
mod binds;
mod env;
pub(crate) mod error;
mod locate;
mod lua_text;
mod rules;
mod section;
mod settings;
mod spec_calls;
mod startup;
mod submaps;
mod variables;

use std::collections::BTreeMap;
use std::path::{Path, PathBuf};

use serde_json::Value;

use crate::bind::{BindCollection, Keybind};
use crate::conf::is_conf_path;
use crate::env::{EnvVar, Submap};
use crate::spec::SpecItem;
use crate::startup::StartupEntry;
use crate::variables::ConfigVariable;
use crate::window_rules::WindowRule;

pub use error::{WriteError, WriteMode, WriteResult};

fn conf_source(path: &str) -> bool {
    is_conf_path(Path::new(path))
}

pub fn apply_collection(
    config_path: &Path,
    collection: &BindCollection,
) -> Result<WriteResult, WriteError> {
    if is_conf_path(config_path) {
        crate::conf::apply_collection(config_path, collection)
    } else {
        apply::apply_collection(config_path, collection)
    }
}

pub fn save_bind(
    bind: &Keybind,
    name: &str,
    keys: &str,
    action: &str,
    shared_source: bool,
) -> Result<WriteResult, WriteError> {
    if conf_source(&bind.source_file) {
        crate::conf::save_bind(bind, name, keys, action, shared_source)
    } else {
        binds::save_bind(bind, name, keys, action, shared_source)
    }
}

pub fn save_bind_with_flags(
    bind: &Keybind,
    name: &str,
    keys: &str,
    action: &str,
    shared_source: bool,
    flags: Option<&[String]>,
) -> Result<WriteResult, WriteError> {
    if conf_source(&bind.source_file) {
        crate::conf::save_bind_with_flags(bind, name, keys, action, shared_source, flags)
    } else {
        binds::save_bind_with_flags(bind, name, keys, action, shared_source, flags)
    }
}

pub fn delete_bind(bind: &Keybind, shared_source: bool) -> Result<WriteResult, WriteError> {
    if conf_source(&bind.source_file) {
        crate::conf::delete_bind(bind, shared_source)
    } else {
        binds::delete_bind(bind, shared_source)
    }
}

pub fn add_bind(
    config_path: &Path,
    name: &str,
    keys: &str,
    action: &str,
    submap: &str,
) -> Result<WriteResult, WriteError> {
    if is_conf_path(config_path) {
        crate::conf::add_bind(config_path, name, keys, action, submap)
    } else {
        binds::add_bind(config_path, name, keys, action, submap)
    }
}

pub fn add_bind_with_flags(
    config_path: &Path,
    name: &str,
    keys: &str,
    action: &str,
    submap: &str,
    flags: &[String],
) -> Result<WriteResult, WriteError> {
    if is_conf_path(config_path) {
        crate::conf::add_bind_with_flags(config_path, name, keys, action, submap, flags)
    } else {
        binds::add_bind_with_flags(config_path, name, keys, action, submap, flags)
    }
}

pub fn add_env(config_path: &Path, name: &str, value: &str) -> Result<WriteResult, WriteError> {
    if is_conf_path(config_path) {
        crate::conf::add_env(config_path, name, value)
    } else {
        env::add_env(config_path, name, value)
    }
}

pub fn save_env(var: &EnvVar, name: &str, value: &str) -> Result<WriteResult, WriteError> {
    if conf_source(&var.source_file) {
        crate::conf::save_env(var, name, value)
    } else {
        env::save_env(var, name, value)
    }
}

pub fn delete_env(var: &EnvVar) -> Result<WriteResult, WriteError> {
    if conf_source(&var.source_file) {
        crate::conf::delete_env(var)
    } else {
        env::delete_env(var)
    }
}

pub fn add_window_rule(
    config_path: &Path,
    name: &str,
    match_props: &BTreeMap<String, Value>,
    effects: &BTreeMap<String, Value>,
) -> Result<WriteResult, WriteError> {
    if is_conf_path(config_path) {
        crate::conf::add_window_rule(config_path, name, match_props, effects)
    } else {
        rules::add_window_rule(config_path, name, match_props, effects)
    }
}

pub fn save_window_rule(
    rule: &WindowRule,
    name: &str,
    match_props: &BTreeMap<String, Value>,
    effects: &BTreeMap<String, Value>,
) -> Result<WriteResult, WriteError> {
    if conf_source(&rule.source_file) {
        crate::conf::save_window_rule(rule, name, match_props, effects)
    } else {
        rules::save_window_rule(rule, name, match_props, effects)
    }
}

pub fn delete_window_rule(rule: &WindowRule) -> Result<WriteResult, WriteError> {
    if conf_source(&rule.source_file) {
        crate::conf::delete_window_rule(rule)
    } else {
        rules::delete_window_rule(rule)
    }
}

pub fn add_layer_rule(
    config_path: &Path,
    name: &str,
    match_props: &BTreeMap<String, Value>,
    effects: &BTreeMap<String, Value>,
) -> Result<WriteResult, WriteError> {
    if is_conf_path(config_path) {
        crate::conf::add_layer_rule(config_path, name, match_props, effects)
    } else {
        rules::add_layer_rule(config_path, name, match_props, effects)
    }
}

pub fn save_layer_rule(
    rule: &WindowRule,
    name: &str,
    match_props: &BTreeMap<String, Value>,
    effects: &BTreeMap<String, Value>,
) -> Result<WriteResult, WriteError> {
    if conf_source(&rule.source_file) {
        crate::conf::save_layer_rule(rule, name, match_props, effects)
    } else {
        rules::save_layer_rule(rule, name, match_props, effects)
    }
}

pub fn delete_layer_rule(rule: &WindowRule) -> Result<WriteResult, WriteError> {
    if conf_source(&rule.source_file) {
        crate::conf::delete_layer_rule(rule)
    } else {
        rules::delete_layer_rule(rule)
    }
}

pub fn save_config_override(config_path: &Path, merged: &Value) -> Result<WriteResult, WriteError> {
    if is_conf_path(config_path) {
        crate::conf::save_config_override(config_path, merged)
    } else {
        settings::save_config_override(config_path, merged)
    }
}

pub fn add_monitor(
    config_path: &Path,
    fields: &BTreeMap<String, Value>,
) -> Result<WriteResult, WriteError> {
    if is_conf_path(config_path) {
        crate::conf::add_monitor(config_path, fields)
    } else {
        spec_calls::add_monitor(config_path, fields)
    }
}

pub fn save_monitor(
    item: &SpecItem,
    fields: &BTreeMap<String, Value>,
) -> Result<WriteResult, WriteError> {
    if conf_source(&item.source_file) {
        crate::conf::save_monitor(item, fields)
    } else {
        spec_calls::save_monitor(item, fields)
    }
}

pub fn delete_monitor(item: &SpecItem) -> Result<WriteResult, WriteError> {
    if conf_source(&item.source_file) {
        crate::conf::delete_monitor(item)
    } else {
        spec_calls::delete_monitor(item)
    }
}

pub fn add_device(
    config_path: &Path,
    fields: &BTreeMap<String, Value>,
) -> Result<WriteResult, WriteError> {
    if is_conf_path(config_path) {
        crate::conf::add_device(config_path, fields)
    } else {
        spec_calls::add_device(config_path, fields)
    }
}

pub fn save_device(
    item: &SpecItem,
    fields: &BTreeMap<String, Value>,
) -> Result<WriteResult, WriteError> {
    if conf_source(&item.source_file) {
        crate::conf::save_device(item, fields)
    } else {
        spec_calls::save_device(item, fields)
    }
}

pub fn delete_device(item: &SpecItem) -> Result<WriteResult, WriteError> {
    if conf_source(&item.source_file) {
        crate::conf::delete_device(item)
    } else {
        spec_calls::delete_device(item)
    }
}

pub fn add_gesture(
    config_path: &Path,
    fields: &BTreeMap<String, Value>,
) -> Result<WriteResult, WriteError> {
    if is_conf_path(config_path) {
        crate::conf::add_gesture(config_path, fields)
    } else {
        spec_calls::add_gesture(config_path, fields)
    }
}

pub fn save_gesture(
    item: &SpecItem,
    fields: &BTreeMap<String, Value>,
) -> Result<WriteResult, WriteError> {
    if conf_source(&item.source_file) {
        crate::conf::save_gesture(item, fields)
    } else {
        spec_calls::save_gesture(item, fields)
    }
}

pub fn delete_gesture(item: &SpecItem) -> Result<WriteResult, WriteError> {
    if conf_source(&item.source_file) {
        crate::conf::delete_gesture(item)
    } else {
        spec_calls::delete_gesture(item)
    }
}

pub fn add_animation(
    config_path: &Path,
    fields: &BTreeMap<String, Value>,
) -> Result<WriteResult, WriteError> {
    if is_conf_path(config_path) {
        crate::conf::add_animation(config_path, fields)
    } else {
        spec_calls::add_animation(config_path, fields)
    }
}

pub fn save_animation(
    item: &SpecItem,
    fields: &BTreeMap<String, Value>,
) -> Result<WriteResult, WriteError> {
    if conf_source(&item.source_file) {
        crate::conf::save_animation(item, fields)
    } else {
        spec_calls::save_animation(item, fields)
    }
}

pub fn delete_animation(item: &SpecItem) -> Result<WriteResult, WriteError> {
    if conf_source(&item.source_file) {
        crate::conf::delete_animation(item)
    } else {
        spec_calls::delete_animation(item)
    }
}

pub fn add_curve(
    config_path: &Path,
    name: &str,
    fields: &BTreeMap<String, Value>,
) -> Result<WriteResult, WriteError> {
    if is_conf_path(config_path) {
        crate::conf::add_curve(config_path, name, fields)
    } else {
        spec_calls::add_curve(config_path, name, fields)
    }
}

pub fn save_curve(
    item: &SpecItem,
    name: &str,
    fields: &BTreeMap<String, Value>,
) -> Result<WriteResult, WriteError> {
    if conf_source(&item.source_file) {
        crate::conf::save_curve(item, name, fields)
    } else {
        spec_calls::save_curve(item, name, fields)
    }
}

pub fn delete_curve(item: &SpecItem) -> Result<WriteResult, WriteError> {
    if conf_source(&item.source_file) {
        crate::conf::delete_curve(item)
    } else {
        spec_calls::delete_curve(item)
    }
}

pub fn add_workspace_rule(
    config_path: &Path,
    fields: &BTreeMap<String, Value>,
) -> Result<WriteResult, WriteError> {
    if is_conf_path(config_path) {
        crate::conf::add_workspace_rule(config_path, fields)
    } else {
        spec_calls::add_workspace_rule(config_path, fields)
    }
}

pub fn save_workspace_rule(
    item: &SpecItem,
    fields: &BTreeMap<String, Value>,
) -> Result<WriteResult, WriteError> {
    if conf_source(&item.source_file) {
        crate::conf::save_workspace_rule(item, fields)
    } else {
        spec_calls::save_workspace_rule(item, fields)
    }
}

pub fn delete_workspace_rule(item: &SpecItem) -> Result<WriteResult, WriteError> {
    if conf_source(&item.source_file) {
        crate::conf::delete_workspace_rule(item)
    } else {
        spec_calls::delete_workspace_rule(item)
    }
}

pub fn scale_animation_speeds(
    items: &[SpecItem],
    base_speeds: &[f64],
    duration_factor: f64,
) -> Result<(usize, Vec<String>), WriteError> {
    if items
        .first()
        .is_some_and(|item| conf_source(&item.source_file))
    {
        crate::conf::scale_animation_speeds(items, base_speeds, duration_factor)
    } else {
        spec_calls::scale_animation_speeds(items, base_speeds, duration_factor)
    }
}

pub fn add_startup(
    config_path: &Path,
    command: &str,
    when: &str,
    workspace: &str,
) -> Result<WriteResult, WriteError> {
    if is_conf_path(config_path) {
        crate::conf::add_startup(config_path, command, when, workspace)
    } else {
        startup::add_startup(config_path, command, when, workspace)
    }
}

pub fn save_startup(
    entry: &StartupEntry,
    command: &str,
    when: &str,
    workspace: &str,
) -> Result<WriteResult, WriteError> {
    if conf_source(&entry.source_file) {
        crate::conf::save_startup(entry, command, when, workspace)
    } else {
        startup::save_startup(entry, command, when, workspace)
    }
}

pub fn delete_startup(entry: &StartupEntry) -> Result<WriteResult, WriteError> {
    if conf_source(&entry.source_file) {
        crate::conf::delete_startup(entry)
    } else {
        startup::delete_startup(entry)
    }
}

pub fn add_submap(config_path: &Path, name: &str) -> Result<WriteResult, WriteError> {
    if is_conf_path(config_path) {
        crate::conf::add_submap(config_path, name)
    } else {
        submaps::add_submap(config_path, name)
    }
}

pub fn delete_submap(submap: &Submap) -> Result<WriteResult, WriteError> {
    if conf_source(&submap.source_file) {
        crate::conf::delete_submap(submap)
    } else {
        submaps::delete_submap(submap)
    }
}

pub fn rename_submap(submap: &Submap, new_name: &str) -> Result<WriteResult, WriteError> {
    if conf_source(&submap.source_file) {
        crate::conf::rename_submap(submap, new_name)
    } else {
        submaps::rename_submap(submap, new_name)
    }
}

pub fn edit_submap_reset(submap: &Submap, reset: &str) -> Result<WriteResult, WriteError> {
    if conf_source(&submap.source_file) {
        crate::conf::edit_submap_reset(submap, reset)
    } else {
        submaps::edit_submap_reset(submap, reset)
    }
}

pub fn add_variable(
    config_path: &Path,
    name: &str,
    value: &str,
) -> Result<WriteResult, WriteError> {
    if is_conf_path(config_path) {
        crate::conf::add_variable(config_path, name, value)
    } else {
        variables::add_variable(config_path, name, value)
    }
}

pub fn save_variable(
    var: &ConfigVariable,
    new_name: &str,
    new_value: &str,
    related_files: &[PathBuf],
    existing_names: &[String],
) -> Result<WriteResult, WriteError> {
    if conf_source(&var.source_file) {
        crate::conf::save_variable(var, new_name, new_value, related_files, existing_names)
    } else {
        variables::save_variable(var, new_name, new_value, related_files, existing_names)
    }
}

pub fn delete_variable(var: &ConfigVariable) -> Result<WriteResult, WriteError> {
    if conf_source(&var.source_file) {
        crate::conf::delete_variable(var)
    } else {
        variables::delete_variable(var)
    }
}
