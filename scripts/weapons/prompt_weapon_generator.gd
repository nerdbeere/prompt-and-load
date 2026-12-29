class_name PromptWeaponGenerator
extends Node
## Turns a prompt into a balanced WeaponData, offline, from keywords. Runs on the server only.
##
## Other backends extend this class and override `_build_weapon`; see LlmWeaponGenerator.
## Callers only use `generate_weapon`, which clamps whatever comes back.

## The backend could not answer, so the weapon was made from keywords instead.
signal fell_back(reason: String)

const MAX_JITTER: float = 0.08
const JITTERED_STATS: Array[String] = ["damage", "fire_rate", "reload_time", "spread", "recoil_kick"]

const ARCHETYPES: Dictionary[String, Dictionary] = {
	"sniper": {"fire_mode": "semi", "sound": "sniper", "damage": 95.0, "fire_rate": 0.8, "magazine_size": 5, "reload_time": 2.4, "spread": 0.05, "recoil_kick": 4.5, "scale": Vector3.ONE, "models": ["sniper_rifle_1", "sniper_rifle_2", "sniper_rifle_4"]},
	"shotgun": {"fire_mode": "shotgun", "sound": "shotgun", "damage": 11.0, "fire_rate": 1.2, "magazine_size": 6, "reload_time": 2.2, "spread": 4.5, "recoil_kick": 4.0, "pellets": 9, "scale": Vector3.ONE, "models": ["shotgun_1", "shotgun_2", "shotgun_sawed_off"]},
	"laser": {"fire_mode": "auto", "sound": "laser", "damage": 13.0, "fire_rate": 11.0, "magazine_size": 40, "reload_time": 1.8, "spread": 0.2, "recoil_kick": 0.3, "scale": Vector3.ONE, "models": ["bullpup_3"]},
	"launcher": {"fire_mode": "semi", "sound": "launcher", "blast_radius": 3.0, "damage": 100.0, "fire_rate": 0.8, "magazine_size": 2, "reload_time": 2.6, "spread": 0.3, "recoil_kick": 5.0, "projectile_speed": 38.0, "scale": Vector3(1.7, 1.5, 0.9), "models": ["shotgun_short_stock"]},
	"plasma": {"fire_mode": "auto", "sound": "plasma", "damage": 24.0, "fire_rate": 5.5, "magazine_size": 24, "reload_time": 1.9, "spread": 0.8, "recoil_kick": 0.9, "projectile_speed": 55.0, "scale": Vector3(1.3, 1.1, 1.0), "models": ["bullpup_2"]},
	"smg": {"fire_mode": "auto", "sound": "smg", "damage": 14.0, "fire_rate": 13.0, "magazine_size": 30, "reload_time": 1.4, "spread": 2.0, "recoil_kick": 0.6, "scale": Vector3.ONE, "models": ["submachine_gun_1", "submachine_gun_3", "submachine_gun_4"]},
	"minigun": {"fire_mode": "auto", "sound": "smg", "damage": 12.0, "fire_rate": 15.0, "magazine_size": 60, "reload_time": 3.4, "spread": 3.0, "recoil_kick": 0.5, "scale": Vector3(1.7, 1.4, 1.1), "models": ["assault_rifle_3"]},
	"rifle": {"fire_mode": "auto", "sound": "rifle", "damage": 22.0, "fire_rate": 8.0, "magazine_size": 28, "reload_time": 1.8, "spread": 0.9, "recoil_kick": 1.0, "scale": Vector3.ONE, "models": ["assault_rifle_1", "assault_rifle_3", "assault_rifle_4"]},
	"burst": {"fire_mode": "burst", "sound": "rifle", "damage": 24.0, "fire_rate": 12.0, "magazine_size": 24, "reload_time": 1.7, "spread": 0.7, "recoil_kick": 0.9, "scale": Vector3.ONE, "models": ["assault_rifle_5", "bullpup_1"]},
	"revolver": {"fire_mode": "semi", "sound": "revolver", "damage": 55.0, "fire_rate": 2.4, "magazine_size": 6, "reload_time": 2.0, "spread": 0.4, "recoil_kick": 3.2, "scale": Vector3.ONE, "models": ["revolver_1", "revolver_2"]},
	"pistol": {"fire_mode": "semi", "sound": "pistol", "damage": 30.0, "fire_rate": 5.0, "magazine_size": 12, "reload_time": 1.1, "spread": 0.7, "recoil_kick": 1.4, "scale": Vector3.ONE, "models": ["pistol_1", "pistol_3", "pistol_5"]},
}

const SYNONYMS: Dictionary[String, String] = {
	"railgun": "sniper", "marksman": "sniper", "musket": "sniper", "bow": "sniper",
	"blunderbuss": "shotgun", "scattergun": "shotgun", "boomstick": "shotgun",
	"beam": "laser", "ray": "laser", "raygun": "laser",
	"rocket": "launcher", "bazooka": "launcher", "grenade": "launcher", "cannon": "launcher", "rpg": "launcher",
	"blaster": "plasma", "fireball": "plasma", "magic": "plasma", "wand": "plasma",
	"uzi": "smg", "submachine": "smg", "machinegun": "minigun", "gatling": "minigun", "chaingun": "minigun",
	"assault": "rifle", "carbine": "rifle", "magnum": "revolver", "deagle": "revolver", "handgun": "pistol",
}

