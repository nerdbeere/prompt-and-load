class_name PromptWeaponGenerator
extends Node
## Turns a prompt into a WeaponData, offline, from keywords. Runs on the server only.
##
## Other backends extend this class and override `_build_weapon`; see LlmWeaponGenerator.
## Callers only use `generate_weapon`, which sanitizes whatever comes back.

## The backend could not answer, so the weapon was made from keywords instead.
signal fell_back(reason: String)

const MAX_JITTER: float = 0.15
const JITTERED_STATS: Array[String] = ["damage", "fire_rate", "reload_time", "spread", "recoil_kick"]
## Chance that a behaviour the prompt does not mention is picked anyway.
const SURPRISE_CHANCE: float = 0.3
const SIGHT_CHANCE: float = 0.65

## What a weapon type starts from. Everything else multiplies or replaces these.
const ARCHETYPES: Dictionary[String, Dictionary] = {
	"pistol": {"fire_mode": "semi", "sound": "pistol", "damage": 30.0, "fire_rate": 5.0, "magazine_size": 12, "reload_time": 1.1, "spread": 0.7, "recoil_kick": 1.4, "headshot_multiplier": 2.0, "models": ["pistol_1", "pistol_3", "pistol_5", "toon_pistol", "z_pistol", "retro_pistol", "scifi_pistol_3", "long_pistol", "flintlock"]},
	"revolver": {"fire_mode": "semi", "sound": "revolver", "damage": 58.0, "fire_rate": 2.4, "magazine_size": 6, "reload_time": 1.9, "spread": 0.4, "recoil_kick": 3.2, "headshot_multiplier": 2.5, "models": ["revolver_1", "revolver_2", "toon_revolver"]},
	"smg": {"fire_mode": "auto", "sound": "smg", "damage": 14.0, "fire_rate": 13.0, "magazine_size": 32, "reload_time": 1.3, "spread": 2.0, "recoil_kick": 0.6, "headshot_multiplier": 1.6, "models": ["submachine_gun_1", "submachine_gun_3", "submachine_gun_4", "smg_long", "toon_smg", "z_smg", "scifi_smg"]},
	"rifle": {"fire_mode": "auto", "sound": "rifle", "damage": 23.0, "fire_rate": 8.0, "magazine_size": 28, "reload_time": 1.7, "spread": 0.9, "recoil_kick": 1.0, "headshot_multiplier": 1.8, "models": ["assault_rifle_1", "assault_rifle_3", "assault_rifle_4", "rifle_folding", "toon_ak", "z_rifle", "bullpup_1", "scifi_rifle_3"]},
	"burst": {"fire_mode": "burst", "sound": "rifle", "damage": 25.0, "fire_rate": 11.0, "magazine_size": 24, "reload_time": 1.6, "spread": 0.6, "recoil_kick": 0.9, "headshot_multiplier": 1.9, "models": ["assault_rifle_5", "bullpup_2", "scifi_rifle_4"]},
	"shotgun": {"fire_mode": "shotgun", "sound": "shotgun", "damage": 12.0, "fire_rate": 1.3, "magazine_size": 6, "reload_time": 2.0, "spread": 4.5, "recoil_kick": 4.0, "pellets": 9, "headshot_multiplier": 1.3, "models": ["shotgun_1", "shotgun_2", "shotgun_sawed_off", "toon_shotgun", "z_shotgun", "blunderbuss", "axe_rifle"]},
	"sniper": {"fire_mode": "semi", "sound": "sniper", "damage": 85.0, "fire_rate": 0.9, "magazine_size": 5, "reload_time": 2.2, "spread": 0.05, "recoil_kick": 4.5, "headshot_multiplier": 3.0, "sight": "classic_scope", "models": ["sniper_rifle_1", "sniper_rifle_2", "sniper_rifle_4", "toon_sniper", "scifi_sniper_1", "scifi_sniper_2", "big_sniper", "scoped_rifle", "musket"]},
	"laser": {"fire_mode": "beam", "sound": "laser", "damage": 9.0, "fire_rate": 16.0, "magazine_size": 70, "reload_time": 1.6, "spread": 0.1, "recoil_kick": 0.1, "headshot_multiplier": 1.5, "models": ["bullpup_3", "scifi_rifle_1", "scifi_rifle_2", "scifi_pistol_1", "lightning_gun"]},
	"plasma": {"fire_mode": "auto", "sound": "plasma", "damage": 26.0, "fire_rate": 5.5, "magazine_size": 24, "reload_time": 1.7, "spread": 0.8, "recoil_kick": 0.9, "projectile_speed": 52.0, "headshot_multiplier": 1.6, "models": ["scifi_rifle_5", "scifi_pistol_2", "lightning_gun", "scifi_launcher"]},
	"minigun": {"fire_mode": "spinup", "sound": "smg", "damage": 13.0, "fire_rate": 18.0, "magazine_size": 110, "reload_time": 3.2, "spread": 2.6, "recoil_kick": 0.4, "headshot_multiplier": 1.4, "scale": Vector3(1.4, 1.25, 1.1), "models": ["z_smg", "scifi_launcher", "assault_rifle_3", "grenade_launcher"]},
	"launcher": {"fire_mode": "semi", "sound": "launcher", "damage": 100.0, "fire_rate": 0.9, "magazine_size": 3, "reload_time": 2.2, "spread": 0.3, "recoil_kick": 5.0, "projectile_speed": 38.0, "blast_radius": 3.2, "impact": "explode", "headshot_multiplier": 1.2, "models": ["rocket_launcher", "grenade_launcher", "scifi_launcher", "short_cannon", "flare_gun"]},
	"melee": {"fire_mode": "melee", "sound": "melee", "damage": 62.0, "fire_rate": 1.6, "magazine_size": 1, "reload_time": 1.0, "spread": 0.0, "recoil_kick": 0.0, "headshot_multiplier": 1.0, "reach": 2.7, "models": ["sword"]},
}

