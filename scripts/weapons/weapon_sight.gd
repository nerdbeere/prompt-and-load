class_name WeaponSight
extends RefCounted
## What each sight in WeaponLibrary does. Open sights are glass to look through, with a reticle that
## floats in it; scopes fill the screen. A new sight is a model in tools/weapon_parts.json plus an
## entry here.

## Reticles in the glass, in the order resources/shaders/sight_glass.gdshader numbers them.
enum Reticle { DOT, CIRCLE_DOT, CHEVRON, HEART }
## Views through a scope, in the order resources/shaders/scope.gdshader numbers them.
enum View { DUPLEX, MIL_DOTS, COMBAT, TOY, DIGITAL }

const IRON_ZOOM: float = 1.25
## zoom: magnification. hint: for the list of ideas.
## Open sights: glass: height of its middle, half width, half height and place along the gun, in metres.
## Scopes: hip_spread: degrees added when fired without looking through it.
const SIGHTS: Dictionary[String, Dictionary] = {
	"red_dot": {"zoom": 1.4, "hint": "Clear view, 1.4x", "reticle": Reticle.DOT, "color": Color("ff3b30"), "is_round": true, "glass": Vector4(0.036, 0.0215, 0.0215, 0.0)},
	"micro_dot": {"zoom": 1.3, "hint": "Tiny and quick, 1.3x", "reticle": Reticle.DOT, "color": Color("4dff6a"), "is_round": false, "glass": Vector4(0.025, 0.0155, 0.0135, -0.012)},
	"holo_sight": {"zoom": 1.6, "hint": "Ring and dot, 1.6x", "reticle": Reticle.CIRCLE_DOT, "color": Color("ff4a3d"), "is_round": false, "glass": Vector4(0.0365, 0.021, 0.0185, -0.012)},
	"reflex_sight": {"zoom": 1.5, "hint": "Arrow in a wide window, 1.5x", "reticle": Reticle.CHEVRON, "color": Color("ffb52e"), "is_round": false, "glass": Vector4(0.031, 0.0195, 0.0185, -0.02)},
	"lovely_sight": {"zoom": 1.4, "hint": "Has cat ears, 1.4x", "reticle": Reticle.HEART, "color": Color("ff5fa8"), "is_round": true, "glass": Vector4(0.036, 0.0215, 0.0215, 0.0)},
	"combat_scope": {"zoom": 2.3, "hint": "For medium range, 2.3x", "view": View.COMBAT, "hip_spread": 1.2},
	"classic_scope": {"zoom": 3.6, "hint": "Cross hairs, 3.6x", "view": View.DUPLEX, "hip_spread": 3.0},
	"toy_scope": {"zoom": 3.0, "hint": "From a cereal box, 3x", "view": View.TOY, "hip_spread": 2.4},
	"digital_scope": {"zoom": 4.2, "hint": "Shows the distance, 4.2x", "view": View.DIGITAL, "hip_spread": 3.0},
	"long_scope": {"zoom": 5.5, "hint": "For very long range, 5.5x", "view": View.MIL_DOTS, "hip_spread": 3.5},
}


static func is_scope(sight: String) -> bool:
	return SIGHTS.has(sight) and SIGHTS[sight].has("view")


static func has_glass(sight: String) -> bool:
	return SIGHTS.has(sight) and SIGHTS[sight].has("glass")


static func get_zoom(sight: String) -> float:
	return SIGHTS[sight]["zoom"] if SIGHTS.has(sight) else IRON_ZOOM


static func get_hint(sight: String) -> String:
	return SIGHTS[sight]["hint"] if SIGHTS.has(sight) else ""


## All open sights, or all scopes.
static func get_names(scopes: bool) -> Array[String]:
	return SIGHTS.keys().filter(func(sight: String) -> bool: return is_scope(sight) == scopes)
