//! Line-oriented classic `hyprland.conf` parser and collector.

use std::collections::{BTreeMap, BTreeSet, HashMap};
use std::fs;
use std::path::{Path, PathBuf};

use serde_json::{Value, json};

use crate::bind::{BindCollection, Keybind};
use crate::conf::action::classic_to_lua;
use crate::conf::resolve_source_path;
use crate::env::{EnvVar, Submap};
use crate::settings_config;
use crate::spec::SpecItem;
use crate::startup::StartupEntry;
use crate::variables::ConfigVariable;
use crate::window_rules::WindowRule;

#[derive(Debug, Clone)]
pub struct ConfDiagnostic {
    pub file: PathBuf,
    pub line: u32,
    pub message: String,
}

#[derive(Debug, Clone, Default)]
pub struct ConfReport {
    pub files: Vec<PathBuf>,
    pub diagnostics: Vec<ConfDiagnostic>,
}

struct Collector {
    collection: BindCollection,
    vars: HashMap<String, String>,
    diagnostics: Vec<ConfDiagnostic>,
    visiting: BTreeSet<PathBuf>,
    seen: BTreeSet<PathBuf>,
}

pub fn collect(entry: &Path) -> Result<BindCollection, String> {
    let mut collector = Collector {
        collection: BindCollection {
            config_path: entry.to_path_buf(),
            config_dir: entry
                .parent()
                .unwrap_or_else(|| Path::new("."))
                .to_path_buf(),
            binds: Vec::new(),
            window_rules: Vec::new(),
            workspace_rules: Vec::new(),
            layer_rules: Vec::new(),
            monitors: Vec::new(),
            devices: Vec::new(),
            gestures: Vec::new(),
            curves: Vec::new(),
            animations: Vec::new(),
            env: Vec::new(),
            submaps: Vec::new(),
            startup: Vec::new(),
            config_merged: json!({}),
            variables: Vec::new(),
            files: Vec::new(),
            error: None,
        },
        vars: HashMap::new(),
        diagnostics: Vec::new(),
        visiting: BTreeSet::new(),
        seen: BTreeSet::new(),
    };
    collector.parse_file(entry, "")?;
    if !collector.diagnostics.is_empty() {
        collector.collection.error = Some(
            collector
                .diagnostics
                .iter()
                .map(|d| format!("{}:{}: {}", d.file.display(), d.line, d.message))
                .collect::<Vec<_>>()
                .join("; "),
        );
    }
    collector.collection.files.sort();
    collector.collection.files.dedup();
    Ok(collector.collection)
}

pub fn validate(entry: &Path) -> ConfReport {
    let mut report = ConfReport::default();
    match collect(entry) {
        Ok(collection) => {
            report.files = collection.files;
            if let Some(err) = collection.error {
                for part in err.split("; ") {
                    report.diagnostics.push(ConfDiagnostic {
                        file: entry.to_path_buf(),
                        line: 0,
                        message: part.to_string(),
                    });
                }
            }
        }
        Err(err) => report.diagnostics.push(ConfDiagnostic {
            file: entry.to_path_buf(),
            line: 0,
            message: err,
        }),
    }
    report
}

pub fn collect_source_files(entry: &Path) -> Vec<PathBuf> {
    match collect(entry) {
        Ok(collection) => {
            let mut files = collection.files;
            if !files.iter().any(|p| p == entry) {
                files.insert(0, entry.to_path_buf());
            }
            files
        }
        Err(_) => vec![entry.to_path_buf()],
    }
}

