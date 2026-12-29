extends CanvasLayer
## Autoload: swaps scenes behind black and fades the new one in, so loading never shows a raw cut.

const FADE_TIME: float = 0.45
const LOGO: Texture2D = preload("res://assets/brand/logo_mark.svg")
const LOGO_SIZE: float = 150.0

var _cover: ColorRect = ColorRect.new()
var _tween: Tween


func _ready() -> void:
	layer = 100
	_cover.color = Color("1b1c1d")
	_cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cover.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_cover)
	var logo: TextureRect = TextureRect.new()
	logo.texture = LOGO
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	logo.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	logo.offset_left = -LOGO_SIZE * 0.5
	logo.offset_top = -LOGO_SIZE * 0.5
	logo.offset_right = LOGO_SIZE * 0.5
	logo.offset_bottom = LOGO_SIZE * 0.5
	_cover.add_child(logo)
	_fade_in()


func change_to(path: String) -> void:
	get_tree().change_scene_to_file(path)
	_fade_in()


func _fade_in() -> void:
	_cover.modulate.a = 1.0
	if _tween != null:
		_tween.kill()
	_tween = create_tween()
	# Two frames of black hide the frame in which the new scene builds itself.
	_tween.tween_interval(0.05)
	_tween.tween_property(_cover, "modulate:a", 0.0, FADE_TIME).set_trans(Tween.TRANS_SINE)
