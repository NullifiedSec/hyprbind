//! Convert classic Hyprland dispatchers to the Lua `hl.dsp.*` action strings
//! used by the rest of Hyprbind, and back again when writing `.conf` files.

use crate::keys::lua_string_literal;

/// Map a classic `DISPATCHER, PARAMS` pair onto an `hl.dsp.*` action.
pub fn classic_to_lua(dispatcher: &str, params: &str) -> String {
    let dispatcher = dispatcher.trim();
    let params = params.trim();
    match dispatcher {
        "exec" => format!("hl.dsp.exec_cmd({})", lua_string_literal(params)),
        "execr" => format!("hl.dsp.exec_raw({})", lua_string_literal(params)),
        "killactive" | "closewindow" => window_call("close", params),
        "killwindow" | "forcekillactive" => window_call("kill", params),
        "togglefloating" => action_window("hl.dsp.window.float", "toggle", params),
        "setfloating" => action_window("hl.dsp.window.float", "enable", params),
        "settiled" => action_window("hl.dsp.window.float", "disable", params),
        "fullscreen" => fullscreen(params),
        "fakefullscreen" => table_call("hl.dsp.window.fullscreen", &[("mode", "1")]),
        "pseudo" => action_window("hl.dsp.window.pseudo", "toggle", params),
        "pin" => action_window("hl.dsp.window.pin", "toggle", params),
        "movefocus" => table_call("hl.dsp.focus", &[("direction", params)]),
        "workspace" => workspace_focus(params),
        "focusmonitor" => table_call("hl.dsp.focus", &[("monitor", params)]),
        "focuswindow" => table_call("hl.dsp.focus", &[("window", params)]),
        "focuscurrentorlast" | "focuslast" => table_call("hl.dsp.focus", &[("last", "true")]),
        "movewindow" => move_window(params),
        "movetoworkspace" => move_to_workspace(params, true),
        "movetoworkspacesilent" => move_to_workspace(params, false),
        "movewindowpixel" => format!("hl.dsp.window.move({})", lua_string_literal(params)),
        "swapwindow" => table_call("hl.dsp.window.swap", &[("direction", params)]),
        "centerwindow" => window_call("center", params),
        "cyclenext" => cycle(params, true),
        "cycleprev" => cycle(params, false),
        "resizeactive" => resize_amount(params),
        "resizewindow" => "hl.dsp.window.resize()".into(),
        "tagwindow" => table_call("hl.dsp.window.tag", &[("tag", params)]),
        "togglespecialworkspace" | "toggle_special" => {
            format!(
                "hl.dsp.workspace.toggle_special({})",
                lua_string_literal(if params.is_empty() { "special" } else { params })
            )
        }
        "renameworkspace" => rename_workspace(params),
        "moveworkspacetomonitor" => move_workspace_to_monitor(params),
        "togglegroup" => window_path("hl.dsp.group.toggle", params),
        "changegroupactive" | "changegroupactivef" => {
            if params == "b" || params == "prev" {
                window_path("hl.dsp.group.prev", "")
            } else {
                window_path("hl.dsp.group.next", params)
            }
        }
        "lockgroups" => action_window("hl.dsp.group.lock", params_or(params, "toggle"), ""),
        "movecursor" => move_cursor(params),
        "movecursortocorner" => table_call("hl.dsp.cursor.move_to_corner", &[("corner", params)]),
        "exit" => "hl.dsp.exit()".into(),
        "submap" => format!("hl.dsp.submap({})", lua_string_literal(params)),
        "layoutmsg" => format!("hl.dsp.layout({})", lua_string_literal(params)),
        "dpms" => {
            if params.is_empty() {
                "hl.dsp.dpms()".into()
            } else {
                table_call("hl.dsp.dpms", &[("action", params)])
            }
        }
        "pass" => table_call("hl.dsp.pass", &[("window", params)]),
        "global" => format!("hl.dsp.global({})", lua_string_literal(params)),
        "sendshortcut" => send_shortcut(params),
        "forceidle" => format!("hl.dsp.force_idle({})", numeric_or_quoted(params)),
        "event" => format!("hl.dsp.event({})", lua_string_literal(params)),
        "noop" | "no_op" => "hl.dsp.no_op()".into(),
        other => {
            if params.is_empty() {
                other.to_string()
            } else {
                format!("{other}, {params}")
            }
        }
    }
}