impl Collector {
    fn parse_file(&mut self, path: &Path, current_submap: &str) -> Result<(), String> {
        let canonical = fs::canonicalize(path).unwrap_or_else(|_| path.to_path_buf());
        if self.visiting.contains(&canonical) {
            self.diagnostics.push(ConfDiagnostic {
                file: path.to_path_buf(),
                line: 0,
                message: format!("cyclic source = {}", path.display()),
            });
            return Ok(());
        }
        if !self.seen.insert(canonical.clone()) && !self.visiting.contains(&canonical) {
            // Already fully parsed via another source edge.
            if self.collection.files.iter().any(|p| p == path) {
                return Ok(());
            }
        }
        self.visiting.insert(canonical.clone());
        if !self.collection.files.iter().any(|p| p == path) {
            self.collection.files.push(path.to_path_buf());
        }

        let text =
            fs::read_to_string(path).map_err(|e| format!("cannot read {}: {e}", path.display()))?;
        let mut section_stack: Vec<String> = Vec::new();
        let mut device_fields: BTreeMap<String, Value> = BTreeMap::new();
        let mut device_line = 0u32;
        let mut in_device = false;
        let mut submap = current_submap.to_string();

        for (idx, raw_line) in text.lines().enumerate() {
            let line_no = (idx + 1) as u32;
            let stripped = strip_comment(raw_line);
            let trimmed = stripped.trim();
            if trimmed.is_empty() {
                continue;
            }

            if trimmed == "}" {
                if in_device && section_stack.last().is_some_and(|s| s == "device") {
                    self.push_device(path, device_line, std::mem::take(&mut device_fields));
                    in_device = false;
                }
                if section_stack.pop().is_none() {
                    self.diagnostics.push(ConfDiagnostic {
                        file: path.to_path_buf(),
                        line: line_no,
                        message: "unmatched closing brace".into(),
                    });
                }
                continue;
            }

            if let Some(name) = section_open(trimmed) {
                section_stack.push(name.clone());
                if name == "device" {
                    in_device = true;
                    device_fields.clear();
                    device_line = line_no;
                }
                continue;
            }

            let Some((key, value)) = split_kv(trimmed) else {
                self.diagnostics.push(ConfDiagnostic {
                    file: path.to_path_buf(),
                    line: line_no,
                    message: format!("expected `key = value`, got `{trimmed}`"),
                });
                continue;
            };

            if key.starts_with('$') {
                let name = key.trim_start_matches('$').to_string();
                if name.is_empty() {
                    self.diagnostics.push(ConfDiagnostic {
                        file: path.to_path_buf(),
                        line: line_no,
                        message: "empty variable name".into(),
                    });
                    continue;
                }
                let expanded = self.expand(value);
                self.vars.insert(name.clone(), expanded.clone());
                if !self.collection.variables.iter().any(|v| v.name == name) {
                    self.collection.variables.push(ConfigVariable {
                        name,
                        value: expanded,
                        source_file: path.display().to_string(),
                        source_line: line_no,
                    });
                }
                continue;
            }

            if key == "source" {
                self.include_source(path, line_no, value, &submap)?;
                continue;
            }

            if in_device {
                device_fields.insert(key.to_string(), parse_scalar(&self.expand(value)));
                continue;
            }

            if !section_stack.is_empty() {
                self.apply_section_value(path, line_no, &section_stack, key, value);
                continue;
            }

            self.apply_keyword(path, line_no, key, value, &mut submap)?;
        }

        if !section_stack.is_empty() {
            self.diagnostics.push(ConfDiagnostic {
                file: path.to_path_buf(),
                line: 0,
                message: format!("unclosed section `{}`", section_stack.join(".")),
            });
        }

        self.visiting.remove(&canonical);
        Ok(())
    }

    fn include_source(
        &mut self,
        from: &Path,
        line_no: u32,
        raw: &str,
        submap: &str,
    ) -> Result<(), String> {
        let expanded = self.expand(raw);
        let resolved = resolve_source_path(from, &expanded);
        let targets = match expand_glob(&resolved) {
            Ok(paths) => paths,
            Err(err) => {
                self.diagnostics.push(ConfDiagnostic {
                    file: from.to_path_buf(),
                    line: line_no,
                    message: err,
                });
                return Ok(());
            }
        };
        if targets.is_empty() {
            self.diagnostics.push(ConfDiagnostic {
                file: from.to_path_buf(),
                line: line_no,
                message: format!("source target not found: {}", resolved.display()),
            });
            return Ok(());
        }
        for target in targets {
            if !target.is_file() {
                self.diagnostics.push(ConfDiagnostic {
                    file: from.to_path_buf(),
                    line: line_no,
                    message: format!("source target is not a file: {}", target.display()),
                });
                continue;
            }
            self.parse_file(&target, submap)?;
        }
        Ok(())
    }