const TYPE_WORDS: Dictionary[String, String] = {
	"railgun": "sniper", "marksman": "sniper", "musket": "sniper", "bow": "sniper", "crossbow": "sniper",
	"blunderbuss": "shotgun", "scattergun": "shotgun", "boomstick": "shotgun",
	"beam": "laser", "ray": "laser", "raygun": "laser", "flamethrower": "laser", "hose": "laser",
	"rocket": "launcher", "bazooka": "launcher", "grenade": "launcher", "cannon": "launcher", "rpg": "launcher", "mortar": "launcher",
	"blaster": "plasma", "fireball": "plasma", "magic": "plasma", "wand": "plasma", "thrower": "plasma",
	"uzi": "smg", "submachine": "smg", "machinegun": "minigun", "gatling": "minigun", "chaingun": "minigun",
	"assault": "rifle", "carbine": "rifle", "magnum": "revolver", "deagle": "revolver", "handgun": "pistol",
	"sword": "melee", "axe": "melee", "hammer": "melee", "knife": "melee", "bat": "melee", "blade": "melee", "club": "melee",
	"spear": "melee", "scythe": "melee", "guitar": "melee", "shovel": "melee", "pan": "melee", "staff": "melee", "mace": "melee",
	"anchor": "melee", "cleaver": "melee", "bone": "melee", "paddle": "melee", "katana": "melee", "dagger": "melee", "machete": "melee",
}

## Word -> model, for melee weapons whose name differs from the file.
const MELEE_WORDS: Dictionary[String, String] = {
	"axe": "fire_axe", "hammer": "war_hammer", "mace": "war_hammer", "knife": "combat_knife", "dagger": "bone_knife", "bat": "barbed_bat",
	"club": "bone", "blade": "sword", "katana": "claymore", "machete": "cleaver", "pan": "frying_pan", "fish": "swordfish", "rod": "fishing_rod",
}

