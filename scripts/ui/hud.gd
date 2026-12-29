class_name Hud
extends CanvasLayer

const FEED_TIME: float = 5.0
const MAX_FEED_LINES: int = 5
const PIP_DONE: Color = Color("e8743b")
const PIP_CURRENT: Color = Color("f4ead5")
const PIP_AHEAD: Color = Color(0.1, 0.1, 0.11, 0.6)
const LOW_HEALTH: float = 35.0
const HEALTHY_COLOR: Color = Color("f4ead5")
const HURT_COLOR: Color = Color("e5383b")

var _player: Player
var _damage_flash: float = 0.0
var _banner_tween: Tween
var _popup_tween: Tween
var _ammo_tween: Tween

@onready var _reticle: Reticle = %Reticle
@onready var _scope: ColorRect = %Scope
@onready var _vignette: ColorRect = %Vignette
@onready var _weapon_name: Label = %WeaponName
@onready var _prompt_text: Label = %PromptText
@onready var _ammo: Label = %Ammo
@onready var _magazine: Label = %Magazine
@onready var _health: Label = %Health
@onready var _health_bar: ProgressBar = %HealthBar
@onready var _tier: Label = %Tier
@onready var _pips: HBoxContainer = %Pips
@onready var _next_weapon: Label = %NextWeapon
@onready var _scoreboard: Label = %Scoreboard
@onready var _kill_feed: VBoxContainer = %KillFeed
@onready var _banner: Label = %Banner
@onready var _sub_banner: Label = %SubBanner
@onready var _popup: Label = %Popup
@onready var _pause_panel: Control = %PausePanel


func _ready() -> void:
	_pause_panel.visible = false
	_popup.modulate.a = 0.0
	_show_banner("Waiting for players", "")
	for index: int in WeaponMaster.weapon_ladder.size():
		var pip: ColorRect = ColorRect.new()
		pip.custom_minimum_size = Vector2(24, 6)
		pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_pips.add_child(pip)
	(%ResumeButton as Button).pressed.connect(_set_paused.bind(false))
	(%LeaveButton as Button).pressed.connect(NetworkManager.leave_game)
	WeaponMaster.phase_changed.connect(_on_phase_changed)
	WeaponMaster.countdown_started.connect(_on_countdown_started)
	WeaponMaster.tier_changed.connect(_on_tier_changed)
	WeaponMaster.kill_announced.connect(_on_kill_announced)
	WeaponMaster.match_won.connect(_on_match_won)
	NetworkManager.roster_changed.connect(_refresh_tiers)
	_refresh_tiers()
	if WeaponMaster.phase == WeaponMaster.Phase.PLAYING:
		_show_banner("", "")


func bind_player(player: Player) -> void:
	_player = player
	_reticle.player = player
	_player.health_changed.connect(_show_health)
	_player.ammo_changed.connect(_show_ammo)
	_player.reload_started.connect(_reticle.show_reload)
	_player.weapon_changed.connect(_show_weapon)
	_player.life_changed.connect(_on_life_changed)
	_player.hit_confirmed.connect(_on_hit_confirmed)
	_player.damage_taken.connect(_on_damage_taken)
	_player.controls_enabled = not _pause_panel.visible
	_show_health(player.health)
	_show_weapon(player.weapon)
	_show_ammo(player.predicted_weapon.ammo, player.weapon.magazine_size)


func _process(delta: float) -> void:
	if _player == null:
		return
	_scope.visible = _player.alive and _player.weapon.is_scoped() and _player.is_aiming()
	_damage_flash = move_toward(_damage_flash, 0.0, delta * 1.6)
	var low_health: float = clampf(1.0 - _player.health / LOW_HEALTH, 0.0, 1.0) * (0.45 + 0.12 * sin(Time.get_ticks_msec() * 0.006))
	(_vignette.material as ShaderMaterial).set_shader_parameter("strength", maxf(_damage_flash, low_health))


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_mouse"):
		_set_paused(not _pause_panel.visible)
		get_viewport().set_input_as_handled()


func _set_paused(paused: bool) -> void:
	_pause_panel.visible = paused
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if paused else Input.MOUSE_MODE_CAPTURED
	if _player != null:
		_player.controls_enabled = not paused


func _show_health(health: float) -> void:
	_health.text = str(ceili(health))
	_health_bar.value = health
	var color: Color = HURT_COLOR if health <= LOW_HEALTH else HEALTHY_COLOR
	_health.add_theme_color_override("font_color", color)
	_health_bar.modulate = color


func _show_ammo(ammo: int, magazine_size: int) -> void:
	_ammo.text = str(ammo)
	_magazine.text = "/ %d" % magazine_size
	_ammo.add_theme_color_override("font_color", HURT_COLOR if ammo <= magazine_size / 4 else HEALTHY_COLOR)
	if ammo < magazine_size:
		_reticle.bloom()
		_ammo_tween = _punch(_ammo, _ammo_tween, 1.12, 0.1)


func _show_weapon(weapon: WeaponData) -> void:
	_weapon_name.text = weapon.display_name
	_prompt_text.text = "“%s”" % weapon.prompt_text
	_reticle.cancel_reload()


