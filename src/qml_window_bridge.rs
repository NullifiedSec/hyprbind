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
        type WindowControlBridge = super::WindowControlBridgeRust;

        #[qinvokable]
        #[rust_name = "toggle_maximize"]
        fn toggleMaximize(self: &WindowControlBridge) -> QString;

        #[qinvokable]
        #[rust_name = "chrome_state"]
        fn chromeState(self: &WindowControlBridge) -> QString;
    }
}

#[derive(Default)]
pub struct WindowControlBridgeRust;

impl qobject::WindowControlBridge {
    fn toggle_maximize(&self) -> QString {
        const EXPR: &str =
            "hl.dispatch(hl.dsp.window.fullscreen({ mode = \"maximized\", action = \"toggle\" }))";

        let output = match std::process::Command::new("hyprctl")
            .args(["eval", EXPR])
            .output()
        {
            Ok(output) => output,
            Err(error) => return response(false, error.to_string()),
        };

        let stdout = String::from_utf8_lossy(&output.stdout).trim().to_string();
        let stderr = String::from_utf8_lossy(&output.stderr).trim().to_string();
        let combined = format!("{stdout}\n{stderr}").to_ascii_lowercase();
        if output.status.success() && !combined.contains("error") && !combined.contains("failed") {
            response(
                true,
                if stdout.is_empty() {
                    "ok".into()
                } else {
                    stdout
                },
            )
        } else {
            response(
                false,
                if !stderr.is_empty() {
                    stderr
                } else if !stdout.is_empty() {
                    stdout
                } else {
                    "Hyprland maximize request failed".into()
                },
            )
        }
    }

    fn chrome_state(&self) -> QString {
        let output = match std::process::Command::new("hyprctl")
            .args(["clients", "-j"])
            .output()
        {
            Ok(output) if output.status.success() => output,
            _ => {
                return QString::from(
                    json!({
                        "ok": false,
                        "floating": true,
                        "tiled": false,
                        "maximized": false
                    })
                    .to_string(),
                );
            }
        };

        let parsed: serde_json::Value = match serde_json::from_slice(&output.stdout) {
            Ok(value) => value,
            Err(_) => {
                return QString::from(
                    json!({
                        "ok": false,
                        "floating": true,
                        "tiled": false,
                        "maximized": false
                    })
                    .to_string(),
                );
            }
        };

        let clients = parsed.as_array().cloned().unwrap_or_default();
        let client = clients.iter().find(|entry| {
            entry
                .get("title")
                .and_then(|value| value.as_str())
                .is_some_and(|title| title.eq_ignore_ascii_case("Hyprbind"))
                || entry
                    .get("class")
                    .and_then(|value| value.as_str())
                    .is_some_and(|class| class.to_ascii_lowercase().contains("hyprbind"))
        });

        let Some(client) = client else {
            return QString::from(
                json!({
                    "ok": false,
                    "floating": true,
                    "tiled": false,
                    "maximized": false
                })
                .to_string(),
            );
        };

        let floating = client
            .get("floating")
            .and_then(|value| value.as_bool())
            .unwrap_or(true);
        let fullscreen = client
            .get("fullscreen")
            .and_then(|value| value.as_i64())
            .unwrap_or(0);
        QString::from(
            json!({
                "ok": true,
                "floating": floating && fullscreen == 0,
                "tiled": !floating || fullscreen > 0,
                "maximized": fullscreen > 0
            })
            .to_string(),
        )
    }
}

fn response(ok: bool, message: String) -> QString {
    QString::from(json!({ "ok": ok, "message": message }).to_string())
}