## Word -> what it adds: numbers multiply a stat, texts pick an option.
const MODIFIERS: Dictionary[String, Dictionary] = {
	"fast": {"fire_rate": 1.7, "reload_time": 0.7}, "rapid": {"fire_rate": 1.7, "reload_time": 0.7}, "quick": {"fire_rate": 1.5},
	"slow": {"fire_rate": 0.55, "damage": 1.9}, "heavy": {"damage": 1.6, "fire_rate": 0.75, "recoil_kick": 1.5, "size": 1.25},
	"light": {"reload_time": 0.7, "recoil_kick": 0.5, "size": 0.85}, "tiny": {"reload_time": 0.6, "size": 0.6, "projectile_size": 0.6},
	"small": {"size": 0.8}, "giant": {"damage": 1.6, "size": 1.5, "projectile_size": 2.0}, "huge": {"damage": 1.6, "size": 1.5, "projectile_size": 2.0},
	"big": {"damage": 1.3, "size": 1.25, "projectile_size": 1.5}, "precise": {"spread": 0.2}, "accurate": {"spread": 0.2},
	"wild": {"spread": 2.2, "fire_rate": 1.4}, "infinite": {"magazine_size": 4.0},
	"cursed": {"damage": 1.6, "spread": 2.0, "element": "slag", "quirk": "talks", "finish": "glitch"},
	"haunted": {"quirk": "talks", "flight": "homing"}, "talking": {"quirk": "talks"}, "angry": {"quirk": "talks", "damage": 1.3},
	"burning": {"element": "fire"}, "fire": {"element": "fire"}, "flaming": {"element": "fire", "finish": "lava"}, "hot": {"element": "fire"},
	"dragon": {"element": "fire", "finish": "lava"}, "lava": {"element": "fire", "finish": "lava"}, "frozen": {"element": "ice", "finish": "ice"},
	"ice": {"element": "ice", "finish": "ice"}, "cold": {"element": "ice", "finish": "ice"}, "snow": {"element": "ice", "finish": "ice"},
	"electric": {"element": "shock", "impact": "chain"}, "lightning": {"element": "shock", "impact": "chain"}, "shock": {"element": "shock"},
	"toxic": {"element": "acid", "finish": "slime"}, "acid": {"element": "acid", "finish": "slime"}, "poison": {"element": "acid"},
	"slime": {"element": "acid", "finish": "slime"}, "slag": {"element": "slag"}, "rainbow": {"quirk": "random_element", "finish": "candy"},
	"chaos": {"quirk": "random_element", "finish": "glitch"}, "bouncy": {"flight": "ricochet"}, "bouncing": {"flight": "ricochet"},
	"ricochet": {"flight": "ricochet"}, "homing": {"flight": "homing"}, "smart": {"flight": "homing"}, "seeking": {"flight": "homing"},
	"boomerang": {"flight": "boomerang"}, "returning": {"flight": "boomerang"}, "splitting": {"flight": "splitting"},
	"cluster": {"flight": "splitting"}, "growing": {"flight": "growing"}, "exploding": {"impact": "explode"}, "explosive": {"impact": "explode"},
	"bomb": {"impact": "explode"}, "sticky": {"impact": "sticky"}, "gravity": {"impact": "black_hole", "finish": "galaxy"},
	"hole": {"impact": "black_hole", "finish": "galaxy"}, "space": {"finish": "galaxy"}, "galaxy": {"finish": "galaxy"},
	"wind": {"impact": "knockback"}, "yeet": {"impact": "knockback"}, "push": {"impact": "knockback"}, "vampire": {"quirk": "life_steal"},
	"healing": {"quirk": "life_steal"}, "disposable": {"quirk": "throw_reload"}, "throwing": {"quirk": "throw_reload"}, "jump": {"quirk": "rocket_jump"},
	"charge": {"fire_mode": "charge"}, "charged": {"fire_mode": "charge"}, "golden": {"finish": "gold"}, "gold": {"finish": "gold"},
	"rusty": {"finish": "rust"}, "old": {"finish": "rust"}, "neon": {"finish": "neon"}, "cyber": {"finish": "neon"}, "chrome": {"finish": "chrome"},
	"shiny": {"finish": "chrome"}, "candy": {"finish": "candy"}, "camo": {"finish": "camo"}, "glitch": {"finish": "glitch"},
}