/// Map an `hl.dsp.*` action (or a leftover classic string) back to dispatcher + params.
pub fn lua_to_classic(action: &str) -> (String, String) {
    let action = action.trim();
    if !action.starts_with("hl.dsp.") {
        if let Some((disp, params)) = action.split_once(',') {
            return (disp.trim().to_string(), params.trim().to_string());
        }
        return (action.to_string(), String::new());
    }

    let open = action.find('(').unwrap_or(action.len());
    let path = &action[..open];
    let inside = action
        .get(open + 1..)
        .and_then(|s| s.strip_suffix(')'))
        .unwrap_or("")
        .trim();

    match path {
        "hl.dsp.exec_cmd" => ("exec".into(), first_string(inside)),
        "hl.dsp.exec_raw" => ("execr".into(), first_string(inside)),
        "hl.dsp.window.close" => ("killactive".into(), window_param(inside)),
        "hl.dsp.window.kill" => ("killwindow".into(), window_param(inside)),
        "hl.dsp.window.float" => float_classic(inside),
        "hl.dsp.window.fullscreen" => (
            "fullscreen".into(),
            field(inside, "mode").unwrap_or_default(),
        ),
        "hl.dsp.window.pseudo" => ("pseudo".into(), String::new()),
        "hl.dsp.window.pin" => ("pin".into(), String::new()),
        "hl.dsp.focus" => focus_classic(inside),
        "hl.dsp.window.move" => move_classic(inside),
        "hl.dsp.window.swap" => (
            "swapwindow".into(),
            field(inside, "direction").unwrap_or_default(),
        ),
        "hl.dsp.window.center" => ("centerwindow".into(), window_param(inside)),
        "hl.dsp.window.cycle_next" => cycle_classic(inside),
        "hl.dsp.window.resize" => resize_classic(inside),
        "hl.dsp.window.drag" => ("movewindow".into(), String::new()),
        "hl.dsp.window.tag" => ("tagwindow".into(), field(inside, "tag").unwrap_or_default()),
        "hl.dsp.workspace.toggle_special" => {
            ("togglespecialworkspace".into(), first_string(inside))
        }
        "hl.dsp.workspace.rename" => (
            "renameworkspace".into(),
            join_params(&[
                field(inside, "workspace").unwrap_or_default(),
                field(inside, "name").unwrap_or_default(),
            ]),
        ),
        "hl.dsp.workspace.move" => (
            "moveworkspacetomonitor".into(),
            join_params(&[
                field(inside, "workspace").unwrap_or_default(),
                field(inside, "monitor").unwrap_or_default(),
            ]),
        ),
        "hl.dsp.group.toggle" => ("togglegroup".into(), window_param(inside)),
        "hl.dsp.group.next" => ("changegroupactive".into(), "f".into()),
        "hl.dsp.group.prev" => ("changegroupactive".into(), "b".into()),
        "hl.dsp.group.lock" => (
            "lockgroups".into(),
            field(inside, "action").unwrap_or_else(|| "toggle".into()),
        ),
        "hl.dsp.cursor.move" => (
            "movecursor".into(),
            join_params(&[
                field(inside, "x").unwrap_or_default(),
                field(inside, "y").unwrap_or_default(),
            ]),
        ),
        "hl.dsp.cursor.move_to_corner" => (
            "movecursortocorner".into(),
            field(inside, "corner").unwrap_or_default(),
        ),
        "hl.dsp.exit" => ("exit".into(), String::new()),
        "hl.dsp.submap" => ("submap".into(), first_string(inside)),
        "hl.dsp.layout" => ("layoutmsg".into(), first_string(inside)),
        "hl.dsp.dpms" => ("dpms".into(), field(inside, "action").unwrap_or_default()),
        "hl.dsp.pass" => ("pass".into(), field(inside, "window").unwrap_or_default()),
        "hl.dsp.global" => ("global".into(), first_string(inside)),
        "hl.dsp.send_shortcut" => (
            "sendshortcut".into(),
            join_params(&[
                field(inside, "mods").unwrap_or_default(),
                field(inside, "key").unwrap_or_default(),
                field(inside, "window").unwrap_or_default(),
            ]),
        ),
        "hl.dsp.force_idle" => ("forceidle".into(), first_string(inside)),
        "hl.dsp.event" => ("event".into(), first_string(inside)),
        "hl.dsp.no_op" => ("noop".into(), String::new()),
        other => (
            other.trim_start_matches("hl.dsp.").to_string(),
            inside.to_string(),
        ),
    }
}

fn window_call(kind: &str, params: &str) -> String {
    if params.is_empty() {
        format!("hl.dsp.window.{kind}()")
    } else {
        format!(
            "hl.dsp.window.{kind}({{ window = {} }})",
            lua_string_literal(params)
        )
    }
}