func _on_life_changed(alive: bool) -> void:
	_reticle.cancel_reload()
	if WeaponMaster.phase != WeaponMaster.Phase.PLAYING:
		return
	if alive:
		_show_banner("", "")
	else:
		_show_banner("You died", "Respawning")


func _on_hit_confirmed(lethal: bool) -> void:
	_reticle.show_hit(lethal)
	Sfx.play_interface(&"kill" if lethal else &"hit")


func _on_damage_taken(source: Vector3, amount: float) -> void:
	_reticle.show_damage(source)
	_damage_flash = clampf(_damage_flash + amount / 60.0, 0.35, 0.9)


func _on_phase_changed() -> void:
	if WeaponMaster.phase == WeaponMaster.Phase.PLAYING:
		_show_banner("Go", "")
		Sfx.play_interface(&"countdown_go")
		_banner_tween.tween_interval(0.5)
		_banner_tween.tween_property(_banner, "modulate:a", 0.0, 0.25)


func _on_countdown_started(seconds: float) -> void:
	var tween: Tween = create_tween()
	for number: int in range(roundi(seconds), 0, -1):
		tween.tween_callback(_show_banner.bind(str(number), "Win with a kill from the last weapon"))
		tween.tween_callback(Sfx.play_interface.bind(&"countdown"))
		tween.tween_interval(1.0)


func _on_tier_changed(peer_id: int, tier: int, previous_tier: int) -> void:
	_refresh_tiers()
	if peer_id != multiplayer.get_unique_id() or tier == previous_tier:
		return
	var weapon_name: String = WeaponMaster.weapon_ladder[tier].display_name
	_popup.text = weapon_name if tier > previous_tier else "Knifed down to\n%s" % weapon_name
	_popup.add_theme_color_override("font_color", PIP_DONE if tier > previous_tier else HURT_COLOR)
	_popup.modulate.a = 1.0
	_popup_tween = _punch(_popup, _popup_tween, 1.45, 0.28)
	_popup_tween.tween_interval(1.0)
	_popup_tween.tween_property(_popup, "modulate:a", 0.0, 0.35)


func _refresh_tiers() -> void:
	var ladder: Array[WeaponData] = WeaponMaster.weapon_ladder
	var tiers: Dictionary[int, int] = WeaponMaster.player_tiers
	var own_id: int = multiplayer.get_unique_id()
	var own_tier: int = tiers.get(own_id, 0)
	_tier.text = "%d / %d" % [own_tier + 1, ladder.size()]
	for index: int in _pips.get_child_count():
		var color: Color = PIP_CURRENT if index == own_tier else PIP_AHEAD
		(_pips.get_child(index) as ColorRect).color = PIP_DONE if index < own_tier else color
	if own_tier + 1 < ladder.size():
		_next_weapon.text = "Next: %s" % ladder[own_tier + 1].display_name
	else:
		_next_weapon.text = "Last weapon. One kill wins."
	var ranking: Array[int] = tiers.keys()
	ranking.sort_custom(func(a: int, b: int) -> bool: return tiers[a] > tiers[b])
	var lines: Array[String] = []
	for peer_id: int in ranking:
		lines.append("%2d   %s%s" % [tiers[peer_id] + 1, NetworkManager.get_player_name(peer_id), "  (you)" if peer_id == own_id else ""])
	_scoreboard.text = "\n".join(lines)


func _on_kill_announced(killer_id: int, victim_id: int, weapon_name: String) -> void:
	var own_id: int = multiplayer.get_unique_id()
	var killer: String = NetworkManager.get_player_name(killer_id)
	var victim: String = NetworkManager.get_player_name(victim_id)
	var line: Label = Label.new()
	line.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	line.theme_type_variation = &"HudLabel"
	line.text = "%s fell" % victim if killer_id == 0 else "%s  [%s]  %s" % [killer, weapon_name, victim]
	if own_id in [killer_id, victim_id]:
		line.add_theme_color_override("font_color", PIP_DONE)
	_kill_feed.add_child(line)
	if _kill_feed.get_child_count() > MAX_FEED_LINES:
		_kill_feed.get_child(0).free()
	var tween: Tween = line.create_tween()
	tween.tween_interval(FEED_TIME)
	tween.tween_property(line, "modulate:a", 0.0, 0.4)
	tween.tween_callback(line.queue_free)
	if victim_id == own_id and killer_id != 0:
		_show_banner("%s got you" % killer, "with %s" % weapon_name)


func _on_match_won(winner_id: int) -> void:
	var is_winner: bool = winner_id == multiplayer.get_unique_id()
	_show_banner("You win" if is_winner else "%s wins" % NetworkManager.get_player_name(winner_id), "Back to the armory in a moment")


func _show_banner(text: String, sub_text: String) -> void:
	_banner.text = text
	_sub_banner.text = sub_text
	_banner.modulate.a = 1.0
	_banner_tween = _punch(_banner, _banner_tween, 1.35, 0.22)


## Scales a label up and lets it settle. Returns the running tween so callers can add to it.
func _punch(label: Label, running: Tween, from_scale: float, duration: float) -> Tween:
	if running != null:
		running.kill()
	label.pivot_offset = label.size * 0.5
	label.scale = Vector2.ONE * from_scale
	var tween: Tween = create_tween()
	tween.tween_property(label, "scale", Vector2.ONE, duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	return tween
