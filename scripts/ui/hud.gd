class_name Hud
extends CanvasLayer

const FEED_TIME: float = 5.0
const MAX_FEED_LINES: int = 5
## Lines about duels to come.
const MAX_UPCOMING: int = 3
const PIP_DONE: Color = Color("e8743b")
const PIP_CURRENT: Color = Color("f4ead5")
const PIP_AHEAD: Color = Color(0.1, 0.1, 0.11, 0.6)
## Share of full health.
const LOW_HEALTH: float = 0.33
const BLOOD: Color = Color(0.72, 0.09, 0.09)
const HEALTHY_COLOR: Color = Color("f4ead5")
const HURT_COLOR: Color = Color("e5383b")
## By WeaponMaster.Mode.
const DEATH_TEXTS: Array[String] = ["Respawning", "Back next round", "Join the crowd and grab a tomato", "Back next round"]
const OUTSIDE_TEXT: String = "OUTSIDE THE CIRCLE"
const CARD_TIME: float = 4.5
## The bracket shares the screen with the banner, or with the stats.
const BRACKET_HEIGHT: float = 390.0
const BRACKET_HEIGHT_WITH_STATS: float = 285.0
## Seconds the result of a duel is alone on the screen before the bracket appears.
const RESULT_TIME: float = 1.5
const QUIP_PAUSE: Vector2 = Vector2(9.0, 18.0)

var _player: Player
var _circle: DeathCircle
var _damage_flash: float = 0.0
var _banner_tween: Tween
var _popup_tween: Tween
var _ammo_tween: Tween
var _headshot_tween: Tween
var _card_tween: Tween
var _quip_tween: Tween
var _next_quip_in: float = 0.0
var _status_color: Color = Color.TRANSPARENT
## Team Deathmatch and tournament: seconds left in the round, or negative when this player did not see it start.
var _round_left: float = -1.0
## In MatchClock time, or 0 while no round is about to start.
var _round_starts_at: float = 0.0
var _shown_number: int = 0
## In MatchClock time, or 0 unless the bracket is being shown before the first duel.
var _draw_ends_at: float = 0.0
## Seconds until the bracket appears after a duel. Negative if it does not.
var _bracket_in: float = -1.0
var _next_round_refresh: float = 0.0

@onready var _reticle: Reticle = %Reticle
@onready var _scope: ColorRect = %Scope
@onready var _vignette: ColorRect = %Vignette
@onready var _weapon_name: Label = %WeaponName
@onready var _prompt_text: Label = %PromptText
@onready var _ammo: Label = %Ammo
@onready var _magazine: Label = %Magazine
@onready var _health: Label = %Health
@onready var _health_bar: ProgressBar = %HealthBar
@onready var _health_box: Control = %HealthBox
@onready var _team_name: Label = %TeamName
@onready var _tier: Label = %Tier
@onready var _pips: HBoxContainer = %Pips
@onready var _next_weapon: Label = %NextWeapon
@onready var _scoreboard: Label = %Scoreboard
@onready var _kill_feed: VBoxContainer = %KillFeed
@onready var _banner: Label = %Banner
@onready var _sub_banner: Label = %SubBanner
@onready var _popup: Label = %Popup
@onready var _headshot: Label = %Headshot
@onready var _status: Label = %Status
@onready var _effects: EffectList = %Effects
@onready var _quip: Label = %Quip
@onready var _slot_hint: Label = %SlotHint
@onready var _grenade_hint: Label = %GrenadeHint
@onready var _ammo_row: Control = %AmmoRow
@onready var _card: Control = %Card
@onready var _intro: WeaponIntro = %Intro
@onready var _stats: StatsTable = %Stats
@onready var _overview: Control = %Overview
@onready var _bracket: Control = %Bracket
@onready var _bracket_view: BracketView = %BracketView
@onready var _spectated_weapon: TextureRect = %SpectatedWeapon
@onready var _card_rarity: Label = %CardRarity
@onready var _card_name: Label = %CardName
@onready var _card_stats: Label = %CardStats
@onready var _card_drawbacks: Label = %CardDrawbacks
@onready var _card_abilities: Label = %CardAbilities
@onready var _card_flavor: Label = %CardFlavor
@onready var _watching: Label = %Watching
@onready var _score_row: Control = %ScoreRow
@onready var _scores: Array[Label] = [%FirstScore, %SecondScore]
@onready var _clock: Label = %ScoreClock
@onready var _splats: SplatOverlay = %Splats
@onready var _stamina: ProgressBar = %Stamina
@onready var _weapon_box: Control = %WeaponBox
@onready var _pause_panel: Control = %PausePanel


