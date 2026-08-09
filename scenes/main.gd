extends Control

const BuildingRowScene := preload("res://scenes/ui/building_row.tscn")
const UpgradeButtonScene := preload("res://scenes/ui/upgrade_button.tscn")

@onready var scrap_label: Label = $Layout/TopBar/TopBarMargin/TopBarH/ScrapLabel
@onready var rate_label: Label = $Layout/TopBar/TopBarMargin/TopBarH/RateLabel
@onready var frenzy_label: Label = $Layout/TopBar/TopBarMargin/TopBarH/FrenzyLabel
@onready var blueprints_label: Label = $Layout/TopBar/TopBarMargin/TopBarH/BlueprintsLabel
@onready var rebuild_button: Button = $Layout/TopBar/TopBarMargin/TopBarH/RebuildButton
@onready var menu_button: MenuButton = $Layout/TopBar/TopBarMargin/TopBarH/MenuButton
@onready var click_button: TextureButton = $Layout/Body/ClickArea/ClickVBox/ClickButton
@onready var building_list: VBoxContainer = $Layout/Body/RightPanel/RightMargin/RightVBox/BuildingScroll/BuildingList
@onready var upgrade_strip: HFlowContainer = $Layout/Body/RightPanel/RightMargin/RightVBox/UpgradeStrip

@onready var buy_x1: Button = $Layout/Body/RightPanel/RightMargin/RightVBox/BuildingsHeaderRow/BuyAmountRow/BuyX1
@onready var buy_x10: Button = $Layout/Body/RightPanel/RightMargin/RightVBox/BuildingsHeaderRow/BuyAmountRow/BuyX10
@onready var buy_x100: Button = $Layout/Body/RightPanel/RightMargin/RightVBox/BuildingsHeaderRow/BuyAmountRow/BuyX100
@onready var buy_max: Button = $Layout/Body/RightPanel/RightMargin/RightVBox/BuildingsHeaderRow/BuyAmountRow/BuyMax

@onready var credits_dialog: AcceptDialog = $CreditsDialog
@onready var credits_text: RichTextLabel = $CreditsDialog/CreditsText
@onready var stats_dialog: AcceptDialog = $StatsDialog
@onready var stats_text: RichTextLabel = $StatsDialog/StatsText
@onready var settings_dialog: AcceptDialog = $SettingsDialog
@onready var mute_check: CheckButton = $SettingsDialog/SettingsMargin/SettingsVBox/MuteCheckButton
@onready var reset_save_button: Button = $SettingsDialog/SettingsMargin/SettingsVBox/ResetSaveButton
@onready var achievements_dialog: AcceptDialog = $AchievementsDialog
@onready var achievements_list: VBoxContainer = $AchievementsDialog/AchievementsScroll/AchievementsList
@onready var rebuild_dialog: AcceptDialog = $RebuildDialog
@onready var rebuild_text: Label = $RebuildDialog/RebuildMargin/RebuildVBox/RebuildText
@onready var rebuild_confirm_button: Button = $RebuildDialog/RebuildMargin/RebuildVBox/RebuildConfirmButton
@onready var rebuild_confirm_dialog: ConfirmationDialog = $RebuildConfirmDialog
@onready var reset_confirm_dialog: ConfirmationDialog = $ResetConfirmDialog

@onready var click_sound: AudioStreamPlayer = $ClickSound
@onready var purchase_sound: AudioStreamPlayer = $PurchaseSound
@onready var fanfare_sound: AudioStreamPlayer = $FanfareSound

const MENU_ID_STATS := 0
const MENU_ID_ACHIEVEMENTS := 1
const MENU_ID_SETTINGS := 2
const MENU_ID_CREDITS := 3

var _building_rows: Dictionary = {}   # building id -> BuildingRow instance
var _upgrade_buttons: Dictionary = {} # upgrade id -> UpgradeButton instance
var _refresh_accum: float = 0.0
var _golden_gear_node: Control = null
var _golden_gear_tween: Tween = null