    fn apply_keyword(
        &mut self,
        path: &Path,
        line_no: u32,
        key: &str,
        value: &str,
        submap: &mut String,
    ) -> Result<(), String> {
        let src = path.display().to_string();
        if is_bind_keyword(key) {
            self.push_bind(path, line_no, key, value, submap);
            return Ok(());
        }
        match key {
            "submap" => {
                let name = self.expand(value);
                let name = name.trim();
                if name.eq_ignore_ascii_case("reset") || name.is_empty() {
                    submap.clear();
                } else {
                    *submap = name.to_string();
                    if !self.collection.submaps.iter().any(|s| s.name == *submap) {
                        self.collection.submaps.push(Submap {
                            name: submap.clone(),
                            reset: String::new(),
                            source_file: src,
                            source_line: line_no,
                            bind_count: 0,
                            id: 0,
                        });
                    }
                }
            }
            "env" | "envd" => {
                let expanded = self.expand(value);
                let (name, val) = split_first_comma(&expanded);
                self.collection.env.push(EnvVar {
                    name: name.trim().to_string(),
                    value: val.trim().to_string(),
                    source_file: src,
                    source_line: line_no,
                });
            }
            "exec-once" => self.push_startup(path, line_no, "start", value),
            "exec" => self.push_startup(path, line_no, "reload", value),
            "exec-shutdown" => self.push_startup(path, line_no, "shutdown", value),
            "monitor" => self.push_monitor(path, line_no, value),
            "bezier" => self.push_bezier(path, line_no, value),
            "animation" => self.push_animation(path, line_no, value),
            "gesture" => self.push_gesture(path, line_no, value),
            "windowrule" | "windowrulev2" => self.push_window_rule(path, line_no, key, value),
            "layerrule" => self.push_layer_rule(path, line_no, value),
            "workspace" => self.push_workspace(path, line_no, value),
            other => {
                // Top-level look & feel keys such as `gaps_in = 5`.
                let expanded = self.expand(value);
                settings_config::set_path(
                    &mut self.collection.config_merged,
                    &["general", other],
                    parse_scalar(&expanded),
                );
            }
        }
        Ok(())
    }

    fn apply_section_value(
        &mut self,
        path: &Path,
        line_no: u32,
        stack: &[String],
        key: &str,
        value: &str,
    ) {
        let expanded = self.expand(value);
        if stack.first().is_some_and(|s| s == "device") {
            return;
        }
        if key == "gesture" || (stack.last().is_some_and(|s| s == "gestures") && key == "gesture") {
            self.push_gesture(path, line_no, &expanded);
            return;
        }
        let mut dotted = stack.to_vec();
        dotted.extend(key.split('.').map(|s| s.to_string()));
        let refs: Vec<&str> = dotted.iter().map(String::as_str).collect();
        settings_config::set_path(
            &mut self.collection.config_merged,
            &refs,
            parse_scalar(&expanded),
        );
        let _ = (path, line_no);
    }

    fn push_bind(&mut self, path: &Path, line_no: u32, keyword: &str, value: &str, submap: &str) {
        let flags_part = keyword.strip_prefix("bind").unwrap_or("");
        let mut flags = bind_flags(flags_part);
        let expanded = self.expand(value);
        let parts = split_commas(&expanded);
        if parts.len() < 3 {
            self.diagnostics.push(ConfDiagnostic {
                file: path.to_path_buf(),
                line: line_no,
                message: format!("bind needs MODS, KEY, DISPATCHER — got `{expanded}`"),
            });
            return;
        }
        let mods = parts[0].trim();
        let key = parts[1].trim();
        let has_desc = flags_part.contains('d');
        let (description, dispatcher, params) = if has_desc {
            if parts.len() < 4 {
                self.diagnostics.push(ConfDiagnostic {
                    file: path.to_path_buf(),
                    line: line_no,
                    message: "bindd needs MODS, KEY, DESCRIPTION, DISPATCHER".into(),
                });
                return;
            }
            (
                parts[2].trim().to_string(),
                parts[3].trim().to_string(),
                parts.get(4..).unwrap_or(&[]).join(","),
            )
        } else {
            (
                String::new(),
                parts[2].trim().to_string(),
                parts.get(3..).unwrap_or(&[]).join(","),
            )
        };
        flags.retain(|f| f != "description");
        let keys = format_keys(mods, key);
        let action = classic_to_lua(&dispatcher, params.trim());
        self.collection.binds.push(Keybind {
            keys,
            action,
            flags,
            description,
            submap: submap.to_string(),
            source_file: path.display().to_string(),
            source_line: line_no,
            name: String::new(),
            id: 0,
        });
    }

    fn push_startup(&mut self, path: &Path, line_no: u32, when: &str, value: &str) {
        self.collection.startup.push(StartupEntry {
            command: self.expand(value),
            when: when.into(),
            workspace: String::new(),
            source_file: path.display().to_string(),
            source_line: line_no,
            id: 0,
        });
    }