func _ready() -> void:
	_pause_panel.visible = false
	for hidden: CanvasItem in [_popup, _headshot, _quip, _card]:
		hidden.modulate.a = 0.0
	_status.text = OUTSIDE_TEXT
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
	WeaponMaster.waiting_changed.connect(_on_waiting_changed)
	WeaponMaster.tier_changed.connect(_on_tier_changed)
	WeaponMaster.kill_announced.connect(_on_kill_announced)
	WeaponMaster.match_won.connect(_on_match_won)
	NetworkManager.roster_changed.connect(_refresh_tiers)
	WeaponMaster.teams.changed.connect(_refresh_tiers)
	WeaponMaster.teams.round_won.connect(_on_round_won)
	WeaponMaster.teams.match_won.connect(_on_team_won)
	WeaponMaster.tournament.changed.connect(_refresh_tiers)
	WeaponMaster.tournament.duel_ended.connect(_on_duel_ended)
	WeaponMaster.tournament.finished.connect(_on_tournament_finished)
	var has_rounds: bool = WeaponMaster.mode != WeaponMaster.Mode.WEAPON_MASTER
	_score_row.visible = has_rounds
	_tier.visible = not has_rounds
	_pips.visible = not has_rounds
	_team_name.visible = WeaponMaster.teams.is_active
	if WeaponMaster.teams.is_active:
		for team: int in _scores.size():
			_scores[team].add_theme_color_override("font_color", TeamMatch.COLORS[team].lightened(0.2))
	_refresh_tiers()
	if WeaponMaster.phase == WeaponMaster.Phase.PLAYING:
		_show_banner("", "")


func bind_spectator(spectator: SpectatorCamera) -> void:
	spectator.target_changed.connect(func(player_name: String) -> void:
		_show_banner("", "")
		_watching.text = "Watching %s. Click for the next player." % player_name)


func bind_circle(circle: DeathCircle) -> void:
	_circle = circle
	circle.warned.connect(_announce.bind("The circle is coming", "Get to the middle of the map"))
	circle.started.connect(_announce.bind("Sudden death", "Stay inside the circle"))


func _announce(text: String, sub_text: String) -> void:
	# Whoever is out has other things to read.
	if _player == null or not _player.alive:
		return
	_show_banner(text, sub_text)
	Sfx.play_interface(&"countdown_go")
	_banner_tween.tween_interval(2.2)
	_banner_tween.tween_callback(func() -> void: _show_banner("", ""))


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
	_player.effect_confirmed.connect(_reticle.show_effect)
	_player.charge_changed.connect(_reticle.show_charge)
	_player.grenades_changed.connect(_show_grenades)
	_player.splattered.connect(_splats.add_splat)
	_player.controls_enabled = not _pause_panel.visible
	_show_health(player.health)
	_show_weapon(player.weapon)
	_show_ammo(player.predicted_weapon.ammo, player.weapon.magazine_size)
	_show_grenades(player.grenades_left, player.grenade_kind)
	if not player.is_spectating() and WeaponMaster.phase == WeaponMaster.Phase.PLAYING:
		_show_card(player.weapon)


func _show_grenades(count: int, kind: int) -> void:
	_grenade_hint.visible = count > 0 and not _player.is_spectating()
	_grenade_hint.text = "G: %s%s" % [Grenades.KINDS[kind]["name"], " x%d" % count if count > 1 else ""]
	_grenade_hint.add_theme_color_override("font_color", Grenades.KINDS[kind]["color"])