func _ready() -> void:
	click_button.pressed.connect(_on_click_button_pressed)
	_load_credits_text()

	for b in GameState.buildings:
		var row: PanelContainer = BuildingRowScene.instantiate()
		building_list.add_child(row)
		row.setup(b)
		row.buy_pressed.connect(_on_building_buy_pressed)
		_building_rows[b.id] = row

	for u in GameState.upgrades:
		var btn: Button = UpgradeButtonScene.instantiate()
		upgrade_strip.add_child(btn)
		btn.setup(u)
		_upgrade_buttons[u.id] = btn

	GameState.scrap_changed.connect(_on_scrap_changed)
	GameState.production_changed.connect(_on_production_changed)
	GameState.building_purchased.connect(_on_building_purchased)
	GameState.upgrade_purchased.connect(_on_upgrade_purchased)
	GameState.offline_earnings.connect(_on_offline_earnings)
	GameState.buy_amount_changed.connect(_on_buy_amount_changed)
	GameState.achievement_unlocked.connect(_on_achievement_unlocked)
	GameState.golden_gear_ready.connect(_on_golden_gear_ready)
	GameState.factory_rebuilt.connect(_on_factory_rebuilt)
	GameState.frenzy_changed.connect(_on_frenzy_changed)

	buy_x1.pressed.connect(func() -> void: GameState.set_buy_amount("1"))
	buy_x10.pressed.connect(func() -> void: GameState.set_buy_amount("10"))
	buy_x100.pressed.connect(func() -> void: GameState.set_buy_amount("100"))
	buy_max.pressed.connect(func() -> void: GameState.set_buy_amount("max"))
	_update_buy_amount_buttons()

	rebuild_button.pressed.connect(_on_rebuild_button_pressed)
	rebuild_confirm_button.pressed.connect(func() -> void: rebuild_confirm_dialog.popup_centered())
	rebuild_confirm_dialog.confirmed.connect(_on_rebuild_confirmed)

	var popup := menu_button.get_popup()
	popup.add_item("Statistics", MENU_ID_STATS)
	popup.add_item("Achievements", MENU_ID_ACHIEVEMENTS)
	popup.add_item("Settings", MENU_ID_SETTINGS)
	popup.add_item("Credits", MENU_ID_CREDITS)
	popup.id_pressed.connect(_on_menu_item_pressed)

	mute_check.button_pressed = GameState.audio_muted
	mute_check.toggled.connect(func(pressed: bool) -> void: GameState.set_audio_muted(pressed))
	reset_save_button.pressed.connect(func() -> void: reset_confirm_dialog.popup_centered())
	reset_confirm_dialog.confirmed.connect(func() -> void: GameState.reset_all_progress())

	# GameState._ready() runs before ours (autoloads init first), so a signal it fires
	# at startup is missed here. Pull any offline earnings it already banked instead.
	if GameState.unclaimed_offline_amount > 0.0:
		_on_offline_earnings(GameState.unclaimed_offline_amount, GameState.unclaimed_offline_seconds)
		GameState.unclaimed_offline_amount = 0.0

	_refresh_all()
	_update_blueprints_label()


func _process(delta: float) -> void:
	_refresh_accum += delta
	if GameState.frenzy_active:
		frenzy_label.text = "FRENZY x%s (%ds)" % [String.num(GameState.get_prestige_multiplier() * 3.0, 1), int(ceil(GameState.frenzy_seconds_left))]
	if _refresh_accum < 0.1:
		return
	_refresh_accum = 0.0
	scrap_label.text = "%s scrap" % NumberFormat.format(GameState.scrap)
	for row in _building_rows.values():
		row.refresh()
	for btn in _upgrade_buttons.values():
		btn.refresh()


func _on_scrap_changed(_amount: float) -> void:
	scrap_label.text = "%s scrap" % NumberFormat.format(GameState.scrap)


func _on_production_changed(rate: float) -> void:
	rate_label.text = "+%s/s" % NumberFormat.format(rate)


func _on_building_purchased(_id: String, _count: int) -> void:
	purchase_sound.play()
	_refresh_all()


func _on_upgrade_purchased(_id: String) -> void:
	purchase_sound.play()
	_refresh_all()


func _refresh_all() -> void:
	scrap_label.text = "%s scrap" % NumberFormat.format(GameState.scrap)
	rate_label.text = "+%s/s" % NumberFormat.format(GameState.production_per_sec)
	for row in _building_rows.values():
		row.refresh()
	for btn in _upgrade_buttons.values():
		btn.refresh()
	_update_blueprints_label()


func _on_building_buy_pressed(building_id: String) -> void:
	GameState.buy_building(building_id)


func _on_click_button_pressed() -> void:
	var gained := GameState.click()
	click_sound.play()
	_spawn_floating_number(gained, click_button.get_global_rect())
	_bounce_click_button()


func _spawn_floating_number(amount: float, from_rect: Rect2) -> void:
	var lbl := Label.new()
	lbl.text = "+%s" % NumberFormat.format(amount)
	lbl.add_theme_font_size_override("font_size", 22)
	lbl.add_theme_color_override("font_color", Color(1, 0.85, 0.4))
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(lbl)
	var start_pos: Vector2 = from_rect.position + Vector2(from_rect.size.x * 0.5 - 12.0, from_rect.size.y * 0.2)
	lbl.global_position = start_pos + Vector2(randf_range(-20.0, 20.0), 0.0)
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(lbl, "global_position:y", lbl.global_position.y - 50.0, 0.8)
	tween.tween_property(lbl, "modulate:a", 0.0, 0.8)
	tween.chain().tween_callback(lbl.queue_free)


