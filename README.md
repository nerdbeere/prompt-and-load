<p align="center">
  <img src="web/assets/logo-full.svg" alt="Prompt &amp; Load" width="560">
</p>

<p align="center">
  <b>Describe a gun. Then survive everyone else's.</b><br>
  A LAN shooter for up to 10 players where everybody designs their own weapon with a prompt.
</p>

<p align="center">
  <a href="https://nerdbeere.github.io/prompt-and-load/"><b>Download for Windows</b></a>
  &nbsp;·&nbsp;
  <a href="https://github.com/nerdbeere/prompt-and-load/releases">All releases</a>
</p>

![A fight outside the hall](docs/screenshots/town.jpg)

## What it is

Before a match, every player types an idea: *"sniper that shoots angry geese which come back"*. The game turns it into a real weapon with its own look, behaviour, name and bad jokes, and throws it into the match for everybody to use.

- **Weapons from words.** Homing, bouncing, boomerang or splitting shots. Fire, ice, shock, acid or slag. Black holes, chain lightning, guns that talk, guns that fire sharks. The **Ideas** list in the lobby shows everything you can ask for.
- **Look through it.** Red dots, holo and reflex sights with a reticle in the glass, and scopes from 2.3x to 5.5x, each with its own view.
- **Power has a price.** Strong weapons are heavier, kick harder and reload slower, and every weapon has a range.
- **Walls break.** Shoot out single bricks, blow a hole to crawl through, or set off the red barrels. Everything is repaired for the next round.
- **Your rules.** The host sets health, friendly fire (off, light or full) and whether walls break in the lobby.
- **Grenades.** Frag, firebomb, freeze and black hole. You get another kind every life, and the host decides how many.
- **Bots.** They hunt, dodge, take cover to reload and climb the ladder with your weapons. The host picks how many join and how good they are.
- **Pure LAN.** Host, join, play. No accounts, no servers, no internet needed.

![The list of ideas](docs/screenshots/ideas.jpg)

## Modes

| Mode | How it works |
| --- | --- |
| **Weapon Master** | Every kill gives you the next of ten weapons. The last one is always a melee weapon, and one kill with it wins. Beat somebody in melee and they drop a weapon. |
| **Team Deathmatch** | One life per round, first to three wins. Everybody plays the same five weapons in a different order. If a round drags on, a burning circle closes in. |
| **1v1 Tournament** | Random duels in the gulag until there is a first, second and third place. The bracket shows every match from the start. Everybody else watches from the stands and throws food. |
| **1v1 Duel** | Two fighters, first to 3, 5, 7 or 10 rounds. Every round brings a new weapon and swaps the sides. The winner stays, the others take turns. |

| | |
| --- | --- |
| ![The town](docs/screenshots/overview.jpg) | ![The gulag](docs/screenshots/tournament.jpg) |
| ![The lobby](docs/screenshots/lobby.jpg) | ![The main menu](docs/screenshots/menu.jpg) |

## Play

1. Download `prompt_and_load_v….exe` (Windows, 64-bit). Nothing to install.
2. If Windows SmartScreen warns about it, choose **More info → Run anyway**. The file is not signed.
3. Allow access on **private networks** when Windows asks.
4. One player picks **Host a game**. The others pick **Find a game** or enter the host's IP.

Only one of you has to download it from here: switch on **Let others download the game from here** in the main menu, and the others can get it from the address shown there, such as `http://192.168.0.10:8080`.

The game tells you on the start screen when there is a new version, and installs it with one click. Everybody needs the same version. The game uses UDP port 7777 to play and 7778 to find games, and TCP port 8080 to share itself. Alone, you play against bots.

### Controls

| | |
| --- | --- |
| Move, sprint, jump | `W` `A` `S` `D`, `Shift`, `Space` |
| Crouch | `Ctrl` or `C` |
| Fire, aim, reload | Left click, right click, `R` |
| Throw a grenade | `G`, hold it to see where it lands |
| Swap to melee and back | `V`, `1` / `2` or mouse wheel |
| Stats | hold `Tab` |
| Menu | `Esc` |

## AI weapons

With a language model, prompts can be anything. Without one, the game builds weapons from the keywords it knows, fully offline.

Only the **host** needs access. In the lobby, **AI settings** takes an endpoint, an access token and a model name. Any OpenAI-compatible API works, including local ones such as Ollama. The token stays on the host's computer and is never sent to other players; the prompts of all players go to that endpoint.

## Development

Built with [Godot 4.8](https://godotengine.org) and typed GDScript.

```bash
git clone https://github.com/nerdbeere/prompt-and-load.git
```

Open `project.godot` in Godot and press play. To test the network, start several instances on one computer and join `127.0.0.1`.

To build the Windows version, install the Windows export templates, then run:

```bash
./web/scripts/build_windows.sh        # build/prompt_and_load.exe
./web/scripts/release.sh v0.3.0       # build and publish a release
```

| Folder | What is in it |
| --- | --- |
| `scripts/`, `scenes/`, `resources/` | The game |
| `assets/` | Models, sounds, logos and font used by the game |
| `art_source/`, `tools/` | Raw models and the scripts that turn them into weapons and town props |
| `web/` | Download page and release scripts, see [web/README.md](web/README.md) |
| `AGENTS.md` | Architecture and conventions, for people and coding agents |

## Credits

Characters, weapons and town by [Quaternius](https://quaternius.com). Sounds from The Free Firearm Sound Library, Fantozzi and [Kenney](https://kenney.nl), among others. Font: Chakra Petch by Cadson Demak. The full list with licences is in [assets/credits.txt](assets/credits.txt).