const COLORS: Dictionary[String, Color] = {
	"red": Color("e5383b"), "orange": Color("f77f00"), "yellow": Color("ffd60a"), "gold": Color("e0a81c"),
	"golden": Color("e0a81c"), "green": Color("38b000"), "lime": Color("9ef01a"), "cyan": Color("22d3ee"),
	"blue": Color("3a86ff"), "purple": Color("8338ec"), "pink": Color("ff5fa2"), "brown": Color("7f5539"),
	"white": Color("f1f1f1"), "black": Color("22222a"), "silver": Color("adb5bd"), "gray": Color("6c757d"),
	"grey": Color("6c757d"), "cursed": Color("5a189a"),
}

const FLAVORS: Array[String] = [
	"It was like this when I found it.", "Batteries sold separately.", "Do not point at face. Yours, that is.",
	"Banned in eleven towns and one bakery.", "Handmade. Badly.", "Smells faintly of regret.", "The warranty was the first casualty.",
	"As seen in a dream I had.", "Now with fewer safety features!", "My grandmother had one. She won.",
	"Found it in a cereal box.", "Side effects include winning.", "The manual is just screaming.", "Two out of three dentists fear it.",
	"It followed me home.", "Certified pre-owned.", "Not a toy. Well. Not just a toy.", "Technically a kitchen appliance.",
]
## Names for weapons nobody prompted: "Burning Apology".
const NOUNS: Array[String] = [
	"Apology", "Lullaby", "Handshake", "Lawsuit", "Tax Refund", "Breakup", "Bad Idea", "Compliment", "Goodbye", "Birthday", "Diet",
	"Alibi", "Hangover", "Wake-Up Call", "Side Effect", "Life Lesson", "Second Opinion", "Refund", "Plot Twist", "House Guest", "Family Reunion",
]
const QUIPS: PackedStringArray = ["Hey! Careful with me!", "Did you see that?!", "I am TOO loud for this.", "Again! Again!"]


## Returns null when the prompt has nothing usable or the backend failed.
func generate_weapon(prompt: String) -> WeaponData:
	var clean_prompt: String = clean(prompt)
	if clean_prompt.is_empty():
		return null
	var weapon: WeaponData = await _build_weapon(clean_prompt)
	if weapon == null:
		return null
	weapon.id = "prompt_%08x" % clean_prompt.to_lower().hash()
	weapon.prompt_text = clean_prompt
	weapon.sanitize()
	return weapon


static func clean(prompt: String) -> String:
	return prompt.strip_escapes().strip_edges().left(WeaponData.MAX_PROMPT_LENGTH)


func _build_weapon(prompt: String) -> WeaponData:
	# One frame of latency, so callers are always exercised as the coroutine a remote backend needs.
	await get_tree().process_frame
	return parse_locally(prompt)