func _process(delta: float) -> void:
	_update_countdown()
	_update_overview(delta)
	if WeaponMaster.mode != WeaponMaster.Mode.WEAPON_MASTER:
		_update_round(delta)
	# The player leaves a moment before the arena does.
	if not is_instance_valid(_player) or not _player.is_inside_tree():
		return
	_stamina.value = _player.stamina
	_stamina.modulate.a = move_toward(_stamina.modulate.a, 0.0 if _player.stamina >= 1.0 else 1.0, delta * 4.0)
	_show_status(_player.status_flags)
	_effects.show_player(_player)
	_scope.visible = _player.alive and _player.weapon.is_scoped() and _player.is_aiming()
	_damage_flash = move_toward(_damage_flash, 0.0, delta * 1.6)
	var low_health: float = clampf(1.0 - _player.health / (WeaponMaster.rules.health * LOW_HEALTH), 0.0, 1.0) * (0.45 + 0.12 * sin(Time.get_ticks_msec() * 0.006))
	var danger: float = maxf(_damage_flash, low_health)
	var vignette: ShaderMaterial = _vignette.material
	vignette.set_shader_parameter("strength", maxf(danger, _status_color.a * 0.55))
	vignette.set_shader_parameter("tint", BLOOD.lerp(_status_color, _status_color.a) if danger < 0.6 else BLOOD)
	if _player.alive and _player.weapon.quirk == "talks":
		_next_quip_in -= delta
		if _next_quip_in <= 0.0:
			_say_quip()


## Stats and bracket: on demand, and by themselves when there is time to read them.
func _update_overview(delta: float) -> void:
	var is_tournament: bool = WeaponMaster.tournament.is_active and not WeaponMaster.tournament.is_single
	var is_ended: bool = WeaponMaster.phase == WeaponMaster.Phase.ENDED
	var is_asked_for: bool = Input.is_action_pressed("show_stats")
	if _bracket_in > 0.0:
		_bracket_in = maxf(_bracket_in - delta, 0.0)
	var is_due: bool = is_ended or _bracket_in == 0.0 or _draw_ends_at > 0.0
	_overview.visible = not _pause_panel.visible
	_stats.visible = is_asked_for or (is_ended and not is_tournament)
	_bracket.visible = is_tournament and (is_asked_for or is_due)
	# Both together need the whole screen, one alone leaves room for the banner.
	var is_full: bool = _stats.visible and _bracket.visible
	_overview.set_anchor(SIDE_TOP, 0.0 if is_full else 0.36, true)
	_bracket_view.max_height = BRACKET_HEIGHT_WITH_STATS if is_full else BRACKET_HEIGHT
	_banner.visible = not is_full
	_sub_banner.visible = not is_full
	_intro.visible = not (_overview.visible and _bracket.visible)
	_watching.visible = not _bracket.visible
	_scoreboard.visible = not _bracket.visible
	_card.visible = not _stats.visible and not _bracket.visible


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
	_health_bar.max_value = WeaponMaster.rules.health
	_health_bar.value = health
	var color: Color = HURT_COLOR if health <= WeaponMaster.rules.health * LOW_HEALTH else HEALTHY_COLOR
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
	var is_watching: bool = _player.is_spectating()
	_spectated_weapon.visible = is_watching
	_spectated_weapon.texture = _intro.get_picture(weapon) if is_watching else null
	_weapon_name.text = weapon.display_name
	if weapon.is_scoped():
		(_scope.material as ShaderMaterial).set_shader_parameter("view", WeaponSight.SIGHTS[weapon.sight]["view"])
	_weapon_name.add_theme_color_override("font_color", WeaponData.RARITY_COLORS[weapon.get_rarity()])
	_prompt_text.text = "by %s  ·  “%s”" % [weapon.maker, weapon.prompt_text]
	_ammo_row.visible = not weapon.is_melee() and not is_watching
	var is_swapped: bool = _player.slot == Player.Slot.MELEE
	var ladder_weapon: WeaponData = WeaponMaster.weapon_ladder[WeaponMaster.player_tiers.get(_player.peer_id, 0)]
	_slot_hint.visible = not ladder_weapon.is_melee() and not is_watching
	_slot_hint.text = "V: %s" % (ladder_weapon if is_swapped else WeaponMaster.get_melee_weapon(_player.peer_id)).display_name
	_reticle.cancel_reload()
	_quip.modulate.a = 0.0
	_next_quip_in = 0.6


## Introduces a weapon: what it is, what it does, what it costs and what it thinks of itself.
func _show_card(weapon: WeaponData, duration: float = CARD_TIME) -> void:
	var color: Color = WeaponData.RARITY_COLORS[weapon.get_rarity()]
	_card_rarity.text = "%s, made by %s" % [WeaponData.RARITIES[weapon.get_rarity()], weapon.maker]
	_card_rarity.add_theme_color_override("font_color", color)
	_card_name.text = weapon.display_name
	_card_name.add_theme_color_override("font_color", color)
	_card_stats.text = weapon.get_summary()
	_card_drawbacks.text = "\n".join(weapon.get_drawbacks())
	_card_drawbacks.visible = not _card_drawbacks.text.is_empty()
	_card_abilities.text = "\n".join(weapon.describe())
	_card_abilities.visible = not _card_abilities.text.is_empty()
	_card_flavor.text = weapon.flavor_text
	_card_flavor.visible = not weapon.flavor_text.is_empty()
	if _card_tween != null:
		_card_tween.kill()
	_card.modulate.a = 0.0
	_card_tween = create_tween()
	_card_tween.tween_property(_card, "modulate:a", 1.0, 0.15)
	_card_tween.tween_interval(duration)
	_card_tween.tween_property(_card, "modulate:a", 0.0, 0.4)


