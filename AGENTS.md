# AGENTS.md — Prompt & Load

## Project Overview
**Prompt & Load** is a LAN-focused first-person shooter built in **Godot 4 (GDScript)** centered on the **Weapon Master (Gun Game)** mode, with round-based **Team Deathmatch**, a **1v1 Tournament** and a **1v1 Duel** over several rounds as further modes. The core twist: players prompt their own weapons before or between rounds, and those generated weapons populate the shared progression ladder.

- **Development Environment:** macOS (Apple Silicon)
- **Primary Play Target:** Windows Desktop (`.exe` exported directly from macOS with **Embed PCK** enabled)
- **Networking:** Pure LAN Listen Server (`ENetMultiplayerPeer`, UDP port `7777`) + zero-config UDP broadcast discovery (`PacketPeerUDP`, port `7778`). No cloud relays, no external databases, no NAT punch-through required.

---

## Core Engineering Rules

### 1. Naming & File Structure
- Keep **all** file and folder names strictly lowercase `snake_case` (macOS is typically case-insensitive; Windows/Linux exports are not).
- Use typed GDScript everywhere (`var speed: float = 8.0`, `func get_weapon(id: String) -> WeaponData:`).
- Maintain this directory layout:
  - `res://scenes/menus/` — Main menu, LAN browser, host lobby, prompt armory
  - `res://scenes/game/` — Match arena, player prefab, HUD
  - `res://scripts/networking/` — `NetworkManager` and `GameShare` autoloads, UDP discovery
  - `res://scripts/weapons/` — `WeaponData` resource, procedural animator, `PromptWeaponGenerator`
  - `res://scripts/gamemode/` — Server-authoritative Weapon Master logic
  - `res://resources/weapons/` — Default/starter `.tres` weapon definitions
  - `res://scripts/core/` — `Settings`, `Sfx`, `SceneChanger` autoloads
  - `res://scripts/player/`, `res://scripts/effects/`, `res://scripts/ui/` — controller and hand IK, pooled effects, HUD and menus
  - `res://assets/` — Models (`.glb`), audio, textures
  - `res://art_source/`, `res://tools/` — Raw models and the scripts that bake them; not exported

### 2. Networking & Authority
- **Server-authoritative by default:** All kills, weapon tier increments/demotions, match wins, and round transitions are validated and executed on the server (`multiplayer.is_server()`).
- **Double-kill protection:** On a confirmed kill, immediately advance the killer's tier and lock firing/swapping briefly so a second kill cannot register with the previous weapon.
- **Four modes, one match shell:** `WeaponMaster` runs `mode`, armory and phases. The rules of the other modes are in its children: `TeamMatch` (teams, score, weapon orders) and `Tournament` (bracket, fighters, podium). 1v1 Duel is a `Tournament` with `is_single`: one duel to `MatchRules.duel_wins`, and the winner stays for the next match. `MatchArena` loads the map of the mode and decides when a round or duel is over. Check `WeaponMaster.mode` before assuming tiers mean progress, and `WeaponMaster.can_hurt` before hurting, pushing or targeting anybody.
- **Bracket:** `Tournament` draws all duels before the first one; a duel has a `stage` and a `row`, and its winner goes on to the next stage, row / 2. `BracketView` draws exactly that tree. It appears before the first duel, between duels, at the end and while Tab is held.
- **Team colours belong to teams:** in a team match nothing else may tint a body. Effects show as particles and white text there. `TeamMatch.COLORS` stay away from the element colours.
- **Bots:** negative peer ids in `WeaponMaster.bots`, only thinking on the server. `BotBrain` fills the same `PlayerIntent` as the keyboard and fires through the same server functions, so bots obey every rule for players; never give them shortcuts. They only know what they see, hear or feel. `BotNavigation` is baked from the map's collision when a match with bots loads. `MatchRules.get_bot_count` decides how many there are, `BotBrain.SKILLS` how good. RPCs to one peer have to skip them (`peer_id in WeaponMaster.ready_peers`).
- **Spectators:** in a tournament or duel everybody but the two fighters is an invulnerable player in the stands (`is_spectating`) who throws food through `CrowdThrows`. Physics layer 3 is a barrier for bodies only, so food passes it.
- **Keep RPCs strict:** Explicitly use `@rpc("authority", "reliable")` or `@rpc("any_peer", "reliable")`—avoid untyped `@rpc` annotations.
- **Sharing the game:** `GameShare` serves the .exe over HTTP from port 8080 up, in its own thread. It is off until the player switches it on in the main menu, and that is never saved. Keep it to the two fixed paths and private addresses, never build a file path from a request, and keep the speed limit during a match.
- **Updates:** `Updater` reads `release_info.json` from the website, which is built from the newest GitHub release. It needs the tag `vX.Y.Z`, the .exe and its SHA-256 in the release notes. It never downloads without a click, only from this repository, and never starts a file whose checksum is wrong. Games of different versions refuse each other.
- **Broadcast hygiene:** Keep UDP discovery packets tiny (plain JSON under ~512 bytes) containing only `server_name`, `port`, `player_count`, `max_players`, `mode` and `version`.