    fn push_monitor(&mut self, path: &Path, line_no: u32, value: &str) {
        let expanded = self.expand(value);
        let parts = split_commas(&expanded);
        let mut fields = BTreeMap::new();
        let name = parts
            .first()
            .map(|s| s.trim().to_string())
            .unwrap_or_default();
        fields.insert("output".into(), json!(name.clone()));
        if parts.get(1).is_some_and(|s| s.trim() == "disable") {
            fields.insert("disabled".into(), json!(true));
        } else {
            if let Some(mode) = parts.get(1) {
                fields.insert("mode".into(), json!(mode.trim()));
            }
            if let Some(pos) = parts.get(2) {
                fields.insert("position".into(), json!(pos.trim()));
            }
            if let Some(scale) = parts.get(3) {
                fields.insert("scale".into(), parse_scalar(scale.trim()));
            }
            for extra in parts.iter().skip(4) {
                if let Some((k, v)) = extra.split_once(',') {
                    fields.insert(k.trim().to_string(), parse_scalar(v.trim()));
                } else if let Some((k, v)) = extra.split_once(' ') {
                    fields.insert(k.trim().to_string(), parse_scalar(v.trim()));
                }
            }
        }
        self.collection.monitors.push(SpecItem {
            name: name.clone(),
            fields,
            source_file: path.display().to_string(),
            source_line: line_no,
            id: 0,
            display_name: name,
        });
    }

    fn push_device(&mut self, path: &Path, line_no: u32, fields: BTreeMap<String, Value>) {
        let name = fields
            .get("name")
            .and_then(Value::as_str)
            .unwrap_or("")
            .to_string();
        self.collection.devices.push(SpecItem {
            name: name.clone(),
            fields,
            source_file: path.display().to_string(),
            source_line: line_no,
            id: 0,
            display_name: name,
        });
    }

    fn push_bezier(&mut self, path: &Path, line_no: u32, value: &str) {
        let expanded = self.expand(value);
        let parts = split_commas(&expanded);
        let name = parts
            .first()
            .map(|s| s.trim().to_string())
            .unwrap_or_default();
        let mut fields = BTreeMap::new();
        fields.insert("type".into(), json!("bezier"));
        let nums: Vec<f64> = parts
            .iter()
            .skip(1)
            .filter_map(|p| p.trim().parse().ok())
            .collect();
        if nums.len() >= 4 {
            fields.insert(
                "points".into(),
                json!([[nums[0], nums[1]], [nums[2], nums[3]]]),
            );
            fields.insert("x0".into(), json!(nums[0]));
            fields.insert("y0".into(), json!(nums[1]));
            fields.insert("x1".into(), json!(nums[2]));
            fields.insert("y1".into(), json!(nums[3]));
        }
        self.collection.curves.push(SpecItem {
            name: name.clone(),
            fields,
            source_file: path.display().to_string(),
            source_line: line_no,
            id: 0,
            display_name: name,
        });
    }

    fn push_animation(&mut self, path: &Path, line_no: u32, value: &str) {
        let expanded = self.expand(value);
        let parts = split_commas(&expanded);
        let leaf = parts
            .first()
            .map(|s| s.trim().to_string())
            .unwrap_or_default();
        let mut fields = BTreeMap::new();
        fields.insert("leaf".into(), json!(leaf.clone()));
        if let Some(on) = parts.get(1) {
            fields.insert("enabled".into(), json!(is_truthy(on.trim())));
        }
        if let Some(speed) = parts.get(2) {
            fields.insert("speed".into(), parse_scalar(speed.trim()));
        }
        if let Some(curve) = parts.get(3) {
            fields.insert("bezier".into(), json!(curve.trim()));
        }
        if let Some(style) = parts.get(4) {
            fields.insert("style".into(), json!(style.trim()));
        }
        self.collection.animations.push(SpecItem {
            name: leaf.clone(),
            fields,
            source_file: path.display().to_string(),
            source_line: line_no,
            id: 0,
            display_name: leaf,
        });
    }

    fn push_gesture(&mut self, path: &Path, line_no: u32, value: &str) {
        let expanded = self.expand(value);
        let parts = split_commas(&expanded);
        let mut fields = BTreeMap::new();
        if let Some(fingers) = parts.first() {
            fields.insert("fingers".into(), parse_scalar(fingers.trim()));
        }
        if let Some(dir) = parts.get(1) {
            fields.insert("direction".into(), json!(dir.trim()));
        }
        if let Some(action) = parts.get(2) {
            fields.insert("action".into(), json!(action.trim()));
        }
        for extra in parts.iter().skip(3) {
            fields.insert("mods".into(), json!(extra.trim()));
        }
        let action = fields
            .get("action")
            .and_then(Value::as_str)
            .unwrap_or("")
            .to_string();
        self.collection.gestures.push(SpecItem {
            name: action.clone(),
            fields,
            source_file: path.display().to_string(),
            source_line: line_no,
            id: 0,
            display_name: action,
        });
    }

