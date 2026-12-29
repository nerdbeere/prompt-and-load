class_name WeaponCatalog
extends RefCounted
## Every option a prompt can ask for by name. The lobby shows it as a list to pick from, and both
## generators obey it: a phrase from here in the prompt always gives that option.


class Option:
	## What to write in the prompt.
	var phrase: String
	var label: String
	var hint: String
	## The WeaponData property it sets; empty for words the generators interpret themselves.
	var property: StringName
	var value: String


class Section:
	var title: String
	var hint: String
	var options: Array[Option] = []


const TYPES: Dictionary[String, String] = {
	"pistol": "Quick and simple", "revolver": "Slow, hard hits", "smg": "Sprays fast", "rifle": "All-rounder",
	"burst rifle": "Three shots at a time", "shotgun": "Brutal up close", "sniper": "Scope and big headshots",
	"laser": "Continuous beam", "plasma": "Visible energy bolts", "minigun": "Spins up, huge magazine", "launcher": "Lobs things that explode",
}
const FEEL: Dictionary[String, String] = {
	"tiny": "Small and light", "giant": "Big, more damage", "fast": "Shoots and reloads faster", "slow": "Slower, hits harder",
	"heavy": "More damage and kick", "precise": "Hardly any spread", "wild": "Faster, sprays everywhere", "infinite": "Huge magazine",
}
## phrase -> [property, value, hint]
const BEHAVIOURS: Dictionary[String, Dictionary] = {
	"How it fires": {
		"full auto": ["fire_mode", "auto", "Hold to keep shooting"], "single shot": ["fire_mode", "semi", "One shot per click"],
		"burst fire": ["fire_mode", "burst", "Three shots per click"], "charge up": ["fire_mode", "charge", "Hold for a bigger shot"],
		"spin up": ["fire_mode", "spinup", "Gets faster while firing"], "beam": ["fire_mode", "beam", "Continuous beam"],
	},
	"How shots fly": {
		"ricochet": ["flight", "ricochet", "Bounces towards enemies"], "homing": ["flight", "homing", "Chases enemies"],
		"boomerang": ["flight", "boomerang", "Comes back and hits again"], "lobbed": ["flight", "lobbed", "Flies in an arc"],
		"growing": ["flight", "growing", "Gets bigger and stronger"], "splitting": ["flight", "splitting", "Splits in the air"],
	},
	"What a hit does": {
		"exploding": ["impact", "explode", "Boom"], "sticky": ["impact", "sticky", "Sticks to people, then explodes"],
		"chain lightning": ["impact", "chain", "Jumps to people nearby"], "black hole": ["impact", "black_hole", "Sucks everybody in"],
		"knockback": ["impact", "knockback", "Sends people flying"],
	},
	"Element": {
		"burning": ["element", "fire", "Sets people on fire"], "freezing": ["element", "ice", "Slows, then freezes solid"],
		"shocking": ["element", "shock", "Shakes their aim"], "acid": ["element", "acid", "Damage for a long time"],
		"slag": ["element", "slag", "They take more damage"],
	},
	"Quirk": {
		"throw to reload": ["quirk", "throw_reload", "The gun is a grenade"], "rocket jump": ["quirk", "rocket_jump", "Recoil launches you"],
		"life steal": ["quirk", "life_steal", "Hits heal you"], "big last shot": ["quirk", "big_last_shot", "Last bullet is huge"],
		"refunds ammo": ["quirk", "hits_refund_ammo", "Hits give ammo back"], "random element": ["quirk", "random_element", "Different every shot"],
		"steady": ["quirk", "steadies", "More accurate while firing"], "talking": ["quirk", "talks", "Has opinions"],
	},
}

## Other names people use -> the phrase in the list.
const ALIASES: Dictionary[String, String] = {
	"reddot": "red dot", "reddots": "red dot", "green dot": "micro dot", "greendot": "micro dot", "holographic": "holo", "holo": "holo sight", "eotech": "holo sight",
	"reflex": "reflex sight", "acog": "combat scope", "cat sight": "lovely sight", "cute sight": "lovely sight", "sniper scope": "long scope", "thermal scope": "digital scope",
}

static var _sections: Array[Section] = []


