class_name WeaponIntro
extends CenterContainer
## Introduces weapons while everybody waits for the round: all of them at the start of a match, and
## the next one before each round. The pictures are taken once, while the arena loads.

const WEAPON_VIEW: PackedScene = preload("res://scenes/game/weapon_view.tscn")
const PICTURE_SIZE: Vector2i = Vector2i(480, 270)
const SHOWN_LENGTH: float = 1.75
const COLUMNS: int = 5
const TEXT_COLOR: Color = Color("f4ead5")
const NOTE_COLOR: Color = Color("b8b3a6")
const FLAVOR_COLOR: Color = Color("f0605a")

var _pictures: Dictionary[WeaponData, SubViewport] = {}
var _tween: Tween


func _ready() -> void:
	for weapon: WeaponData in WeaponMaster.weapon_ladder:
		_take_picture(weapon)


func get_picture(weapon: WeaponData) -> Texture2D:
	return _pictures[weapon].get_texture() if _pictures.has(weapon) else null


## One card after the other, `pause` seconds apart.
func show_lineup(weapons: Array[WeaponData], pause: float) -> void:
	clear()
	var column: VBoxContainer = _add_column(self)
	var heading: Label = _add_label(column, "The weapons of this match", 30, TEXT_COLOR)
	heading.theme_type_variation = &"HudLabel"
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var grid: GridContainer = GridContainer.new()
	grid.columns = COLUMNS
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	column.add_child(grid)
	_tween = create_tween()
	for weapon: WeaponData in weapons:
		var card: PanelContainer = _create_card(grid, weapon, 12.0)
		var lines: VBoxContainer = _add_column(card)
		_add_picture(lines, weapon, Vector2(196, 110))
		_add_label(lines, weapon.display_name, 17, WeaponData.RARITY_COLORS[weapon.get_rarity()])
		var abilities: Array[String] = weapon.describe()
		_add_label(lines, abilities[0] if not abilities.is_empty() else "%d damage" % roundi(weapon.damage * weapon.pellets), 13, TEXT_COLOR)
		_add_label(lines, "by %s" % weapon.maker, 13, NOTE_COLOR)
		card.modulate.a = 0.0
		_tween.tween_callback(Sfx.play_interface.bind(&"ui_hover"))
		_tween.tween_property(card, "modulate:a", 1.0, pause)


## `title` says whose it is.
func show_weapon(weapon: WeaponData, title: String) -> void:
	clear()
	var card: PanelContainer = _create_card(self, weapon, 22.0)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 26)
	card.add_child(row)
	_add_picture(row, weapon, Vector2(400, 225))
	var lines: VBoxContainer = _add_column(row)
	lines.custom_minimum_size.x = 420.0
	lines.alignment = BoxContainer.ALIGNMENT_CENTER
	_add_label(lines, title, 16, NOTE_COLOR)
	var heading: Label = _add_label(lines, weapon.display_name, 32, WeaponData.RARITY_COLORS[weapon.get_rarity()])
	heading.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_add_label(lines, "by %s" % weapon.maker, 16, NOTE_COLOR)
	for ability: String in weapon.describe():
		_add_label(lines, ability, 20, TEXT_COLOR)
	_add_label(lines, weapon.get_summary(), 15, NOTE_COLOR)
	if not weapon.flavor_text.is_empty():
		_add_label(lines, weapon.flavor_text, 15, FLAVOR_COLOR)
	card.modulate.a = 0.0
	_tween = create_tween()
	_tween.tween_property(card, "modulate:a", 1.0, 0.15)


func clear() -> void:
	if _tween != null:
		_tween.kill()
	for child: Node in get_children():
		if child is not SubViewport:
			child.queue_free()


func _take_picture(weapon: WeaponData) -> void:
	var viewport: SubViewport = SubViewport.new()
	viewport.size = PICTURE_SIZE
	viewport.own_world_3d = true
	viewport.transparent_bg = true
	viewport.msaa_3d = Viewport.MSAA_4X
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(viewport)
	var environment: WorldEnvironment = WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color.TRANSPARENT
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color("aeb7bd")
	environment.environment.ambient_light_energy = 0.7
	viewport.add_child(environment)
	var light: DirectionalLight3D = DirectionalLight3D.new()
	light.rotation = Vector3(-0.7, -0.6, 0.0)
	light.light_energy = 1.1
	viewport.add_child(light)
	var camera: Camera3D = Camera3D.new()
	camera.fov = 42.0
	camera.position = Vector3(0.0, 0.25, 1.5)
	camera.rotation.x = -0.16
	viewport.add_child(camera)
	var stand: Node3D = Node3D.new()
	# A little more than a quarter turn shows the gun from the side.
	stand.rotation.y = PI * 0.5 + 0.3
	viewport.add_child(stand)
	var view: WeaponView = WEAPON_VIEW.instantiate()
	stand.add_child(view)
	view.configure(weapon, false)
	view.fit(SHOWN_LENGTH)
	_pictures[weapon] = viewport


func _create_card(parent: Node, weapon: WeaponData, margin: float) -> PanelContainer:
	var card: PanelContainer = PanelContainer.new()
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.1, 0.105, 0.11, 0.9)
	style.border_color = WeaponData.RARITY_COLORS[weapon.get_rarity()]
	style.border_width_top = 4
	style.set_corner_radius_all(4)
	style.set_content_margin_all(margin)
	card.add_theme_stylebox_override("panel", style)
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(card)
	return card


func _add_picture(parent: Node, weapon: WeaponData, size_: Vector2) -> void:
	var picture: TextureRect = TextureRect.new()
	picture.texture = get_picture(weapon)
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	picture.custom_minimum_size = size_
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(picture)


static func _add_column(parent: Node) -> VBoxContainer:
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(column)
	return column


static func _add_label(parent: Node, text: String, font_size: int, color: Color) -> Label:
	var label: Label = Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	parent.add_child(label)
	return label