    fn push_window_rule(&mut self, path: &Path, line_no: u32, keyword: &str, value: &str) {
        let expanded = self.expand(value);
        let parts = split_commas(&expanded);
        if parts.is_empty() {
            return;
        }
        let (effect_key, effect_val) = split_rule_effect(parts[0].trim());
        let mut effects = BTreeMap::new();
        effects.insert(effect_key, effect_val);
        let mut match_props = BTreeMap::new();
        for part in parts.iter().skip(1) {
            let part = part.trim();
            if let Some((k, v)) = part.split_once(':') {
                match_props.insert(k.trim().to_string(), json!(v.trim()));
            } else if keyword == "windowrule" {
                match_props.insert("title".into(), json!(part));
            } else {
                match_props.insert("class".into(), json!(part));
            }
        }
        self.collection.window_rules.push(WindowRule {
            name: String::new(),
            match_props,
            effects,
            enabled: None,
            source_file: path.display().to_string(),
            source_line: line_no,
            id: 0,
            display_name: String::new(),
        });
    }

    fn push_layer_rule(&mut self, path: &Path, line_no: u32, value: &str) {
        let expanded = self.expand(value);
        let parts = split_commas(&expanded);
        if parts.is_empty() {
            return;
        }
        let (effect_key, effect_val) = split_rule_effect(parts[0].trim());
        let mut effects = BTreeMap::new();
        effects.insert(effect_key, effect_val);
        let mut match_props = BTreeMap::new();
        if let Some(ns) = parts.get(1) {
            match_props.insert("namespace".into(), json!(ns.trim()));
        }
        self.collection.layer_rules.push(WindowRule {
            name: String::new(),
            match_props,
            effects,
            enabled: None,
            source_file: path.display().to_string(),
            source_line: line_no,
            id: 0,
            display_name: String::new(),
        });
    }

    fn push_workspace(&mut self, path: &Path, line_no: u32, value: &str) {
        let expanded = self.expand(value);
        let parts = split_commas(&expanded);
        let workspace = parts
            .first()
            .map(|s| s.trim().to_string())
            .unwrap_or_default();
        let mut fields = BTreeMap::new();
        fields.insert("workspace".into(), json!(workspace.clone()));
        for part in parts.iter().skip(1) {
            let part = part.trim();
            if let Some((k, v)) = part.split_once(':') {
                fields.insert(k.trim().to_string(), parse_scalar(v.trim()));
            }
        }
        self.collection.workspace_rules.push(SpecItem {
            name: workspace.clone(),
            fields,
            source_file: path.display().to_string(),
            source_line: line_no,
            id: 0,
            display_name: workspace,
        });
    }

    fn expand(&self, input: &str) -> String {
        expand_vars(input, &self.vars)
    }
}

fn is_bind_keyword(key: &str) -> bool {
    let Some(rest) = key.strip_prefix("bind") else {
        return false;
    };
    rest.chars().all(|c| c.is_ascii_alphabetic())
}

fn bind_flags(flags: &str) -> Vec<String> {
    let mut out = Vec::new();
    for ch in flags.chars() {
        let name = match ch {
            'l' => "locked",
            'r' => "release",
            'e' => "repeating",
            'n' => "non_consuming",
            'm' => "mouse",
            't' => "transparent",
            'i' => "ignore_mods",
            'o' => "long_press",
            'p' => "dont_inhibit",
            'c' => "click",
            'g' => "drag",
            'u' => "submap_universal",
            'd' => "description",
            _ => continue,
        };
        if !out.iter().any(|f| f == name) {
            out.push(name.to_string());
        }
    }
    out
}

fn format_keys(mods: &str, key: &str) -> String {
    let mut parts: Vec<String> = mods
        .split(|c: char| c.is_whitespace() || c == '+')
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(|s| s.to_string())
        .collect();
    if !key.is_empty() {
        parts.push(key.to_string());
    }
    parts.join(" + ")
}

pub(crate) fn keys_to_classic(keys: &str) -> (String, String) {
    let parts: Vec<&str> = keys
        .split('+')
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .collect();
    if parts.is_empty() {
        return (String::new(), String::new());
    }
    if parts.len() == 1 {
        return (String::new(), parts[0].to_string());
    }
    let key = parts[parts.len() - 1].to_string();
    let mods = parts[..parts.len() - 1].join(" ");
    (mods, key)
}

