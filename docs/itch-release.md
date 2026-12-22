# Releasing desktop builds on itch.io

Dungeon Meshi ships Windows, Linux and macOS builds on itch.io, the same way Portals does. The itch page is also what lets Portals launch the game from Portals Party (through the itch app).

## Export

Presets live in `export_presets.cfg` (tracked in git): "Windows Desktop", "Linux" and "macOS". Templates for Godot 4.7.stable must be installed.

All three leave out `docs/` and the unused mod addons (`addons/mod_loader`, `addons/mod_tool`, `addons/JSON_Schema_Validator`; they don't parse without the ModLoader autoload). Don't exclude `tools/`: the game loads `tools/load_all_objects.gd` and `tools/file_search.gd` at runtime.

Builds land next to the Portals and Beetle Sumo ones:

| Platform | File |
| --- | --- |
| Windows | `C:\Users\mibat\Godot Exports\Dungeon Meshi\windows_build\DungeonMeshi.exe` (pck embedded) |
| Linux | `C:\Users\mibat\Godot Exports\Dungeon Meshi\linux_build\DungeonMeshi.x86_64` (pck embedded) |
| macOS | `C:\Users\mibat\Godot Exports\Dungeon Meshi\macos_build\DungeonMeshi.zip` (universal, ad-hoc signed, not notarized, bundle id `com.taishogames.dungeonmeshi`) |

From the repo root, with `G` set to `C:/GodotApp/Godot_v4.7_install/Godot_v4.7-stable_win64_console.exe`:

```sh
"$G" --headless --path . --import
"$G" --headless --path . --export-release "Windows Desktop"
"$G" --headless --path . --export-release "Linux"
"$G" --headless --path . --export-release "macOS"
```

Each should exit 0 with no `SCRIPT ERROR` lines. macOS export needs `textures/vram_compression/import_etc2_astc=true` in `project.godot` (already set).

Quick boot check of the Windows build:

```sh
DungeonMeshi.exe --headless --quit-after 600 --log-file run.log
```

## Upload with butler

Butler comes with the itch app: `%APPDATA%\itch\broth\butler\versions\<version>\butler.exe` (`.chosen-version` in the folder above names the current one). It is already logged in on this machine.

Bump `config/version` in `project.godot` and the Windows file and product versions in `export_presets.cfg` together, then push with the same number:

```sh
butler push "C:/Users/mibat/Godot Exports/Dungeon Meshi/windows_build" taishogames/dungeon-meshi:windows --userversion X.Y.Z
butler push "C:/Users/mibat/Godot Exports/Dungeon Meshi/linux_build" taishogames/dungeon-meshi:linux --fix-permissions --userversion X.Y.Z
butler push "C:/Users/mibat/Godot Exports/Dungeon Meshi/macos_build/DungeonMeshi.zip" taishogames/dungeon-meshi:mac --userversion X.Y.Z
butler status taishogames/dungeon-meshi
```

Push the Mac zip itself, not its folder, so the `.app` keeps its exec bits. Add `--dry-run` to any push to see what would go up. The channel names tag the platforms automatically.

The page is **https://taishogames.itch.io/dungeon-meshi** (Draft until made Public). First release: 0.1.0 on 2026-12-19. Put its numeric game id into `itch_game_id` in Portals' `data/party_games/dungeon_meshi.json` on `desktop-main`, so Portals Party can launch it through the itch app.