func _bounce_click_button() -> void:
	click_button.pivot_offset = click_button.size * 0.5
	var tween := create_tween()
	tween.tween_property(click_button, "scale", Vector2(0.92, 0.92), 0.06)
	tween.tween_property(click_button, "scale", Vector2(1.0, 1.0), 0.12)


func _load_credits_text() -> void:
	var f := FileAccess.open("res://CREDITS.md", FileAccess.READ)
	if f:
		credits_text.text = f.get_as_text()
		f.close()
	else:
		credits_text.text = "Art from OpenGameArt.org contributors."


func _on_offline_earnings(amount: float, seconds: float) -> void:
	if amount <= 0.0:
		return
	var minutes := int(seconds / 60.0)
	var dlg := AcceptDialog.new()
	dlg.dialog_text = "While you were away (%d min), your factory produced %s scrap!" % [minutes, NumberFormat.format(amount)]
	add_child(dlg)
	dlg.confirmed.connect(dlg.queue_free)
	dlg.popup_centered()


# --- Buy amount ---

func _on_buy_amount_changed(_mode: String) -> void:
	_update_buy_amount_buttons()
	_refresh_all()


func _update_buy_amount_buttons() -> void:
	buy_x1.button_pressed = GameState.buy_amount_mode == "1"
	buy_x10.button_pressed = GameState.buy_amount_mode == "10"
	buy_x100.button_pressed = GameState.buy_amount_mode == "100"
	buy_max.button_pressed = GameState.buy_amount_mode == "max"


# --- Prestige / Rebuild ---

func _update_blueprints_label() -> void:
	blueprints_label.text = "Blueprints: %d (x%s)" % [GameState.banked_blueprints, String.num(GameState.get_prestige_multiplier(), 2)]


func _on_rebuild_button_pressed() -> void:
	var gained := GameState.get_available_blueprints()
	rebuild_text.text = "Melt down your factory to forge %d new Blueprint(s).\n\nCurrent multiplier: x%s\nMultiplier after rebuild: x%s\n\nThis resets Scrap, buildings, and upgrades — Blueprints are permanent." % [
		gained,
		String.num(GameState.get_prestige_multiplier(), 2),
		String.num(1.0 + float(GameState.banked_blueprints + gained) * 0.02, 2),
	]
	rebuild_confirm_button.disabled = gained <= 0
	rebuild_dialog.popup_centered()


func _on_rebuild_confirmed() -> void:
	var gained := GameState.rebuild_factory()
	rebuild_dialog.hide()
	if gained > 0:
		fanfare_sound.play()
		var dlg := AcceptDialog.new()
		dlg.dialog_text = "Factory rebuilt! You forged %d Blueprint(s)." % gained
		add_child(dlg)
		dlg.confirmed.connect(dlg.queue_free)
		dlg.popup_centered()


func _on_factory_rebuilt(_gained: int) -> void:
	_refresh_all()


# --- Menu (Stats / Achievements / Settings / Credits) ---

func _on_menu_item_pressed(id: int) -> void:
	match id:
		MENU_ID_STATS:
			_open_stats_dialog()
		MENU_ID_ACHIEVEMENTS:
			_open_achievements_dialog()
		MENU_ID_SETTINGS:
			settings_dialog.popup_centered()
		MENU_ID_CREDITS:
			credits_dialog.popup_centered()


func _open_stats_dialog() -> void:
	var hours := int(GameState.total_playtime_seconds / 3600.0)
	var minutes := int(fmod(GameState.total_playtime_seconds, 3600.0) / 60.0)
	stats_text.text = "Lifetime Scrap earned: %s\nTotal clicks: %s\nPlaytime: %dh %dm\nBuildings owned: %d\nBlueprints: %d (x%s multiplier)\nGolden Gears clicked: %d" % [
		NumberFormat.format(GameState.lifetime_scrap),
		NumberFormat.format(float(GameState.total_clicks)),
		hours, minutes,
		GameState.get_total_buildings_owned(),
		GameState.banked_blueprints,
		String.num(GameState.get_prestige_multiplier(), 2),
		GameState.total_golden_gears_clicked,
	]
	stats_dialog.popup_centered()


