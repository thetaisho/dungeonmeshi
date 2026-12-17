# Dungeon Meshi Fan Game

An unofficial, free, non-commercial fan game: a party of four delves a dungeon, cooks what it defeats, and spends its gold in town.

This project is not affiliated with or endorsed by the creators or publishers of Dungeon Meshi (Delicious in Dungeon).

## Status
Early overhaul in progress. See the in-game Credits page for everyone whose work this builds on.

## Built on
- The Spelunky Classic source by Derek Yu / Mossmouth, used under the Spelunky User License (non-commercial). Licence notices are kept in the source files.
- GDSpelunky, the Godot port of that source, which this repository was forked from.
- Godot Engine 4.7.

## Running
Open the folder in Godot 4.7 and press Play.

## Project structure
See the [Project Overview](/docs/overview.md).

## How a run works

- Runs start in town, beside the crypt. The crypt leads down to the dungeon entrance, whose door opens onto level 1; its rope climbs back up to town. Runs end back in town. Doors open with Up, the stick pushed up, or the enter-door button.
- Town is one painted backdrop (`backgrounds/town_market.png`): the party walks the ledge of a market arcade, the upgrade stalls sit in its arches, and the low doorway in the fifth arch is the crypt door. Everyone is drawn at the size of the people in the painting, so the camera pulls back to fit the whole picture; stall names pop up when you stand at one. Townsfolk keep the stalls and wander the ledge (placeholder sprites).
- Four heroes always travel together: Laios (sword), Senshi (axe), Chilchuck (dagger and bow) and Marcille (fireballs, limited by mana). Player 1 uses the keyboard or the first controller. Press **Back/Select** on another controller to take over the next companion, and again to hand it back. Heroes nobody is playing follow the leader and fight for themselves.
- In the hub or in town, press **Item** to switch to another hero nobody is playing.
- The camera stays on whoever plays Laios (or the first player if nobody does). It zooms out a little when other players spread out; anyone further away shows as a coloured arrow at the edge of the screen.
- Monsters you kill and fruit you knock off plants leave 5-15 pieces of food each; every piece is one note in the cooking song (up to 48). At the end of every floor the party cooks them in a short rhythm game (press Attack as each note reaches the ring), eats, and recovers before the next floor.
- Whatever a hero is holding when the floor ends comes with them to the next one; a hero with empty hands gets their class tool back. A new run starts everyone with their class tool.
- Gold is kept between runs. Spend it in town on permanent upgrades.
- When a hero falls you can press **LB+RB together** (V on the keyboard) to call the revival team: half your gold for the first call of a run, all of it for later calls. If the whole party is lost, getting everyone back on their feet costs a fifth of your gold.
- The pause screen shows the dungeon map and the credits.

## Where things live

| What | File |
|---|---|
| Hero stats and weapons | `scripts/party/hero_classes.gd` |
| Party, upgrades, revival prices | `scripts/party/party.gd` |
| Companion behaviour | `scripts/party/companion_ai.gd` |
| Monster to ingredient table | `scripts/party/pantry.gd` |
| Cooking game | `objects/cooking/cooking.gd` |
| Town | `objects/town/town.gd` |
| Map positions and area names | `scripts/party/dungeon_map.gd` |
| Credits text | `resources/credits_data.gd` |

## Testing aids

Run the game with arguments after `--`:

- `--autostart [--level=N]` skips the hub; `--town` and `--cook` jump to those rooms (`--cook --cook-empty` arrives with an empty pantry, to see the "nothing to cook" notice).
- `--demo` makes player 1 play by itself and never touches the real save; `--demo-revive` runs a scripted check of the revival prices and the two-call limit; `--demo-switch` changes hero every few seconds in a level; `--demo-door` walks from town through the crypt and the hub into level 1; `--demo-split` adds a second self-playing player who wanders off, to show the zoom and the arrows. `--demo-soak` plays floor after floor unattended (logging what each hero arrives holding); add `--soak-carry` to hand every hero a shotgun before the first exit, to check held items carry over.
- `--shot=TICK,PATH` saves a screenshot, `--quit-at=TICK` exits, `--perf-log` prints tick timings, `--pause-at=TICK[,credits]` opens the pause screen.