## The screen takes the colour of the worst effect; EffectList spells out all of them.
func _show_status(flags: int) -> void:
	var worst: int = StatusEffects.get_worst(flags) if _player.alive else 0
	var is_outside: bool = _player.alive and _circle.is_outside(_player.global_position)
	_status.visible = is_outside
	if worst != 0:
		_status_color = StatusEffects.COLORS[worst]
	else:
		_status_color = HURT_COLOR if is_outside else Color.TRANSPARENT


func _say_quip() -> void:
	_next_quip_in = randf_range(QUIP_PAUSE.x, QUIP_PAUSE.y)
	if _player.weapon.quips.is_empty():
		return
	_quip.text = "“%s”" % _player.weapon.quips[randi() % _player.weapon.quips.size()]
	_quip.modulate.a = 1.0
	_quip_tween = _punch(_quip, _quip_tween, 1.15, 0.15)
	_quip_tween.tween_interval(2.6)
	_quip_tween.tween_property(_quip, "modulate:a", 0.0, 0.3)
	Sfx.play_interface(&"talk")


func _on_life_changed(alive: bool) -> void:
	_watching.text = ""
	_reticle.cancel_reload()
	if WeaponMaster.phase != WeaponMaster.Phase.PLAYING:
		return
	if alive:
		_show_banner("", "")
	else:
		_show_banner("You died", DEATH_TEXTS[WeaponMaster.mode])
		_splats.clear()


func _on_hit_confirmed(lethal: bool, is_headshot: bool, amount: float, point: Vector3, element: String, is_friendly: bool) -> void:
	if is_friendly:
		_warn_about_teammate(lethal)
	_reticle.show_hit(lethal, is_headshot)
	_reticle.show_amount(amount, point, is_headshot, WeaponData.ELEMENT_COLORS[element])
	Sfx.play_interface(&"kill" if lethal else &"hit")
	if is_headshot:
		Sfx.play_interface(&"headshot")
		_headshot.text = "HEADSHOT!" if lethal else "HEADSHOT"
		_headshot.modulate.a = 1.0
		_headshot_tween = _punch(_headshot, _headshot_tween, 2.0 if lethal else 1.4, 0.2)
		_headshot_tween.tween_interval(0.7 if lethal else 0.25)
		_headshot_tween.tween_property(_headshot, "modulate:a", 0.0, 0.2)
	if lethal and _player.weapon.quirk == "talks":
		_next_quip_in = minf(_next_quip_in, 0.4)


func _warn_about_teammate(lethal: bool) -> void:
	_popup.text = "You killed a teammate" if lethal else "That is a teammate"
	_popup.add_theme_color_override("font_color", HURT_COLOR)
	_popup.modulate.a = 1.0
	_popup_tween = _punch(_popup, _popup_tween, 1.1, 0.1)
	_popup_tween.tween_interval(0.7)
	_popup_tween.tween_property(_popup, "modulate:a", 0.0, 0.2)


func _on_damage_taken(source: Vector3, amount: float) -> void:
	_reticle.show_damage(source)
	_damage_flash = clampf(_damage_flash + amount / 60.0, 0.35, 0.9)


func _on_phase_changed() -> void:
	if WeaponMaster.phase == WeaponMaster.Phase.PLAYING:
		_round_starts_at = 0.0
		_draw_ends_at = 0.0
		_intro.clear()
		_show_gear(true)
		# A last look, out of the way.
		if _player != null and not _player.is_spectating():
			_show_card(_player.weapon, 2.5)
		_round_left = Tournament.DUEL_TIME if WeaponMaster.tournament.is_active else TeamMatch.ROUND_TIME
		_show_banner("Go", "")
		Sfx.play_interface(&"countdown_go")
		_banner_tween.tween_interval(0.5)
		_banner_tween.tween_property(_banner, "modulate:a", 0.0, 0.25)


