# hyprbinds source tree

QML / CXX-Qt Hyprland configuration studio. Binary entry: [`main.rs`](main.rs).

This file documents every module under `src/`. Keep it updated when modules
are added, removed, or reorganised.

## Architecture

- QML (`../qml/`) is the primary UI.
- CXX-Qt 0.10.0 bridges in `qml_*.rs` expose Rust state and mutations to QML.
- GTK4 modules (`ui.rs`, `*_ui.rs`) remain the `--gtk` compatibility path.
- `config.rs` resolves the entry file (`--config`, `HYPRBINDS_CONFIG`, then
  `hyprland.lua` if present, otherwise `hyprland.conf`) and dispatches to the
  Lua collector or the classic [`conf/`](conf/) parser.
- `conf/` parses classic `hyprland.conf` syntax, follows `source =` includes,
  and writes in-place `.conf` edits.
- `backup.rs` snapshots and restores the entry file plus `require()`d modules
  or `source =` includes.

## Conventions

- A plain `xxx.rs` module holds **logic** (parsers, models, IO).
- An `xxx_ui.rs` (or `ui.rs` inside a package) holds **GTK4 widgets**.
- A `qml_*_bridge.rs` module holds the **QML / CXX-Qt** surface for that page.
- Experimental companions live under [`experimental/`](experimental/) and are
  gated behind Developer mode in the sidebar.

## Top-level modules

| Module | Purpose |
|---|---|
| `main.rs` | CLI entry: `--help`, `--version`, `--config`, `--health`, `--sysinfo`, `--dump`, `--export`, `--import`, `--gtk`, then launches the QML app. |
| `cli.rs` | Argument parsing and help/version text. |
| `config.rs` | Resolves the config path and loads `BindCollection` from Lua or classic `.conf`. |
| `conf/` | Classic `hyprland.conf` parser, `source =` resolution, and in-place writer. |
| `bind.rs` | Bind / env / variable / startup / submap data types. |
| `clients.rs` | `hyprctl clients` parsing. |
| `conflicts.rs` | Overlapping keybind detection. |
| `keys.rs` | Keycode → human label tables. |
| `spec.rs` | Spec items for settings fields. |
| `variables.rs` | `{{var}}` template parsing. |
| `window_rules.rs` | Window rule types. |
| `backup.rs` | Snapshot rotation and multi-file restore. |
| `writer/` | Disk writes for Lua managed sections, dispatching `.conf` paths to `conf/`. |
| `bundle.rs` / `bundle_ui.rs` | JSON import/export. |
| `dialog.rs` | Reusable GTK dialogs. |
| `debounce.rs` | Edit coalescing. |
| `palette.rs` | Command palette. |
| `ui_prefs.rs` | Dark mode + developer mode prefs. |
| `settings_config.rs` | Hyprland settings helpers. |
| `nav.rs` | Sidebar taxonomy (core + Experimental). |
| `sysinfo.rs` | `--sysinfo` dump. |
| `health.rs` / `health_ui.rs` | Diagnostics + Developer mode toggle. |
| `lua/collect_binds.lua` | Lua helper that executes the user config against a stubbed `hl` API. |

## QML bridges

| Module | Purpose |
|---|---|
| `qml_bridge.rs` | App shell, restore, Look & Feel, env, variables, import/export. |
| `qml_catalog_bridge.rs` | Rules, monitors, devices, animations, curves, gestures, raw config. |
| `qml_health_bridge.rs` | Health snapshot and system info. |
| `qml_logs_bridge.rs` | Logs viewer. |
| `qml_startup_bridge.rs` | Startup entries. |
| `qml_submaps_bridge.rs` | Submaps. |
| `qml_window_bridge.rs` | Window maximize helper. |

## Hyprland GTK UI (`--gtk`)

| Module | Purpose |
|---|---|
| `ui.rs` | Main window, hubs, routing (large; split deferred). |
| `overview_ui.rs` | Overview + global animation speed. |
| `dispatchers.rs` / `dispatcher_ui.rs` | Dispatcher catalog + widgets. |
| `env.rs` / `env_ui.rs` | Env + submaps. |
| `lookfeel_ui.rs` | Look & Feel. |
| `curve_editor.rs` | Bézier / spring editor. |
| `logs.rs` / `logs_ui.rs` | journalctl viewer. |
| `startup.rs` / `startup_ui.rs` | Autostart entries. |
| `extra_ui.rs` | Rules + settings notebooks (large; split deferred). |

## Experimental (`src/experimental/`)

Gated by Health → **Developer mode**. Currently launched from the GTK compatibility UI.

| Package | Purpose |
|---|---|
| `experimental/waybar/` | Waybar layout / style studio |
| `experimental/wallpaper/` | `awww` wallpaper |
| `experimental/starship/` | Starship prompt |
| `experimental/via/` | VIA / Vial USB keymap |
| `experimental/audio/` | Volume / sinks |
| `experimental/screenshare/` | Portal / PipeWire helpers |

## Split history

- `writer.rs` → `src/writer/`
- Companion studios → `src/experimental/{waybar,via,wallpaper,starship,audio,screenshare}/`
- Primary UI → QML + CXX-Qt, with GTK retained as `--gtk`

**Deferred:** splitting `ui.rs` / `extra_ui.rs` into `src/ui/`.