## Deterministic: the same prompt (ignoring case) gives the same weapon on every machine.
static func parse_locally(prompt: String) -> WeaponData:
	var words: Array[String] = _tokenize(WeaponCatalog.strip_sights(prompt))
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = prompt.to_lower().hash()

	var type: String = _find_type(words)
	if type.is_empty():
		type = _pick(ARCHETYPES.keys(), rng)
	var weapon: WeaponData = create_from_type(type)
	weapon.display_name = prompt.capitalize()
	weapon.flavor_text = _pick(FLAVORS, rng)
	weapon.quips = QUIPS
	weapon.model = _find_model(type, words, rng)
	_surprise(weapon, rng)

	var primary: Color = Color.from_hsv(rng.randf(), 0.6, 0.8)
	for word: String in words:
		if COLORS.has(word):
			primary = COLORS[word]
		if MODIFIERS.has(word):
			_modify(weapon, MODIFIERS[word])
	_paint(weapon, primary)
	for stat: String in JITTERED_STATS:
		weapon.set(stat, weapon.get(stat) * rng.randf_range(1.0 - MAX_JITTER, 1.0 + MAX_JITTER))
	# "shoots burgers" fires them, any other mention hangs one on the gun.
	for prop: String in WeaponLibrary.get_instance().props:
		if prop.get_slice("_", 0) in words or prop.get_slice("_", 0) + "s" in words:
			if weapon.is_melee():
				weapon.charm = prop
			else:
				weapon.ammo_model = prop
	WeaponCatalog.apply(weapon, prompt)
	return weapon


## Only what the prompt asks for by name, for a preview while it is being written.
static func create_plain(prompt: String) -> WeaponData:
	var words: Array[String] = _tokenize(WeaponCatalog.strip_sights(prompt))
	var type: String = _find_type(words)
	if type.is_empty():
		type = "rifle"
	var weapon: WeaponData = create_from_type(type)
	weapon.display_name = prompt.capitalize()
	if weapon.is_melee():
		weapon.model = _find_model(type, words, RandomNumberGenerator.new())
	var primary: Color = Color("9a8f7c")
	for word: String in words:
		primary = COLORS.get(word, primary)
		_modify(weapon, MODIFIERS.get(word, {}))
	_paint(weapon, primary)
	WeaponCatalog.apply(weapon, prompt)
	weapon.sanitize()
	return weapon


## Something to forge when nothing comes to mind, from words in the catalog.
static func create_random_prompt() -> String:
	var sections: Dictionary[String, WeaponCatalog.Section] = {}
	for section: WeaponCatalog.Section in WeaponCatalog.get_sections():
		sections[section.title] = section
	var special: Array[String] = ["How shots fly", "What a hit does", "Element", "Quirk"]
	special.shuffle()
	var parts: Array[String] = ["%s %s" % [_pick_phrase(sections[special[0]]), _pick_phrase(sections["Type"])], _pick_phrase(sections[special[1]])]
	if randf() < 0.5:
		parts.append(_pick_phrase(sections["Shoots"]))
	parts.append(_pick_phrase(sections["Finish"]) if randf() < 0.5 else _pick_phrase(sections["Color"]))
	return ", ".join(parts)


## A finished weapon nobody asked for.
static func create_random() -> WeaponData:
	var prompt: String = create_random_prompt()
	var weapon: WeaponData = parse_locally(prompt)
	weapon.id = "random_%08x" % prompt.hash()
	weapon.maker = "pure chance"
	weapon.prompt_text = prompt
	weapon.display_name = "%s %s" % [prompt.get_slice(" ", 0).capitalize(), NOUNS.pick_random()]
	weapon.sanitize()
	return weapon


static func _pick_phrase(section: WeaponCatalog.Section) -> String:
	return section.options[randi() % section.options.size()].phrase


static func _paint(weapon: WeaponData, primary: Color) -> void:
	weapon.color_primary = primary
	weapon.color_accent = Color.from_hsv(fposmod(primary.h + 0.45, 1.0), 0.6, 0.95)
	weapon.color_secondary = primary.darkened(0.75)


static func create_from_type(type: String) -> WeaponData:
	var weapon: WeaponData = WeaponData.new()
	var base: Dictionary = ARCHETYPES[type]
	for key: String in base:
		if key == "scale":
			weapon.scale_modifier = base[key]
		elif key != "models":
			weapon.set(key, base[key])
	weapon.model = base["models"][0]
	return weapon