fn window_path(path: &str, params: &str) -> String {
    if params.is_empty() {
        format!("{path}()")
    } else {
        format!("{path}({{ window = {} }})", lua_string_literal(params))
    }
}

fn action_window(path: &str, action: &str, params: &str) -> String {
    if params.is_empty() {
        format!("{path}({{ action = {} }})", lua_string_literal(action))
    } else {
        format!(
            "{path}({{ action = {}, window = {} }})",
            lua_string_literal(action),
            lua_string_literal(params)
        )
    }
}

fn table_call(path: &str, fields: &[(&str, &str)]) -> String {
    let parts: Vec<String> = fields
        .iter()
        .filter(|(_, v)| !v.is_empty())
        .map(|(k, v)| format!("{k} = {}", lua_value(v)))
        .collect();
    if parts.is_empty() {
        format!("{path}()")
    } else {
        format!("{path}({{ {} }})", parts.join(", "))
    }
}

fn lua_value(v: &str) -> String {
    if v == "true" || v == "false" || v.parse::<f64>().is_ok() {
        v.to_string()
    } else {
        lua_string_literal(v)
    }
}

fn numeric_or_quoted(v: &str) -> String {
    if v.parse::<f64>().is_ok() {
        v.to_string()
    } else {
        lua_string_literal(v)
    }
}

fn fullscreen(params: &str) -> String {
    if params.is_empty() {
        "hl.dsp.window.fullscreen()".into()
    } else {
        table_call("hl.dsp.window.fullscreen", &[("mode", params)])
    }
}

fn workspace_focus(params: &str) -> String {
    table_call("hl.dsp.focus", &[("workspace", params)])
}

fn move_window(params: &str) -> String {
    if params.is_empty() {
        "hl.dsp.window.drag()".into()
    } else {
        table_call("hl.dsp.window.move", &[("direction", params)])
    }
}

fn move_to_workspace(params: &str, follow: bool) -> String {
    let follow_s = if follow { "true" } else { "false" };
    format!(
        "hl.dsp.window.move({{ workspace = {}, follow = {follow_s} }})",
        lua_value(params)
    )
}

fn cycle(params: &str, next: bool) -> String {
    let mut fields = vec![("next", if next { "true" } else { "false" })];
    if params.contains("t") {
        fields.push(("tiled", "true"));
    }
    if params.contains("f") {
        fields.push(("floating", "true"));
    }
    table_call("hl.dsp.window.cycle_next", &fields)
}

fn resize_amount(params: &str) -> String {
    let mut parts = params.split_whitespace();
    let x = parts.next().unwrap_or("0");
    let y = parts.next().unwrap_or("0");
    format!("hl.dsp.window.resize({{ x = {x}, y = {y}, relative = true }})")
}

fn rename_workspace(params: &str) -> String {
    let mut parts = params.splitn(2, char::is_whitespace);
    let ws = parts.next().unwrap_or("");
    let name = parts.next().unwrap_or("").trim();
    table_call(
        "hl.dsp.workspace.rename",
        &[("workspace", ws), ("name", name)],
    )
}

fn move_workspace_to_monitor(params: &str) -> String {
    let mut parts = params.split_whitespace();
    let ws = parts.next().unwrap_or("");
    let mon = parts.next().unwrap_or("");
    table_call(
        "hl.dsp.workspace.move",
        &[("workspace", ws), ("monitor", mon)],
    )
}

fn move_cursor(params: &str) -> String {
    let mut parts = params.split_whitespace();
    let x = parts.next().unwrap_or("0");
    let y = parts.next().unwrap_or("0");
    format!("hl.dsp.cursor.move({{ x = {x}, y = {y} }})")
}

fn send_shortcut(params: &str) -> String {
    let mut parts = params.splitn(3, ',').map(str::trim);
    let mods = parts.next().unwrap_or("");
    let key = parts.next().unwrap_or("");
    let window = parts.next().unwrap_or("");
    table_call(
        "hl.dsp.send_shortcut",
        &[("mods", mods), ("key", key), ("window", window)],
    )
}

fn params_or<'a>(params: &'a str, fallback: &'a str) -> &'a str {
    if params.is_empty() { fallback } else { params }
}

fn first_string(inside: &str) -> String {
    let inside = inside.trim();
    if inside.is_empty() {
        return String::new();
    }
    if let Some(s) = unquote(inside) {
        return s;
    }
    if inside.starts_with('{') {
        return field(inside, "cmd")
            .or_else(|| field(inside, "name"))
            .unwrap_or_else(|| inside.to_string());
    }
    inside.trim_matches('"').to_string()
}

