# GemFilter

English | [简体中文](README.zh-CN.md)

An ore storage filter mod for *Abyssal Lapidary*, built on [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS) Lua.

Adds a "Filter" window next to "Sort Rules" in the storage auto-arrange settings. Ores that don't match are hidden.

| Filter | Options |
| --- | --- |
| Damage | 0% / ≤8% / 8%–30% / >30% |
| Weight | ≤7g / 7–19g / 19–27g / 27–51g / >51g |
| Category | 12 mineral categories, Other (unprocessed ore); multi-select |
| Color | In-game color names, Other (unprocessed ore); multi-select |
| Name | Minerals in the current room; multi-select |
| Quality | 6 quality grades; multi-select |
| Activation | Yes / No |

- The funnel button opens the filter list; the button next to it clears all filters
- Multiple values in one filter match any of them; different filters combine; filters persist through auto-arrange and reset when you switch rooms
- For ores with several minerals, Category, Color and Name use the highest-quality identified mineral; if none is identified, the game's main mineral is used
- `Ctrl+F` clears all filters, `Ctrl+F6` rebuilds the panel
- The in-game UI is in Chinese

## Install
- Installer: close the game and run the installer from Releases. It installs UE4SS too if it's missing.
- Manual: extract [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS/releases) (experimental) into `GCMC\Binaries\Win64\`, then copy the `GemFilter` folder into `Win64\ue4ss\Mods\`.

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

## TimePause

A time pause mod. Adds a "时间暂停" (Time Pause) switch under "操作提示" in Settings → Gameplay.

- When on, processing, faceting, jewelry crafting and similar actions don't consume in-game time
- Sleeping and the pocket watch still advance time
- The switch state is saved across restarts

Install: copy the `TimePause` folder into `Win64\ue4ss\Mods\` (UE4SS required).

| File | Purpose |
| --- | --- |
| `main.lua` | Entry point |
| `adapter_ue4ss.lua` | Adapter: all UE4SS calls |
| `time_pause.lua` | Switch state and saving |
| `config.lua` | Configuration |

## Tests and packaging
```
lua5.4 tests/test_time_pause.lua
lua5.4 tests/test_gem_logic.lua
lua5.4 tests/test_filter_panel.lua
lua5.4 tests/test_controller.lua
installer/build.sh <payload-dir> <output-dir>   # needs makensis; payload layout is described in the script
```