### 3. Weapon System & Prompt Pipeline
- **Single data contract:** Every weapon—default or player-prompted—must resolve to a `WeaponData` (`Resource`) object.
- **Pre-load on spawn:** Instantiate/pool all ladder weapons under the player's `WeaponMount` node (hidden) on spawn. Swap by toggling visibility and updating stats—never instantiate `.tscn`/`.glb` mid-firefight.
- **Procedural animations first:** Use code/Tweens for equip pop-up, recoil kick, mouse sway, and walk bob. Do not assume weapons have baked animation tracks.
- **Standardized orientation:** Weapon meshes face `-Z` forward, origin at grip/hand, and expose a `MuzzlePoint` (`Marker3D`) child node.
- **Behaviours are picks:** a weapon is one entry from each list in `WeaponData` (`FIRE_MODES`, `FLIGHTS`, `IMPACTS`, `ELEMENTS`, `QUIRKS`, `FINISHES`) plus parts and props from `WeaponLibrary`. Any combination must work. Fun beats balance, but power has a price: `WeaponData._balance()` rates every weapon once and makes strong ones heavier, slower to reload and wilder. A new behaviour needs an entry in `POWER_FACTORS`. Every weapon has an `effective_range`; beyond it damage fades and projectiles drop.
- **Everything untrusted goes through `WeaponData.sanitize()`:** generators, RPC dictionaries.
- **Options by name:** `WeaponCatalog` lists every phrase a prompt can use. The lobby's Ideas panel shows it and both generators obey it, so a new option belongs there too.
- **One design per player:** `WeaponMaster.armory` holds a single weapon per peer; forging again replaces it.
- **Sights:** `WeaponSight.SIGHTS` holds zoom, reticle and view of each; the models are `attachments.sight` in `tools/weapon_parts.json` (simple ones as `shapes`). Open sights draw their reticle in the glass (`sight_glass.gdshader`), scopes fill the screen (`scope.gdshader`). `is_scoped()` means scopes only.
- **Grenades:** `Grenades` flies them on all peers; the server decides bounces off people, corrects the rest and detonates them through `HitResolver`. A new kind is an entry in `Grenades.KINDS`. The server picks one kind per life, and the same for everybody in modes with rounds. A new match rule is a property of `MatchRules` plus an entry in its `SETTINGS` and `DEFAULTS`.
- **Ladder:** nine shuffled guns, then a melee weapon. Everybody also carries a melee weapon in the second slot (`Player.Slot`).
- **Weapon library:** `resources/weapon_library.res` is baked from `art_source/` and `tools/weapon_parts.json` with `tools/build_weapon_library.gd`. A new gun, melee weapon or prop is a file plus an entry there; the AI forge offers it automatically.
- **AI forge:** `LlmWeaponGenerator` talks to any OpenAI-compatible chat endpoint. The host sets endpoint, token and model in the lobby (`Settings.forge_*`); without that, Command Code (`DEFAULT_*` constants) is used. Only the host calls the API. Any failure falls back to the offline parser.
- **Host's token:** stays in `user://settings.cfg` on the host. Never log it or send it to clients. The built-in key is only used with the built-in endpoint.
- **API key:** `COMMANDCODE_API_KEY` from the environment or `.env` (project root, or next to an exported game). Never commit, log, export or send it to clients.
- **Offline-first prompt parser:** `PromptWeaponGenerator.generate_weapon(prompt: String) -> WeaponData` must keep a deterministic local keyword fallback working with zero API keys, and keep all stats inside `WeaponData.LIMITS`.

