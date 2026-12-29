class_name EffectList
extends HBoxContainer
## The elements working on this player right now: what, what it means, and for how much longer.

const CHIP_WIDTH: float = 196.0


class Chip:
	var panel: PanelContainer
	var bar: ProgressBar


var _chips: Dictionary[int, Chip] = {}


func _ready() -> void:
	for flag: int in StatusEffects.NAMES:
		_chips[flag] = _create_chip(flag)


func show_player(player: Player) -> void:
	for flag: int in _chips:
		var chip: Chip = _chips[flag]
		chip.panel.visible = player.alive and player.has_status(flag)
		if chip.panel.visible:
			chip.bar.value = player.get_effect_progress(flag)


func _create_chip(flag: int) -> Chip:
	var chip: Chip = Chip.new()
	var color: Color = StatusEffects.COLORS[flag]
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.08, 0.09, 0.82)
	style.border_color = color
	style.border_width_left = 4
	style.set_content_margin_all(8.0)
	style.content_margin_left = 14.0
	chip.panel = PanelContainer.new()
	chip.panel.custom_minimum_size.x = CHIP_WIDTH
	chip.panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.panel.visible = false
	chip.panel.add_theme_stylebox_override("panel", style)
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 2)
	column.add_child(_create_label(StatusEffects.NAMES[flag].to_upper(), 20, color, &"TitleLabel"))
	column.add_child(_create_label(StatusEffects.DESCRIPTIONS[flag], 14, Color("f4ead5"), &""))
	chip.bar = ProgressBar.new()
	chip.bar.max_value = 1.0
	chip.bar.show_percentage = false
	chip.bar.custom_minimum_size.y = 4.0
	chip.bar.modulate = color
	column.add_child(chip.bar)
	chip.panel.add_child(column)
	add_child(chip.panel)
	return chip


static func _create_label(text: String, font_size: int, color: Color, variation: StringName) -> Label:
	var label: Label = Label.new()
	label.text = text
	label.theme_type_variation = variation
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label