fn unquote(s: &str) -> Option<String> {
    let s = s.trim();
    if (s.starts_with('"') && s.ends_with('"') && s.len() >= 2)
        || (s.starts_with('\'') && s.ends_with('\'') && s.len() >= 2)
    {
        let inner = &s[1..s.len() - 1];
        Some(inner.replace("\\\"", "\"").replace("\\\\", "\\"))
    } else {
        None
    }
}

fn field(inside: &str, key: &str) -> Option<String> {
    let inside = inside.trim().trim_start_matches('{').trim_end_matches('}');
    for part in split_fields(inside) {
        let Some((k, v)) = part.split_once('=') else {
            continue;
        };
        if k.trim() == key {
            let v = v.trim();
            return Some(unquote(v).unwrap_or_else(|| v.to_string()));
        }
    }
    None
}

fn split_fields(inside: &str) -> Vec<String> {
    let mut out = Vec::new();
    let mut cur = String::new();
    let mut quote = None;
    for ch in inside.chars() {
        if let Some(q) = quote {
            cur.push(ch);
            if ch == q {
                quote = None;
            }
            continue;
        }
        match ch {
            '"' | '\'' => {
                quote = Some(ch);
                cur.push(ch);
            }
            ',' => {
                if !cur.trim().is_empty() {
                    out.push(cur.trim().to_string());
                }
                cur.clear();
            }
            _ => cur.push(ch),
        }
    }
    if !cur.trim().is_empty() {
        out.push(cur.trim().to_string());
    }
    out
}

fn window_param(inside: &str) -> String {
    field(inside, "window").unwrap_or_default()
}

fn float_classic(inside: &str) -> (String, String) {
    match field(inside, "action").as_deref() {
        Some("enable") => ("setfloating".into(), window_param(inside)),
        Some("disable") => ("settiled".into(), window_param(inside)),
        _ => ("togglefloating".into(), window_param(inside)),
    }
}

fn focus_classic(inside: &str) -> (String, String) {
    if let Some(dir) = field(inside, "direction") {
        return ("movefocus".into(), dir);
    }
    if let Some(ws) = field(inside, "workspace") {
        return ("workspace".into(), ws);
    }
    if let Some(mon) = field(inside, "monitor") {
        return ("focusmonitor".into(), mon);
    }
    if let Some(win) = field(inside, "window") {
        return ("focuswindow".into(), win);
    }
    if field(inside, "last").as_deref() == Some("true") {
        return ("focuslast".into(), String::new());
    }
    ("movefocus".into(), String::new())
}

fn move_classic(inside: &str) -> (String, String) {
    if let Some(ws) = field(inside, "workspace") {
        let follow = field(inside, "follow").unwrap_or_else(|| "true".into());
        if follow == "false" {
            return ("movetoworkspacesilent".into(), ws);
        }
        return ("movetoworkspace".into(), ws);
    }
    if let Some(dir) = field(inside, "direction") {
        return ("movewindow".into(), dir);
    }
    if let Some(mon) = field(inside, "monitor") {
        return ("movewindow".into(), mon);
    }
    ("movewindow".into(), first_string(inside))
}

fn cycle_classic(inside: &str) -> (String, String) {
    let next = field(inside, "next").unwrap_or_else(|| "true".into());
    if next == "false" {
        ("cycleprev".into(), String::new())
    } else {
        ("cyclenext".into(), String::new())
    }
}

fn resize_classic(inside: &str) -> (String, String) {
    let x = field(inside, "x");
    let y = field(inside, "y");
    match (x, y) {
        (Some(x), Some(y)) => ("resizeactive".into(), format!("{x} {y}")),
        _ => ("resizewindow".into(), String::new()),
    }
}

fn join_params(parts: &[String]) -> String {
    parts
        .iter()
        .map(|s| s.trim())
        .filter(|s| !s.is_empty())
        .collect::<Vec<_>>()
        .join(" ")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn maps_common_dispatchers() {
        assert_eq!(
            classic_to_lua("exec", "kitty"),
            "hl.dsp.exec_cmd(\"kitty\")"
        );
        assert_eq!(classic_to_lua("killactive", ""), "hl.dsp.window.close()");
        assert_eq!(
            classic_to_lua("movefocus", "l"),
            "hl.dsp.focus({ direction = \"l\" })"
        );
        let (disp, params) = lua_to_classic("hl.dsp.exec_cmd(\"kitty\")");
        assert_eq!(disp, "exec");
        assert_eq!(params, "kitty");
        let (disp, params) = lua_to_classic("hl.dsp.window.close()");
        assert_eq!(disp, "killactive");
        assert!(params.is_empty());
    }
}
