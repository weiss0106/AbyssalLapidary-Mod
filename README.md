# GemSorter

English | [简体中文](README.zh-CN.md)

An ore storage filter mod for *Abyssal Lapidary*, built on [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS) Lua.

Adds a "Filter" section next to "Sort Rules" in the storage auto-arrange settings. Ores that don't match are hidden.

| Filter | Options |
| --- | --- |
| Damage | 0% / ≤8% / 8%–30% / >30% |
| Category | 12 mineral categories, Other (unprocessed ore) |
| Color | In-game color names, Other (unprocessed ore) |
| Name | Minerals in the current room |
| Activation | 0% / 1%–99% / 100% / Other |

- Filters combine; they persist through auto-arrange and reset when you switch rooms
- `Ctrl+F` clears all filters, `Ctrl+F6` rebuilds the panel
- The in-game UI is in Chinese

## Install
- Installer: close the game and run the installer from Releases. It installs UE4SS too if it's missing.
- Manual: extract [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS/releases) (experimental) into `GCMC\Binaries\Win64\`, then copy the `GemSorter` folder into `Win64\ue4ss\Mods\`.

## Structure
| File | Purpose |
| --- | --- |
| `main.lua` | Entry point: panel wiring, hotkeys |
| `adapter_ue4ss.lua` | Adapter: all UE4SS calls |
| `controller.lua` | Reads attributes, applies filters |
| `filter_panel.lua` | Filter panel state |
| `gem_logic.lua` | Attribute reading and matching |
| `config.lua` | Configuration |

Only `main.lua` and `adapter_ue4ss.lua` depend on UE4SS.

## Tests and packaging
```
lua5.4 tests/test_gem_logic.lua
lua5.4 tests/test_filter_panel.lua
lua5.4 tests/test_controller.lua
installer/build.sh <payload-dir> <output-dir>   # needs makensis; payload layout is described in the script
```