static func get_sections() -> Array[Section]:
	if not _sections.is_empty():
		return _sections
	_add_words("Type", "Start here, or pick a melee weapon below.", TYPES)
	for title: String in BEHAVIOURS:
		var section: Section = _add_section(title, "")
		for phrase: String in BEHAVIOURS[title]:
			var entry: Array = BEHAVIOURS[title][phrase]
			_add_option(section, phrase, phrase.capitalize(), entry[2], entry[0], entry[1])
	var library: WeaponLibrary = WeaponLibrary.get_instance()
	_add_picks("Shoots", "Instead of bullets.", library.props.keys(), &"ammo_model", "fires %s")
	_add_picks("Finish", "", WeaponData.FINISHES.slice(1), &"finish", "%s finish")
	var colors: Dictionary[String, String] = {}
	for color: String in PromptWeaponGenerator.COLORS:
		if color not in ["golden", "gold", "grey", "cursed"]:
			colors[color] = ""
	_add_words("Color", "", colors)
	_add_words("Size and feel", "", FEEL)
	_add_picks("Melee weapon", "Your own melee weapon also goes in your second slot.", library.melee.keys(), &"model", "%s")
	for scopes: bool in [false, true]:
		var section: Section = _add_section("Scope" if scopes else "Open sight", "Zooms in, bad from the hip." if scopes else "A lit reticle to aim with.")
		for sight: String in WeaponSight.get_names(scopes):
			_add_option(section, sight.replace("_", " "), sight.capitalize(), WeaponSight.get_hint(sight), &"sight", sight)
	_add_picks("Under the barrel", "", library.attachments["underbarrel"].keys(), &"underbarrel", "%s attachment")
	_add_picks("Gun body", "The exact model it is built on.", library.guns.keys(), &"model", "%s body")
	return _sections


## Makes the weapon follow every phrase in the prompt.
static func apply(weapon: WeaponData, prompt: String) -> void:
	var text: String = _normalize(prompt)
	var library: WeaponLibrary = WeaponLibrary.get_instance()
	var found: Array[Option] = []
	for section: Section in get_sections():
		for option: Option in section.options:
			if not option.property.is_empty() and (" %s " % option.phrase in text or " %ss " % option.phrase in text):
				found.append(option)
	# "bone knife" also contains "bone", so the longest phrase has the last word.
	found.sort_custom(func(a: Option, b: Option) -> bool: return a.phrase.length() < b.phrase.length())
	for option: Option in found:
		if option.property == &"model" and library.melee.has(option.value) != weapon.is_melee():
			continue
		if option.property == &"fire_mode" and weapon.is_melee():
			continue
		weapon.set(option.property, option.value)


static func _normalize(prompt: String) -> String:
	var text: String = " %s " % RegEx.create_from_string("[^a-z0-9]+").sub(prompt.to_lower(), " ", true).strip_edges()
	for alias: String in ALIASES:
		if not " %s " % ALIASES[alias] in text:
			text = text.replace(" %s " % alias, " %s " % ALIASES[alias])
	return text


## The prompt without the names of sights, so that a "red dot" does not paint the gun red.
static func strip_sights(prompt: String) -> String:
	var text: String = _normalize(prompt)
	for sight: String in WeaponSight.SIGHTS:
		text = text.replace(" %s " % sight.replace("_", " "), " ").replace(" %ss " % sight.replace("_", " "), " ")
	return text


static func _add_section(title: String, hint: String) -> Section:
	var section: Section = Section.new()
	section.title = title
	section.hint = hint
	_sections.append(section)
	return section


static func _add_words(title: String, hint: String, words: Dictionary[String, String]) -> void:
	var section: Section = _add_section(title, hint)
	for word: String in words:
		_add_option(section, word, word.capitalize(), words[word], "", "")


## Options that come straight from the library, so new parts are listed as soon as they are built.
static func _add_picks(title: String, hint: String, values: Array, property: StringName, phrase: String) -> void:
	var section: Section = _add_section(title, hint)
	for value: String in values:
		_add_option(section, phrase % value.replace("_", " "), value.capitalize(), "", property, value)


static func _add_option(section: Section, phrase: String, label: String, hint: String, property: StringName, value: String) -> void:
	var option: Option = Option.new()
	option.phrase = phrase
	option.label = label
	option.hint = hint
	option.property = property
	option.value = value
	section.options.append(option)
