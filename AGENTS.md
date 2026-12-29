# AGENTS.md — Prompt & Load

## Project Overview
**Prompt & Load** is a LAN-focused first-person shooter built in **Godot 4 (GDScript)** centered on the **Weapon Master (Gun Game)** mode. The core twist: players prompt their own weapons before or between rounds, and those generated weapons populate the shared progression ladder.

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
  - `res://scripts/networking/` — `NetworkManager` autoload, UDP discovery
  - `res://scripts/weapons/` — `WeaponData` resource, procedural animator, `PromptWeaponGenerator`
  - `res://scripts/gamemode/` — Server-authoritative Weapon Master logic
  - `res://resources/weapons/` — Default/starter `.tres` weapon definitions
  - `res://scripts/core/` — `Settings`, `Sfx`, `SceneChanger` autoloads
  - `res://scripts/player/`, `res://scripts/effects/`, `res://scripts/ui/` — controller and hand IK, pooled effects, HUD and menus
  - `res://assets/` — Models (`.glb`), audio, textures

### 2. Networking & Authority
- **Server-authoritative by default:** All kills, weapon tier increments/demotions, match wins, and round transitions are validated and executed on the server (`multiplayer.is_server()`).
- **Double-kill protection:** On a confirmed kill, immediately advance the killer's tier and lock firing/swapping briefly so a second kill cannot register with the previous weapon.
- **Keep RPCs strict:** Explicitly use `@rpc("authority", "reliable")` or `@rpc("any_peer", "reliable")`—avoid untyped `@rpc` annotations.
- **Broadcast hygiene:** Keep UDP discovery packets tiny (plain JSON under ~512 bytes) containing only `server_name`, `port`, `player_count`, `max_players`, and `mode`.

### 3. Weapon System & Prompt Pipeline
- **Single data contract:** Every weapon—default or player-prompted—must resolve to a `WeaponData` (`Resource`) object.
- **Pre-load on spawn:** Instantiate/pool all ladder weapons under the player's `WeaponMount` node (hidden) on spawn. Swap by toggling visibility and updating stats—never instantiate `.tscn`/`.glb` mid-firefight.
- **Procedural animations first:** Use code/Tweens for equip pop-up, recoil kick, mouse sway, and walk bob. Do not assume weapons have baked animation tracks.
- **Standardized orientation:** Weapon meshes face `-Z` forward, origin at grip/hand, and expose a `MuzzlePoint` (`Marker3D`) child node.
- **AI forge:** `LlmWeaponGenerator` asks Command Code (`MODEL` constant) for an archetype, multipliers and looks; base stats and limits stay in the game. Only the host calls the API. Any failure falls back to the offline parser.
- **API key:** `COMMANDCODE_API_KEY` from the environment or `.env` (project root, or next to an exported game). Never commit, log, export or send it to clients.
- **Offline-first prompt parser:** `PromptWeaponGenerator.generate_weapon(prompt: String) -> WeaponData` must keep a deterministic local keyword fallback working with zero API keys, and clamp all stats inside balanced min/max bounds.

### Art Style
- Stick with Quaternius low-poly: flat-shaded, matte, muted colors, no textures. Sources: [Ultimate Guns Pack](https://quaternius.com/packs/ultimategun.html) and [Ultimate Modular Men Pack](https://quaternius.com/packs/ultimatemodularcharacters.html), both CC0.
- Guns live in `res://assets/models/weapons/` as shipped (grip at origin, barrel `+X`); `WeaponView` turns them to `-Z`. A new gun also needs an entry in `WeaponData.MODELS`.
- Characters live in `res://assets/models/characters/` and are listed on the `MatchArena` scene.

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