## Multipliers on the archetype; "scale" multiplies all three axes.
const MODIFIERS: Dictionary[String, Dictionary] = {
	"fast": {"fire_rate": 1.4, "damage": 0.78, "reload_time": 0.85},
	"rapid": {"fire_rate": 1.4, "damage": 0.78, "reload_time": 0.85},
	"slow": {"fire_rate": 0.65, "damage": 1.35},
	"heavy": {"damage": 1.3, "fire_rate": 0.75, "reload_time": 1.25, "recoil_kick": 1.4, "scale": 1.25},
	"light": {"damage": 0.85, "reload_time": 0.75, "recoil_kick": 0.6, "scale": 0.85},
	"tiny": {"damage": 0.8, "magazine_size": 0.7, "reload_time": 0.65, "recoil_kick": 0.7, "scale": 0.6},
	"small": {"damage": 0.9, "magazine_size": 0.8, "reload_time": 0.8, "scale": 0.8},
	"giant": {"damage": 1.25, "magazine_size": 1.2, "reload_time": 1.4, "recoil_kick": 1.4, "scale": 1.5},
	"huge": {"damage": 1.25, "magazine_size": 1.2, "reload_time": 1.4, "recoil_kick": 1.4, "scale": 1.5},
	"cursed": {"damage": 1.4, "spread": 2.2, "recoil_kick": 1.8, "magazine_size": 0.66},
	"precise": {"spread": 0.3, "fire_rate": 0.85},
	"accurate": {"spread": 0.3, "fire_rate": 0.85},
	"wild": {"spread": 2.0, "fire_rate": 1.25},
}

const COLORS: Dictionary[String, Color] = {
	"red": Color("e5383b"), "orange": Color("f77f00"), "yellow": Color("ffd60a"), "gold": Color("e0a81c"),
	"golden": Color("e0a81c"), "green": Color("38b000"), "lime": Color("9ef01a"), "cyan": Color("22d3ee"),
	"blue": Color("3a86ff"), "purple": Color("8338ec"), "pink": Color("ff5fa2"), "brown": Color("7f5539"),
	"white": Color("f1f1f1"), "black": Color("22222a"), "silver": Color("adb5bd"), "gray": Color("6c757d"),
	"grey": Color("6c757d"), "cursed": Color("5a189a"),
}


## Returns null when the prompt has nothing usable or the backend failed.
func generate_weapon(prompt: String) -> WeaponData:
	var clean_prompt: String = clean(prompt)
	if clean_prompt.is_empty():
		return null
	var weapon: WeaponData = await _build_weapon(clean_prompt)
	if weapon == null:
		return null
	weapon.prompt_text = clean_prompt
	weapon.clamp_to_budget()
	return weapon


static func clean(prompt: String) -> String:
	return prompt.strip_escapes().strip_edges().left(WeaponData.MAX_PROMPT_LENGTH)


func _build_weapon(prompt: String) -> WeaponData:
	# One frame of latency, so callers are always exercised as the coroutine a remote backend needs.
	await get_tree().process_frame
	return parse_locally(prompt)


## Deterministic: the same prompt (ignoring case) gives the same weapon on every machine.
static func parse_locally(prompt: String) -> WeaponData:
	var words: Array[String] = _tokenize(prompt)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = prompt.to_lower().hash()

	var archetype: String = _find_archetype(words)
	if archetype.is_empty():
		archetype = ARCHETYPES.keys()[rng.randi() % ARCHETYPES.size()]
	var stats: Dictionary = ARCHETYPES[archetype].duplicate()

	var color: Color = Color.from_hsv(rng.randf(), 0.65, 0.85)
	var has_color: bool = false
	var applied: Dictionary[String, bool] = {}
	for word: String in words:
		if COLORS.has(word) and (not has_color or word != "cursed"):
			color = COLORS[word]
			has_color = word != "cursed"
		if MODIFIERS.has(word) and not applied.has(word):
			applied[word] = true
			for stat: String in MODIFIERS[word]:
				stats[stat] *= MODIFIERS[word][stat]

	for stat: String in JITTERED_STATS:
		stats[stat] *= rng.randf_range(1.0 - MAX_JITTER, 1.0 + MAX_JITTER)
	var model: String = stats["models"][rng.randi() % stats["models"].size()]
	return _assemble(prompt, prompt.capitalize(), stats, model, color)


## `stats` has the shape of an ARCHETYPES entry.
static func _assemble(prompt: String, display_name: String, stats: Dictionary, model: String, color: Color) -> WeaponData:
	var weapon: WeaponData = WeaponData.new()
	weapon.id = "prompt_%08x" % prompt.to_lower().hash()
	weapon.display_name = display_name
	weapon.fire_mode = stats["fire_mode"]
	weapon.pellets = stats.get("pellets", 1)
	weapon.projectile_speed = stats.get("projectile_speed", 0.0)
	weapon.blast_radius = stats.get("blast_radius", 0.0)
	weapon.magazine_size = roundi(stats["magazine_size"])
	weapon.damage = stats["damage"]
	weapon.fire_rate = stats["fire_rate"]
	weapon.reload_time = stats["reload_time"]
	weapon.spread = stats["spread"]
	weapon.recoil_kick = stats["recoil_kick"]
	weapon.sound = stats["sound"]
	weapon.scale_modifier = stats["scale"]
	weapon.model = model
	weapon.color_primary = color
	return weapon


## Lowercase words, plus neighbouring pairs joined so "machine gun" finds "machinegun".
static func _tokenize(prompt: String) -> Array[String]:
	var words: Array[String] = []
	var matcher: RegEx = RegEx.create_from_string("[a-z]+")
	for found: RegExMatch in matcher.search_all(prompt.to_lower()):
		words.append(found.get_string())
	var tokens: Array[String] = words.duplicate()
	for index: int in range(1, words.size()):
		tokens.append(words[index - 1] + words[index])
	return tokens


static func _find_archetype(words: Array[String]) -> String:
	for word: String in words:
		for candidate: String in [word, word.trim_suffix("s")]:
			if ARCHETYPES.has(candidate):
				return candidate
			if SYNONYMS.has(candidate):
				return SYNONYMS[candidate]
	return ""