func _open_achievements_dialog() -> void:
	for child in achievements_list.get_children():
		child.queue_free()
	for ach in GameState.achievements:
		var unlocked: bool = GameState.unlocked_achievements.has(ach.id)
		var row := Label.new()
		row.autowrap_mode = TextServer.AUTOWRAP_WORD
		if unlocked:
			row.text = "%s — %s" % [ach.display_name, ach.description]
			row.add_theme_color_override("font_color", Color(1, 0.85, 0.4))
		else:
			row.text = "%s — Locked" % ach.display_name
			row.add_theme_color_override("font_color", Color(0.55, 0.5, 0.45))
		achievements_list.add_child(row)
	achievements_dialog.popup_centered()


func _on_achievement_unlocked(achievement_id: String) -> void:
	var ach: Achievement = null
	for a in GameState.achievements:
		if a.id == achievement_id:
			ach = a
			break
	if ach == null:
		return
	fanfare_sound.play()
	var lbl := Label.new()
	lbl.text = "Achievement unlocked: %s" % ach.display_name
	lbl.add_theme_font_size_override("font_size", 20)
	lbl.add_theme_color_override("font_color", Color(1, 0.85, 0.4))
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.anchor_left = 0.5
	lbl.anchor_right = 0.5
	add_child(lbl)
	lbl.position = Vector2(-200, 96)
	lbl.custom_minimum_size = Vector2(400, 0)
	lbl.modulate.a = 0.0
	var tween := create_tween()
	tween.tween_property(lbl, "modulate:a", 1.0, 0.3)
	tween.tween_interval(2.5)
	tween.tween_property(lbl, "modulate:a", 0.0, 0.6)
	tween.tween_callback(lbl.queue_free)


# --- Frenzy ---

func _on_frenzy_changed(active: bool, _multiplier: float, _seconds_left: float) -> void:
	frenzy_label.visible = active
	_refresh_all()


# --- Golden Gear ---

func _on_golden_gear_ready() -> void:
	if _golden_gear_node != null:
		return
	var btn := TextureButton.new()
	btn.texture_normal = load("res://assets/sprites/gears/gear_brass_click.png")
	btn.custom_minimum_size = Vector2(56, 56)
	btn.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	btn.ignore_texture_size = true
	btn.modulate = Color(1.4, 1.15, 0.35)
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.tooltip_text = "A Golden Gear! Click it!"
	add_child(btn)
	_golden_gear_node = btn

	var margin := 80.0
	var max_x: float = max(size.x - margin * 2.0, margin)
	var max_y: float = max(size.y - margin * 2.0, margin)
	btn.position = Vector2(margin + randf() * max_x, margin + randf() * max_y)
	btn.pivot_offset = btn.custom_minimum_size * 0.5

	var pulse := create_tween()
	pulse.set_loops()
	pulse.tween_property(btn, "scale", Vector2(1.15, 1.15), 0.5)
	pulse.tween_property(btn, "scale", Vector2(1.0, 1.0), 0.5)

	btn.pressed.connect(func() -> void: _on_golden_gear_clicked(btn))

	var expire := get_tree().create_timer(13.0)
	expire.timeout.connect(func() -> void: _expire_golden_gear(btn))


func _on_golden_gear_clicked(btn: Control) -> void:
	if not is_instance_valid(btn) or btn != _golden_gear_node:
		return
	var result := GameState.trigger_golden_gear_effect()
	fanfare_sound.play()
	var msg := ""
	if result.get("type") == "frenzy":
		msg = "Frenzy! Production x%s for %ds!" % [String.num(result.get("multiplier", 3.0), 0), int(result.get("seconds", 30))]
	else:
		msg = "Windfall! +%s scrap!" % NumberFormat.format(result.get("amount", 0.0))
	_show_golden_gear_toast(msg)
	_remove_golden_gear()


func _show_golden_gear_toast(text: String) -> void:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", 22)
	lbl.add_theme_color_override("font_color", Color(1, 0.85, 0.4))
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.anchor_left = 0.5
	lbl.anchor_right = 0.5
	lbl.custom_minimum_size = Vector2(400, 0)
	lbl.position = Vector2(-200, 120)
	add_child(lbl)
	var tween := create_tween()
	tween.tween_property(lbl, "position:y", 90.0, 0.6)
	tween.parallel().tween_property(lbl, "modulate:a", 0.0, 1.4).set_delay(0.4)
	tween.tween_callback(lbl.queue_free)


func _expire_golden_gear(btn: Control) -> void:
	if btn == _golden_gear_node:
		_remove_golden_gear()


func _remove_golden_gear() -> void:
	if _golden_gear_node != null and is_instance_valid(_golden_gear_node):
		_golden_gear_node.queue_free()
	_golden_gear_node = null