### Art Style
- Stick with Quaternius low-poly: flat-shaded, matte, muted colors, no textures. Sources: [Ultimate Guns Pack](https://quaternius.com/packs/ultimategun.html) and [Ultimate Modular Men Pack](https://quaternius.com/packs/ultimatemodularcharacters.html), both CC0.
- Characters live in `res://assets/models/characters/` and are listed in `CharacterCatalog`; players pick one in the lobby.
- The arenas are `scenes/game/town.tscn` (with `town_hall.tscn` in the middle) and `scenes/game/gulag.tscn` for tournament and duel. The town is built from the props in `res://assets/models/town/`. Props are baked at real-world size with collision by `tools/build_town_props.gd` from `art_source/` and `tools/town_props.json`; place them unscaled. Buildings collide with every triangle, from both sides; keep spawn markers out from under roofs. Spawn points are the markers under `SpawnPoints`; Team Deathmatch uses the two groups under `TeamSpawns`. Keep the streets open and props sparse: the town has to work for both modes.
- `scenes/game/gulag.tscn` is written by `tools/build_gulag.py`; change the script, not the scene. It is point-symmetric so that both sides are equal, and neither holding cell may see the other. It brings its own `WorldEnvironment` and `Sun`, which replace the ones of `MatchArena`.
- `art_source/` and `tools/` are not exported.

- **Order matters on the host:** RPCs to yourself run at once, so a kill can swap the weapon in the middle of firing. Show and play a shot before telling the server about it.
- **Death:** a dead character is a `Ragdoll`, simulated by every peer for itself. It works in metres and skeleton space, because the men's and women's rigs use different units.
- **Close combat first:** `BLOOM`, `HIP_SPREAD` and `RANGES` keep long bursts and distant fights unrewarding. In the town, tall cover (`town_cover.tscn`) keeps the average free view around 14 m; check that no street can be seen from end to end after changing it.
- **Round start:** peers report `notify_settled` once they run smoothly; then the server announces a start time on the shared `MatchClock`, and every peer enters `PLAYING` by itself at that moment. Never start a round from the arrival of an RPC or a local timer.
- **How tall is a player:** crouching changes hitbox, eyes and head. Use `get_chest()`, `get_head()` and `get_drop()`, not fixed heights.
- **Stats:** `MatchStats` counts on the server and feeds the Tab table.
- **Destruction:** everything in the group `breakable`, with metadata `material` (one of `Destruction.MATERIALS`), breaks. Walls are plain `BoxMesh` bodies that are split into bricks at load time and show their joints from the start. The server decides, blocks and bricks are named by index, so the order in the scene must be the same for everybody. Containers, trucks and houses stay whole to keep long views blocked. New weapon hits on the world have to call `Destruction.hit` or `blast`.
- **Match rules:** what the host can set (health, friendly fire) lives in `MatchRules` (`WeaponMaster.rules`), is synced to clients and shown in the lobby's match settings. Never hard-code a player's health. `can_hurt` asks whether damage may arrive, `is_enemy` whom homing shots, ricochets and lightning go for.
- **Effects are visible:** `StatusEffects.NAMES`, `COLORS` and `DESCRIPTIONS` feed the owner's `EffectList`, the shooter's floating text and the label above a player. A new element needs an entry in each.
- **Walls stop everything:** all shots go through `ShotSimulator._raycast` (it also notices a start inside a shape), and proximity hits need `has_clear_path`.
- **Sudden death:** `DeathCircle` closes in on the middle of the map in Team Deathmatch. Every peer runs it from its own round clock; only the server deals its damage.

### Brand
- Logos and font come from `web/assets/`. The game uses copies in `res://assets/brand/`: change both together. Chakra Petch is the theme font (`resources/ui_theme.tres`), OFL licence included.
- Lobby and menus must fit 1280×720 with 10 players: let lists scroll, never the page.

### Audio & Feel
- All sound goes through the `Sfx` autoload: `play` (own actions), `play_at` (in the world), `play_interface` (menus, tuned feedback). A new sound is a `.wav` in `res://assets/audio/` plus an entry in `Sfx.CUES`. CC0 sources only; list them in `assets/credits.txt`.
- Weapons pick their firing sound with `WeaponData.sound`.
- The owning client plays its own feedback at once, on input. Others get it from the server's RPC. Never wait for the network before reacting to the player.
- Recoil, landing and reload motion are spring impulses in `WeaponAnimator`; effects are pooled in `ArenaEffects`. Do not instantiate nodes during a fight.
- Change scenes with `SceneChanger.change_to`, and keep player preferences in `Settings`.

### 4. MCP Workflow & Verification
- Before creating new files or refactoring, inspect the current scene tree and `project.godot` via Godot MCP.
- Prefer small, targeted edits to `.tscn`, `.tres`, and `.gd` files.
- **Always verify after edits:** Run/check via MCP for GDScript parse errors, missing node paths, or runtime stderr messages before marking a task complete.
- Never silently delete existing input map actions, autoloads, or export presets.

### 5. Git & Cross-Platform Safety
- Avoid macOS-only paths or hard-coded absolute filesystem paths. Always use `res://` for project assets and `user://` for runtime data/logs.
- Test non-resource files (`.json`, `.txt`) carefully—if added later, note them so they are included in the Windows export preset filters.
- Keep commits modular and reversible (e.g., networking changes separate from weapon UI changes).
