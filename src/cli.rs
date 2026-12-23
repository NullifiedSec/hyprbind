//! Command-line parsing for hyprbinds.

use std::path::PathBuf;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Command {
    Help,
    Version,
    Health,
    Sysinfo,
    Dump,
    Export(String),
    Import(String),
    Gtk,
    Qml,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Cli {
    pub command: Command,
    pub config: Option<PathBuf>,
}

pub fn parse(args: &[String]) -> Result<Cli, String> {
    let mut config = None;
    let mut command = None;
    let mut i = 0;
    while i < args.len() {
        let arg = args[i].as_str();
        match arg {
            "--help" | "-h" => {
                command = Some(Command::Help);
            }
            "--version" | "-V" => {
                command = Some(Command::Version);
            }
            "--config" => {
                let Some(path) = args.get(i + 1) else {
                    return Err("usage: hyprbinds --config <path>".into());
                };
                if path.starts_with('-') {
                    return Err("usage: hyprbinds --config <path>".into());
                }
                config = Some(PathBuf::from(path));
                i += 1;
            }
            "--health" => command = Some(Command::Health),
            "--sysinfo" => command = Some(Command::Sysinfo),
            "--dump" | "--json" => command = Some(Command::Dump),
            "--export" => {
                let path = args
                    .get(i + 1)
                    .filter(|p| !p.starts_with('-'))
                    .cloned()
                    .unwrap_or_else(|| "hyprbinds-export.json".into());
                if args.get(i + 1).is_some_and(|p| !p.starts_with('-')) {
                    i += 1;
                }
                command = Some(Command::Export(path));
            }
            "--import" => {
                let Some(path) = args.get(i + 1) else {
                    return Err("usage: hyprbinds --import <path.json>".into());
                };
                command = Some(Command::Import(path.clone()));
                i += 1;
            }
            "--gtk" => command = Some(Command::Gtk),
            "--qml" => command = Some(Command::Qml),
            other if other.starts_with('-') => {
                return Err(format!("unknown flag: {other}\nTry `hyprbinds --help`."));
            }
            other => {
                return Err(format!(
                    "unexpected argument: {other}\nTry `hyprbinds --help`."
                ));
            }
        }
        i += 1;
    }

    Ok(Cli {
        command: command.unwrap_or(Command::Qml),
        config,
    })
}

pub fn help_text() -> String {
    format!(
        "\
hyprbinds {version} — Hyprland configuration studio

Usage:
  hyprbinds [options]
  hyprbinds --gtk
  hyprbinds --config <path>

Options:
  --config <path>     Hyprland entry file (.lua or .conf; overrides HYPRBINDS_CONFIG)
  --gtk               Launch the legacy GTK compatibility UI
  --qml               Launch the QML UI (default)
  --health            Print session and config diagnostics
  --sysinfo           Print a hardware/software information dump
  --dump, --json      Summarize the loaded Hyprland configuration
  --export [path]     Export configuration data as JSON
  --import <path>     Restore configuration data from an export
  -h, --help          Show this help
  -V, --version       Print the crate version

Environment:
  HYPRBINDS_CONFIG    Hyprland entry file when --config is omitted
",
        version = env!("CARGO_PKG_VERSION")
    )
}

pub fn version_text() -> String {
    format!("hyprbinds {}", env!("CARGO_PKG_VERSION"))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn args(list: &[&str]) -> Vec<String> {
        list.iter().map(|s| s.to_string()).collect()
    }

    #[test]
    fn parses_help_version_and_config() {
        let cli = parse(&args(&["--help"])).unwrap();
        assert_eq!(cli.command, Command::Help);

        let cli = parse(&args(&["-V"])).unwrap();
        assert_eq!(cli.command, Command::Version);

        let cli = parse(&args(&["--config", "/tmp/hyprland.lua", "--dump"])).unwrap();
        assert_eq!(cli.command, Command::Dump);
        assert_eq!(cli.config, Some(PathBuf::from("/tmp/hyprland.lua")));

        let cli = parse(&args(&["--gtk"])).unwrap();
        assert_eq!(cli.command, Command::Gtk);
    }

    #[test]
    fn config_requires_a_path() {
        let err = parse(&args(&["--config"])).unwrap_err();
        assert!(err.contains("--config"));
    }

    #[test]
    fn help_mentions_overrides() {
        let help = help_text();
        assert!(help.contains("--config"));
        assert!(help.contains("HYPRBINDS_CONFIG"));
        assert!(help.contains("--gtk"));
        assert!(help.contains("--version"));
        assert!(version_text().contains(env!("CARGO_PKG_VERSION")));
    }
}
