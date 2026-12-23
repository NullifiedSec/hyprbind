# Hyprbind

A native QML / Qt 6 configuration studio for [Hyprland](https://hypr.land/) — built to make editing keybinds, rules, monitors, appearance, and the rest of your Hyprland setup easier without giving up control of the underlying configuration.

> **Early development:** Hyprbind is usable, but it is still evolving. Keep your configuration under version control or maintain your own backups when testing development builds.

## What is Hyprbind?

Hyprland configuration is powerful, but a sufficiently large setup eventually becomes a collection of binds, rules, variables, monitor declarations, animations, and supporting tools spread across configuration files.

Hyprbind puts a graphical workspace in front of that configuration while keeping the config itself as the source of truth. It reads classic `hyprland.conf` files directly and executes Lua configs through a stubbed Hyprland API, exposes supported settings through a QML interface backed by CXX-Qt, and writes managed changes back with automatic backups.

It is not intended to replace Hyprland's configuration language. The goal is to make the parts you change often easier to inspect and edit while leaving the underlying configuration accessible.

## Features

### Hyprland configuration

- Keybinds and submaps
- Window, workspace, and layer rules
- Variables and environment configuration
- Startup entries
- Monitors and input devices
- Look & Feel settings
- Animations and Bezier curves
- Gestures
- Configuration health checks and logs
- JSON import/export
- Classic `hyprland.conf` and Lua `hyprland.lua` configs, including `source =` / `require()` includes
- Rotating backups before managed writes, including sourced modules

### Experimental tools

Hyprbind also contains integrations that go beyond Hyprland itself. They currently live behind **Developer mode** and should be treated as experimental:

- Waybar layout and styling
- Wallpaper management with `awww`
- Starship prompt configuration
- VIA / Vial keyboard configuration over USB
- Audio controls
- Screenshare helpers

Developer mode can be enabled from the **Health** page. The experimental companion studios remain available through the GTK compatibility UI (`hyprbinds --gtk`) while those surfaces finish migrating.

## Architecture

- **QML / Qt Quick** is the primary desktop UI (`qml/`).
- **CXX-Qt 0.10.0** bridges QML to the existing Rust backend (`src/qml_*.rs`).
- **Rust** owns config discovery, Lua collection, validation, backups, writers, and import/export.
- **GTK4** remains a legacy/developer fallback via `--gtk`.

Hyprbinds auto-detects the entry file: `--config <path>` and `HYPRBINDS_CONFIG` win first, then `~/.config/hypr/hyprland.lua` if it exists, otherwise `~/.config/hypr/hyprland.conf`. Path extension selects the parser (`.conf` vs `.lua`). Classic configs honor `source =` includes (`~`, relative paths, and simple filename globs). Lua configs still collect `require()`d modules. Included files are edited in place, backed up, and restored together with the entry file.

## Building from source

Hyprbind is currently built and tested as a source project rather than distributed as a stable packaged release.

See [`DEPENDENCIES.md`](DEPENDENCIES.md) for the full dependency notes. On Arch-based systems, the development dependencies can be installed with:

```bash
sudo pacman -S rust gtk4 qt6-base qt6-declarative qt6-tools cmake ninja pkgconf base-devel lua
```

Then build Hyprbind:

```bash
git clone https://github.com/NullifiedSec/hyprbind.git
cd hyprbind
cargo build --release
```

Run it with:

```bash
cargo run --release
```

or run the built binary directly:

```bash
./target/release/hyprbinds
```

A desktop entry is included:

```bash
cp packaging/dev.hyprbinds.Hyprbinds.desktop ~/.local/share/applications/
```

## CLI

Hyprbind exposes a command-line interface for launching either UI, diagnostics, and configuration transfer.

| Flag | Description |
| --- | --- |
| *(none)* / `--qml` | Launch the QML application |
| `--gtk` | Launch the legacy GTK compatibility UI |
| `--config <path>` | Use this Hyprland entry file (`.lua` or `.conf`) |
| `--health` | Print session and config diagnostics |
| `--sysinfo` | Print a hardware/software information dump |
| `--dump` / `--json` | Summarize the loaded Hyprland configuration |
| `--export <path>` | Export configuration data as JSON |
| `--import <path>` | Restore configuration data from an export |
| `-h` / `--help` | Show CLI help |
| `-V` / `--version` | Print the crate version |

`HYPRBINDS_CONFIG` selects the entry file when `--config` is omitted.

## Safety and backups

Configuration editors should not turn one bad click into a ruined desktop session. Hyprbind performs managed writes with rotating backups, but development software can still contain bugs.

Each modified config file is snapshotted before write:

- sidecar: `<file>.hyprbinds.bak`
- history: `~/.config/hyprbinds/backups/<file>.<timestamp>.lua` or `.conf` (keeps 12)

**Restore** (top bar or Ctrl+P → “Restore last good config”) copies the newest snapshot back for the entry file and every related `require()` module or `source =` include that has a backup.

For important setups, keep your Hyprland configuration in Git or another independent backup system as well.

## Screenshots

Screenshots are coming as the public-facing UI settles down.

## Contributing

Issues, bug reports, testing, patches, and focused improvements are welcome.

Before making a substantial change, please open an issue or discussion first so work does not accidentally head in incompatible directions. Experimental integrations in particular may change significantly while their interfaces settle.

## Project status

Hyprbind is under active development. Interfaces, supported configuration options, and experimental integrations may change between revisions. There is not yet a stable release compatibility guarantee.

## License

Hyprbind is **source-available**, not MIT-licensed and not conventional open-source software under an OSI-approved license.

The [Hyprbind Source License](LICENSE) permits use, inspection, modification, contribution, and redistribution subject to its terms, including preservation of attribution and restrictions on rebranding the project as independently originated software.

Read [`LICENSE`](LICENSE) before redistributing Hyprbind or a modified version.