func _on_countdown_started(starts_at: float, intro_time: float) -> void:
	_round_starts_at = starts_at
	_shown_number = 0
	_draw_ends_at = 0.0
	_bracket_in = -1.0
	_card.modulate.a = 0.0
	_watching.text = ""
	_show_gear(false)
	_show_banner("", "")
	var is_lineup: bool = intro_time > 0.0 and not WeaponMaster.tournament.is_active and (not WeaponMaster.teams.is_active or WeaponMaster.teams.round_index == 0)
	if WeaponMaster.tournament.is_active and intro_time > WeaponMaster.ROUND_INTRO_TIME:
		_draw_ends_at = starts_at - WeaponMaster.COUNTDOWN_TIME - WeaponMaster.ROUND_INTRO_TIME
		_show_banner("1v1 Tournament", _describe_duel())
	elif is_lineup:
		_intro.show_lineup(WeaponMaster.weapon_ladder, WeaponMaster.LINEUP_TIME_EACH)
	else:
		_introduce_weapon()


## Health and ammo make room for the introduction.
func _show_gear(is_shown: bool) -> void:
	_weapon_box.modulate.a = float(is_shown)
	_health_box.modulate.a = float(is_shown)
	_team_name.modulate.a = float(is_shown)


func _introduce_weapon() -> void:
	if _player == null:
		return
	var title: String = "Your first weapon"
	if WeaponMaster.teams.is_active:
		title = "Your weapon in round %d" % (WeaponMaster.teams.round_index + 1)
	elif WeaponMaster.tournament.is_active:
		title = "Both fight with"
	_intro.show_weapon(_player.weapon, title)


## Counts down on the shared clock, so every screen shows the same number.
func _update_countdown() -> void:
	if _round_starts_at == 0.0:
		return
	if _draw_ends_at > 0.0 and WeaponMaster.clock.get_time() >= _draw_ends_at:
		_draw_ends_at = 0.0
		_show_banner("", "")
		_introduce_weapon()
	var number: int = ceili(_round_starts_at - WeaponMaster.clock.get_time())
	if number == _shown_number or number > WeaponMaster.COUNTDOWN_TIME or number <= 0:
		return
	if _shown_number == 0:
		_introduce_weapon()
	_shown_number = number
	_show_banner(str(number), _describe_goal())
	Sfx.play_interface(&"countdown")


func _describe_goal() -> String:
	if WeaponMaster.teams.is_active:
		return "Round %d. You are in team %s. You have one life." % [WeaponMaster.teams.round_index + 1, TeamMatch.NAMES[maxi(WeaponMaster.teams.get_team(multiplayer.get_unique_id()), 0)]]
	if WeaponMaster.tournament.is_active:
		return _describe_duel()
	return "Win with a kill from the last weapon"


func _on_waiting_changed(names: PackedStringArray) -> void:
	if _round_starts_at == 0.0:
		_show_banner("Waiting for players", ", ".join(names))


func _on_tier_changed(peer_id: int, tier: int, previous_tier: int) -> void:
	_refresh_tiers()
	if peer_id != multiplayer.get_unique_id() or tier == previous_tier:
		return
	var weapon: WeaponData = WeaponMaster.weapon_ladder[tier]
	# Between rounds the introduction takes care of it.
	if WeaponMaster.phase != WeaponMaster.Phase.PLAYING or (_player != null and _player.is_spectating()):
		return
	_show_card(weapon)
	if WeaponMaster.mode != WeaponMaster.Mode.WEAPON_MASTER:
		return
	_popup.text = weapon.display_name if tier > previous_tier else "Beaten down to\n%s" % weapon.display_name
	_popup.add_theme_color_override("font_color", WeaponData.RARITY_COLORS[weapon.get_rarity()] if tier > previous_tier else HURT_COLOR)
	_popup.modulate.a = 1.0
	_popup_tween = _punch(_popup, _popup_tween, 1.45, 0.28)
	_popup_tween.tween_interval(1.0)
	_popup_tween.tween_property(_popup, "modulate:a", 0.0, 0.35)


