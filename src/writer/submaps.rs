//! Submap CRUD: `hl.define_submap("name", function() … end)` blocks.
//!
//! A new bind can either be inserted into an existing managed submap block or
//! create a new one. `find_define_submap_span` balances `function` / `end`
//! to find the closing `end)` even when binds span multiple lines.

use std::path::Path;

use crate::env::Submap;
use crate::keys::lua_string_literal;
use crate::writer::error::{WriteError, WriteMode, WriteResult, ok_result, write_config_atomic};
use crate::writer::section::{
    MANAGED_SUBMAPS_BEGIN, MANAGED_SUBMAPS_END, append_into_section, ensure_managed_section,
    insert_into_managed_section,
};

pub fn add_submap(config_path: &Path, name: &str) -> Result<WriteResult, WriteError> {
    let name = name.trim();
    if name.is_empty() {
        return Err(WriteError::Invalid("submap name cannot be empty".into()));
    }
    if name == "reset" || name == "global" {
        return Err(WriteError::Invalid(format!("'{name}' is reserved")));
    }
    if !config_path.is_file() {
        return Err(WriteError::Missing(config_path.display().to_string()));
    }
    let source = std::fs::read_to_string(config_path)?;
    if find_define_submap_span(&source, name).is_some() {
        return Err(WriteError::Invalid(format!(
            "submap '{name}' already exists"
        )));
    }
    let block = format!(
        "hl.define_submap({}, function()\n  -- binds for {name}\nend)",
        lua_string_literal(name)
    );
    append_into_section(
        config_path,
        MANAGED_SUBMAPS_BEGIN,
        MANAGED_SUBMAPS_END,
        &block,
        WriteMode::Appended,
    )
}

pub fn delete_submap(submap: &Submap) -> Result<WriteResult, WriteError> {
    let name = submap.name.trim();
    if name.is_empty() {
        return Err(WriteError::Invalid("submap name empty".into()));
    }
    if submap.bind_count > 0 {
        return Err(WriteError::Invalid(format!(
            "submap '{name}' still has {} bind(s); move or delete them first",
            submap.bind_count
        )));
    }
    if submap.source_file.is_empty() {
        return Err(WriteError::Invalid("submap has no source location".into()));
    }
    let path = Path::new(&submap.source_file);
    if !path.is_file() {
        return Err(WriteError::Missing(submap.source_file.clone()));
    }
    let source = std::fs::read_to_string(path)?;
    let Some((start, end)) = find_define_submap_span(&source, name) else {
        return Err(WriteError::Invalid(format!(
            "could not find hl.define_submap(\"{name}\")"
        )));
    };
    let mut line_end = end;
    while line_end < source.len() && source.as_bytes()[line_end] != b'\n' {
        line_end += 1;
    }
    if line_end < source.len() {
        line_end += 1;
    }
    let mut updated = String::new();
    updated.push_str(&source[..start]);
    updated.push_str(&source[line_end..]);
    write_config_atomic(path, &updated)?;
    Ok(ok_result(path.display().to_string(), WriteMode::InPlace))
}