fn split_kv(line: &str) -> Option<(&str, &str)> {
    let eq = line.find('=')?;
    Some((line[..eq].trim(), line[eq + 1..].trim()))
}

fn section_open(line: &str) -> Option<String> {
    let trimmed = line.trim();
    let name = trimmed.strip_suffix('{')?.trim();
    if name.is_empty() || name.contains('=') {
        return None;
    }
    Some(name.to_string())
}

fn strip_comment(line: &str) -> &str {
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
            '#' => return &line[..idx],
            _ => {}
        }
    }
    line
}

fn split_commas(value: &str) -> Vec<String> {
    value.split(',').map(|s| s.to_string()).collect()
}

fn split_first_comma(value: &str) -> (&str, &str) {
    match value.split_once(',') {
        Some((a, b)) => (a, b),
        None => (value, ""),
    }
}

fn split_rule_effect(raw: &str) -> (String, Value) {
    let mut parts = raw.splitn(2, char::is_whitespace);
    let key = parts.next().unwrap_or(raw).trim().to_string();
    match parts.next() {
        Some(rest) if !rest.trim().is_empty() => (key, parse_scalar(rest.trim())),
        _ => (key, json!(true)),
    }
}

fn parse_scalar(raw: &str) -> Value {
    let raw = raw.trim();
    if raw.eq_ignore_ascii_case("true") || raw.eq_ignore_ascii_case("yes") || raw == "on" {
        return json!(true);
    }
    if raw.eq_ignore_ascii_case("false") || raw.eq_ignore_ascii_case("no") || raw == "off" {
        return json!(false);
    }
    if let Ok(i) = raw.parse::<i64>() {
        return json!(i);
    }
    if let Ok(f) = raw.parse::<f64>() {
        return json!(f);
    }
    json!(raw)
}

fn is_truthy(raw: &str) -> bool {
    matches!(
        raw.trim().to_ascii_lowercase().as_str(),
        "1" | "true" | "yes" | "on"
    )
}

fn expand_vars(input: &str, vars: &HashMap<String, String>) -> String {
    if !input.contains('$') || vars.is_empty() {
        return input.to_string();
    }
    let mut names: Vec<&String> = vars.keys().collect();
    names.sort_by_key(|n| std::cmp::Reverse(n.len()));
    let mut out = input.to_string();
    for name in names {
        let token = format!("${name}");
        if out.contains(&token) {
            out = out.replace(&token, &vars[name]);
        }
    }
    out
}

fn expand_glob(path: &Path) -> Result<Vec<PathBuf>, String> {
    let raw = path.to_string_lossy();
    if !raw.contains('*') && !raw.contains('?') {
        return Ok(if path.exists() {
            vec![path.to_path_buf()]
        } else {
            Vec::new()
        });
    }
    if raw.contains("**") {
        return Err("recursive `**` globs are not supported in source =".into());
    }
    let parent = path.parent().unwrap_or_else(|| Path::new("."));
    let pattern = path
        .file_name()
        .and_then(|n| n.to_str())
        .ok_or_else(|| "invalid glob in source =".to_string())?;
    if parent.to_string_lossy().contains('*') || parent.to_string_lossy().contains('?') {
        return Err("globs are only supported in the last path component of source =".into());
    }
    let mut matches = Vec::new();
    let entries =
        fs::read_dir(parent).map_err(|e| format!("cannot glob {}: {e}", parent.display()))?;
    for ent in entries.flatten() {
        let name = ent.file_name();
        let Some(name) = name.to_str() else {
            continue;
        };
        if glob_match(pattern, name) {
            matches.push(ent.path());
        }
    }
    matches.sort();
    Ok(matches)
}

fn glob_match(pattern: &str, name: &str) -> bool {
    glob_match_inner(pattern.as_bytes(), name.as_bytes())
}

fn glob_match_inner(pattern: &[u8], name: &[u8]) -> bool {
    match (pattern.first(), name.first()) {
        (None, None) => true,
        (Some(b'*'), _) => {
            glob_match_inner(&pattern[1..], name)
                || (!name.is_empty() && glob_match_inner(pattern, &name[1..]))
        }
        (Some(b'?'), Some(_)) => glob_match_inner(&pattern[1..], &name[1..]),
        (Some(p), Some(n)) if p == n => glob_match_inner(&pattern[1..], &name[1..]),
        _ => false,
    }
}