static func _surprise(weapon: WeaponData, rng: RandomNumberGenerator) -> void:
	var library: WeaponLibrary = WeaponLibrary.get_instance()
	if rng.randf() < SURPRISE_CHANCE:
		weapon.element = _pick(WeaponData.ELEMENTS, rng)
	if rng.randf() < SURPRISE_CHANCE:
		weapon.quirk = _pick(WeaponData.QUIRKS, rng)
	if rng.randf() < SURPRISE_CHANCE:
		weapon.flight = _pick(WeaponData.FLIGHTS, rng)
	if rng.randf() < SURPRISE_CHANCE and weapon.impact == "none":
		weapon.impact = _pick(WeaponData.IMPACTS, rng)
	if rng.randf() < SURPRISE_CHANCE:
		weapon.finish = _pick(WeaponData.FINISHES, rng)
	if rng.randf() < SURPRISE_CHANCE:
		weapon.charm = _pick(library.props.keys(), rng)
	weapon.sight = pick_sight(weapon, rng.randf(), rng.randi())
	for part: String in ["barrel", "stock", "magazine"]:
		if rng.randf() < 0.6:
			weapon.set(part, _pick(library.get_donors(part), rng))
	if rng.randf() < SURPRISE_CHANCE:
		weapon.underbarrel = _pick(library.attachments["underbarrel"].keys(), rng)


## A fitting sight for a weapon that did not ask for one. Snipers always get a scope.
static func pick_sight(weapon: WeaponData, chance: float, number: int) -> String:
	if weapon.is_melee():
		return ""
	if weapon.sound == "sniper":
		var scopes: Array[String] = WeaponSight.get_names(true)
		return scopes[number % scopes.size()]
	if chance > SIGHT_CHANCE:
		return ""
	var choices: Array[String] = WeaponSight.get_names(false)
	if weapon.sound == "rifle":
		choices.append("combat_scope")
	return choices[number % choices.size()]


static func _modify(weapon: WeaponData, changes: Dictionary) -> void:
	for key: String in changes:
		if key == "size":
			weapon.scale_modifier *= changes[key]
		elif changes[key] is String:
			weapon.set(key, changes[key])
		else:
			weapon.set(key, weapon.get(key) * changes[key])


static func _find_type(words: Array[String]) -> String:
	# A gun named in full wins, so an "axe rifle" is not an axe.
	for word: String in words:
		for type: String in ARCHETYPES:
			if "_" in word and word in ARCHETYPES[type]["models"]:
				return type
	for word: String in words:
		for candidate: String in [word, word.trim_suffix("s")]:
			if ARCHETYPES.has(candidate):
				return candidate
			if TYPE_WORDS.has(candidate):
				return TYPE_WORDS[candidate]
	for word: String in words:
		if WeaponLibrary.get_instance().melee.has(word):
			return "melee"
	return ""


static func _find_model(type: String, words: Array[String], rng: RandomNumberGenerator) -> String:
	if type != "melee":
		return _pick(ARCHETYPES[type]["models"], rng)
	var models: Array = WeaponLibrary.get_instance().melee.keys()
	for word: String in words:
		if word in models:
			return word
	for word: String in words:
		if MELEE_WORDS.has(word):
			return MELEE_WORDS[word]
	return _pick(models, rng)


static func _pick(options: Array, rng: RandomNumberGenerator) -> Variant:
	return options[rng.randi() % options.size()]


## Lowercase words, plus neighbouring pairs joined so "machine gun" finds "machinegun" and
## "frying pan" finds "frying_pan".
static func _tokenize(prompt: String) -> Array[String]:
	var words: Array[String] = []
	var matcher: RegEx = RegEx.create_from_string("[a-z]+")
	for found: RegExMatch in matcher.search_all(prompt.to_lower()):
		words.append(found.get_string())
	var tokens: Array[String] = words.duplicate()
	for index: int in range(1, words.size()):
		tokens.append(words[index - 1] + words[index])
		tokens.append(words[index - 1] + "_" + words[index])
	return tokens