/// Rename a submap in place and rewrite `hl.dsp.submap("old")` call sites in the same file.
pub fn rename_submap(submap: &Submap, new_name: &str) -> Result<WriteResult, WriteError> {
    let old_name = submap.name.trim();
    let new_name = new_name.trim();
    if old_name.is_empty() {
        return Err(WriteError::Invalid("submap name empty".into()));
    }
    if new_name.is_empty() {
        return Err(WriteError::Invalid(
            "new submap name cannot be empty".into(),
        ));
    }
    if new_name == "reset" || new_name == "global" {
        return Err(WriteError::Invalid(format!("'{new_name}' is reserved")));
    }
    if old_name == new_name {
        return Err(WriteError::Invalid("submap name is unchanged".into()));
    }
    if submap.source_file.is_empty() {
        return Err(WriteError::Invalid("submap has no source location".into()));
    }
    let path = Path::new(&submap.source_file);
    if !path.is_file() {
        return Err(WriteError::Missing(submap.source_file.clone()));
    }
    let source = std::fs::read_to_string(path)?;
    if find_define_submap_span(&source, new_name).is_some() {
        return Err(WriteError::Invalid(format!(
            "submap '{new_name}' already exists"
        )));
    }
    let Some((start, end)) = find_define_submap_span(&source, old_name) else {
        return Err(WriteError::Invalid(format!(
            "could not find hl.define_submap(\"{old_name}\")"
        )));
    };
    let header = rewrite_define_submap_header(&source[start..end], new_name, None)?;
    let mut updated = String::with_capacity(source.len() + header.len());
    updated.push_str(&source[..start]);
    updated.push_str(&header);
    updated.push_str(&source[end..]);
    updated = rewrite_submap_dispatcher_calls(&updated, old_name, new_name);
    write_config_atomic(path, &updated)?;
    Ok(ok_result(path.display().to_string(), WriteMode::InPlace))
}

/// Set or clear the optional reset argument of `hl.define_submap`.
///
/// An empty `reset` writes `hl.define_submap("name", function() …)`.
/// A non-empty reset writes `hl.define_submap("name", "reset", function() …)`.
pub fn edit_submap_reset(submap: &Submap, reset: &str) -> Result<WriteResult, WriteError> {
    let name = submap.name.trim();
    let reset = reset.trim();
    if name.is_empty() {
        return Err(WriteError::Invalid("submap name empty".into()));
    }
    if submap.source_file.is_empty() {
        return Err(WriteError::Invalid("submap has no source location".into()));
    }
    let path = Path::new(&submap.source_file);
    if !path.is_file() {
        return Err(WriteError::Missing(submap.source_file.clone()));
    }
    let source = std::fs::read_to_string(path)?;
    let Some((start, end)) = find_define_submap_span(&source, name) else {
        return Err(WriteError::Invalid(format!(
            "could not find hl.define_submap(\"{name}\")"
        )));
    };
    let header = rewrite_define_submap_header(&source[start..end], name, Some(reset))?;
    let mut updated = String::with_capacity(source.len() + header.len());
    updated.push_str(&source[..start]);
    updated.push_str(&header);
    updated.push_str(&source[end..]);
    write_config_atomic(path, &updated)?;
    Ok(ok_result(path.display().to_string(), WriteMode::InPlace))
}

fn rewrite_define_submap_header(
    block: &str,
    name: &str,
    reset: Option<&str>,
) -> Result<String, WriteError> {
    let Some(fn_rel) = block.find("function") else {
        return Err(WriteError::Invalid(
            "malformed define_submap: missing function".into(),
        ));
    };
    let reset = match reset {
        Some(value) => value.to_string(),
        None => current_reset_from_header(&block[..fn_rel]),
    };
    let mut header = format!("hl.define_submap({}", lua_string_literal(name));
    if !reset.is_empty() {
        header.push_str(", ");
        header.push_str(&lua_string_literal(&reset));
    }
    header.push_str(", ");
    header.push_str(&block[fn_rel..]);
    Ok(header)
}

fn current_reset_from_header(header: &str) -> String {
    // hl.define_submap("name", "reset", function
    let Some(after_name) = header.find(',') else {
        return String::new();
    };
    let rest = header[after_name + 1..].trim();
    if rest.starts_with("function") {
        return String::new();
    }
    first_lua_string(rest).unwrap_or_default()
}

fn first_lua_string(raw: &str) -> Option<String> {
    let raw = raw.trim();
    let quote = raw.chars().next()?;
    if quote != '"' && quote != '\'' {
        return None;
    }
    let mut out = String::new();
    let mut chars = raw[quote.len_utf8()..].chars();
    while let Some(ch) = chars.next() {
        if ch == '\\' {
            if let Some(next) = chars.next() {
                out.push(next);
            }
            continue;
        }
        if ch == quote {
            return Some(out);
        }
        out.push(ch);
    }
    None
}