func _refresh_tiers() -> void:
	# The teams are shuffled while the arena is being unloaded.
	if not is_inside_tree():
		return
	if WeaponMaster.teams.is_active:
		_refresh_teams()
		return
	if WeaponMaster.tournament.is_active:
		_refresh_tournament()
		return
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
		_next_weapon.text = "Last weapon. One melee kill wins."
	var ranking: Array[int] = tiers.keys()
	ranking.sort_custom(func(a: int, b: int) -> bool: return tiers[a] > tiers[b])
	var lines: Array[String] = []
	for peer_id: int in ranking:
		lines.append("%2d   %s%s" % [tiers[peer_id] + 1, NetworkManager.get_player_name(peer_id), "  (you)" if peer_id == own_id else ""])
	_scoreboard.text = "\n".join(lines)


func _update_round(delta: float) -> void:
	_next_round_refresh -= delta
	if _next_round_refresh <= 0.0:
		_next_round_refresh = 0.25
		_refresh_tiers()
	if WeaponMaster.phase != WeaponMaster.Phase.PLAYING:
		return
	_round_left = maxf(_round_left - delta, 0.0) if _round_left >= 0.0 else _round_left
	var seconds: int = ceili(_round_left)
	_clock.text = "%d:%02d" % [seconds / 60, seconds % 60] if _round_left >= 0.0 else "–"
	_clock.add_theme_color_override("font_color", HURT_COLOR if _round_left < 15.0 else HEALTHY_COLOR)


func _refresh_teams() -> void:
	var teams: TeamMatch = WeaponMaster.teams
	var own_id: int = multiplayer.get_unique_id()
	var arena: MatchArena = get_parent() as MatchArena
	var lines: Array[String] = []
	var own_team: int = teams.get_team(own_id)
	if own_team != TeamMatch.NO_TEAM:
		_team_name.text = "Team %s" % TeamMatch.NAMES[own_team]
		_team_name.add_theme_color_override("font_color", TeamMatch.COLORS[own_team].lightened(0.2))
	for team: int in TeamMatch.NAMES.size():
		_scores[team].text = str(teams.wins[team])
		lines.append(TeamMatch.NAMES[team].to_upper())
		for player: Player in arena.get_players() if arena.is_node_ready() else []:
			if teams.get_team(player.peer_id) == team:
				lines.append("   %s%s%s" % [NetworkManager.get_player_name(player.peer_id), "  (you)" if player.peer_id == own_id else "", "" if player.alive else "  out"])
	_scoreboard.text = "\n".join(lines)
	_next_weapon.text = "Round %d. First to %d wins." % [teams.round_index + 1, TeamMatch.WINS_NEEDED]


func _refresh_tournament() -> void:
	var tournament: Tournament = WeaponMaster.tournament
	if tournament.fighters.size() == 2:
		for index: int in 2:
			var fighter_name: String = WeaponMaster.tournament.get_player_name(tournament.fighters[index])
			_scores[index].text = "%s  %d" % [fighter_name, tournament.wins[index]] if index == 0 else "%d  %s" % [tournament.wins[index], fighter_name]
	var next: Tournament.Duel = tournament.get_next_duel()
	if next == null:
		_next_weapon.text = ""
	elif tournament.is_single:
		_next_weapon.text = "Round %d. First to %d." % [tournament.round_index + 1, tournament.get_wins_needed()]
	elif tournament.fighters == [next.first, next.second]:
		_next_weapon.text = "%s. First to %d." % [next.title, tournament.get_wins_needed()]
	else:
		_next_weapon.text = "Next: %s" % next.title
	_scoreboard.text = _describe_upcoming()
	if _player != null:
		_weapon_box.visible = not _player.is_spectating() or not tournament.is_over()
		_watching.text = "You are watching. Click to throw food, hold Tab for the %s." % ("stats" if tournament.is_single else "bracket") if _player.is_spectating() and not tournament.is_over() else ""


## The duels after the one in the pit, as far as both players are known, and when it is your turn.
func _describe_upcoming() -> String:
	var tournament: Tournament = WeaponMaster.tournament
	var own_id: int = multiplayer.get_unique_id()
	var lines: Array[String] = []
	var own_turn: int = -1
	var waiting: int = 0
	for duel: Tournament.Duel in tournament.duels:
		if duel.winner != Tournament.NOBODY or tournament.fighters == [duel.first, duel.second]:
			continue
		if own_turn < 0 and duel.has(own_id):
			own_turn = waiting
		waiting += 1
		if not duel.has(Tournament.NOBODY) and lines.size() < MAX_UPCOMING:
			lines.append("%s vs %s" % [tournament.get_player_name(duel.first), tournament.get_player_name(duel.second)])
	if not lines.is_empty():
		lines.push_front("UP NEXT")
	if own_turn >= 0 and own_id not in tournament.fighters:
		lines.append("You play next" if own_turn == 0 else "You play after %d more" % own_turn)
	return "\n".join(lines)