fn rewrite_submap_dispatcher_calls(source: &str, old: &str, new: &str) -> String {
    let replacements = [
        (
            format!("hl.dsp.submap({})", lua_string_literal(old)),
            format!("hl.dsp.submap({})", lua_string_literal(new)),
        ),
        (
            format!("hl.dsp.submap('{}')", old.replace('\'', "\\'")),
            format!("hl.dsp.submap('{}')", new.replace('\'', "\\'")),
        ),
    ];
    let mut out = source.to_string();
    for (from, to) in replacements {
        out = out.replace(&from, &to);
    }
    out
}

/// Insert `bind_line` inside a managed `hl.define_submap("name", function() … end)`.
pub(crate) fn insert_bind_into_managed_submap(
    source: &str,
    submap: &str,
    bind_line: &str,
) -> Result<String, WriteError> {
    let source = ensure_managed_section(source, MANAGED_SUBMAPS_BEGIN, MANAGED_SUBMAPS_END);
    if let Some((start, end)) = find_define_submap_span(&source, submap) {
        // Insert before the final `end)` of the block.
        let body = &source[start..end];
        let Some(rel) = body.rfind("end)") else {
            return Err(WriteError::Invalid(format!(
                "malformed define_submap for '{submap}'"
            )));
        };
        let insert_at = start + rel;
        let mut out = String::with_capacity(source.len() + bind_line.len() + 4);
        out.push_str(&source[..insert_at]);
        out.push_str("  ");
        out.push_str(bind_line);
        out.push('\n');
        out.push_str(&source[insert_at..]);
        return Ok(out);
    }
    // Create a new submap block with this bind inside.
    let block = format!(
        "hl.define_submap({}, function()\n  {}\nend)",
        lua_string_literal(submap),
        bind_line
    );
    insert_into_managed_section(&source, MANAGED_SUBMAPS_BEGIN, MANAGED_SUBMAPS_END, &block)
}

/// Find span of `hl.define_submap("name", … end)` including the closing `end)`.
fn find_define_submap_span(source: &str, name: &str) -> Option<(usize, usize)> {
    let patterns = [
        format!("hl.define_submap(\"{}\"", name.replace('"', "\\\"")),
        format!("hl.define_submap('{}'", name.replace('\'', "\\'")),
    ];
    let mut start = None;
    for pat in &patterns {
        if let Some(i) = source.find(pat) {
            start = Some(i);
            break;
        }
    }
    let start = start?;
    // Balance from first `function` after start to matching end)
    let after = &source[start..];
    let fn_rel = after.find("function")?;
    let mut depth = 0i32;
    let bytes = after.as_bytes();
    let mut i = fn_rel;
    while i < after.len() {
        // crude scan for "function" / "end"
        if after[i..].starts_with("function")
            && (i + 8 == after.len()
                || !after.as_bytes()[i + 8].is_ascii_alphanumeric()
                    && after.as_bytes()[i + 8] != b'_')
        {
            depth += 1;
            i += 8;
            continue;
        }
        if after[i..].starts_with("end")
            && (i + 3 == after.len()
                || !after.as_bytes()[i + 3].is_ascii_alphanumeric()
                    && after.as_bytes()[i + 3] != b'_')
        {
            depth -= 1;
            if depth == 0 {
                // include optional `)` after end
                let mut end = start + i + 3;
                while end < source.len() && source.as_bytes()[end].is_ascii_whitespace() {
                    end += 1;
                }
                if end < source.len() && source.as_bytes()[end] == b')' {
                    end += 1;
                }
                let _ = bytes;
                return Some((start, end));
            }
            i += 3;
            continue;
        }
        i += 1;
    }
    None
}