func _describe_duel() -> String:
	var tournament: Tournament = WeaponMaster.tournament
	var fighters: Array[int] = tournament.fighters
	if fighters.size() < 2:
		return ""
	var title: String = tournament.get_title()
	if tournament.is_single:
		title = "Round %d" % (tournament.round_index + 1)
	var own_id: int = multiplayer.get_unique_id()
	var text: String = "%s: %s against %s" % [title, tournament.get_player_name(fighters[0]), tournament.get_player_name(fighters[1])]
	if own_id in fighters:
		text = "%s: you against %s" % [title, tournament.get_player_name(fighters[1 - fighters.find(own_id)])]
	return text + _describe_match_point()


func _describe_match_point() -> String:
	var tournament: Tournament = WeaponMaster.tournament
	if tournament.get_wins_needed() == 1:
		return ""
	if tournament.has_match_point(0) and tournament.has_match_point(1):
		return ". This one decides it"
	for side: int in 2:
		if tournament.has_match_point(side):
			return ". Match point for %s" % tournament.get_player_name(tournament.fighters[side])
	return ""


func _on_duel_ended(winner_id: int, is_decided: bool) -> void:
	var tournament: Tournament = WeaponMaster.tournament
	if is_decided:
		_bracket_in = RESULT_TIME
		_card.modulate.a = 0.0
		_show_gear(false)
	if winner_id == Tournament.NOBODY:
		_show_banner("Draw", "They go again")
	else:
		var loser_id: int = tournament.fighters[1 - tournament.fighters.find(winner_id)]
		var text: String = "%s beats %s" if is_decided else "%s takes a round from %s"
		_show_banner(text % [tournament.get_player_name(winner_id), tournament.get_player_name(loser_id)], "%d : %d" % tournament.wins if tournament.wins.max() > 1 or not is_decided else "")
	if multiplayer.get_unique_id() in tournament.fighters:
		Sfx.play_interface(&"tier_up" if winner_id == multiplayer.get_unique_id() else &"tier_down")


func _on_tournament_finished() -> void:
	const PLACES: Array[String] = ["2nd  %s", "3rd  %s"]
	if WeaponMaster.tournament.is_single:
		_show_banner("%s wins the duel" % WeaponMaster.tournament.get_player_name(WeaponMaster.tournament.podium[0]), "%d : %d. The winner stays for the next one" % WeaponMaster.tournament.wins)
		return
	var podium: Array[int] = WeaponMaster.tournament.podium
	var others: Array[String] = []
	for index: int in range(1, podium.size()):
		others.append(PLACES[index - 1] % WeaponMaster.tournament.get_player_name(podium[index]))
	_show_banner("%s wins the tournament" % WeaponMaster.tournament.get_player_name(podium[0]), "        ".join(others))


func _on_round_won(team: int) -> void:
	_watching.text = ""
	_show_banner("Draw" if team == TeamMatch.DRAW else "%s wins the round" % TeamMatch.NAMES[team], "%d : %d" % WeaponMaster.teams.wins)
	Sfx.play_interface(&"tier_up" if team == WeaponMaster.teams.get_team(multiplayer.get_unique_id()) else &"tier_down")


func _on_team_won(team: int) -> void:
	_watching.text = ""
	var wins: Array[int] = WeaponMaster.teams.wins
	_show_banner("%s wins the match" % TeamMatch.NAMES[team], "%d : %d. Back to the lobby in a moment" % wins)


func _on_kill_announced(killer_id: int, victim_id: int, weapon_name: String, is_headshot: bool) -> void:
	var own_id: int = multiplayer.get_unique_id()
	var killer: String = NetworkManager.get_player_name(killer_id)
	var victim: String = NetworkManager.get_player_name(victim_id)
	var line: Label = Label.new()
	line.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	line.theme_type_variation = &"HudLabel"
	var method: String = weapon_name + (", headshot" if is_headshot else "")
	line.text = "%s fell" % victim if killer_id == 0 else "%s  [%s]  %s" % [killer, method, victim]
	if WeaponMaster.teams.are_teammates(killer_id, victim_id):
		line.text += "  (teammate)"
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
