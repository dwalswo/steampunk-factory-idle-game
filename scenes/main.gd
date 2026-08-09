extends Control

const BuildingRowScene := preload("res://scenes/ui/building_row.tscn")
const UpgradeButtonScene := preload("res://scenes/ui/upgrade_button.tscn")

@onready var scrap_label: Label = $Layout/TopBar/TopBarMargin/TopBarH/ScrapLabel
@onready var rate_label: Label = $Layout/TopBar/TopBarMargin/TopBarH/RateLabel
@onready var credits_button: Button = $Layout/TopBar/TopBarMargin/TopBarH/CreditsButton
@onready var click_button: TextureButton = $Layout/Body/ClickArea/ClickVBox/ClickButton
@onready var building_list: VBoxContainer = $Layout/Body/RightPanel/RightMargin/RightVBox/BuildingScroll/BuildingList
@onready var upgrade_strip: HFlowContainer = $Layout/Body/RightPanel/RightMargin/RightVBox/UpgradeStrip
@onready var credits_dialog: AcceptDialog = $CreditsDialog
@onready var credits_text: RichTextLabel = $CreditsDialog/CreditsText

var _building_rows: Dictionary = {}   # building id -> BuildingRow instance
var _upgrade_buttons: Dictionary = {} # upgrade id -> UpgradeButton instance
var _refresh_accum: float = 0.0


func _ready() -> void:
	click_button.pressed.connect(_on_click_button_pressed)
	credits_button.pressed.connect(_on_credits_button_pressed)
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

	# GameState._ready() runs before ours (autoloads init first), so a signal it fires
	# at startup is missed here. Pull any offline earnings it already banked instead.
	if GameState.unclaimed_offline_amount > 0.0:
		_on_offline_earnings(GameState.unclaimed_offline_amount, GameState.unclaimed_offline_seconds)
		GameState.unclaimed_offline_amount = 0.0

	_refresh_all()


func _process(delta: float) -> void:
	_refresh_accum += delta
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
	_refresh_all()


func _on_upgrade_purchased(_id: String) -> void:
	_refresh_all()


func _refresh_all() -> void:
	scrap_label.text = "%s scrap" % NumberFormat.format(GameState.scrap)
	rate_label.text = "+%s/s" % NumberFormat.format(GameState.production_per_sec)
	for row in _building_rows.values():
		row.refresh()
	for btn in _upgrade_buttons.values():
		btn.refresh()


func _on_building_buy_pressed(building_id: String) -> void:
	GameState.buy_building(building_id)


func _on_click_button_pressed() -> void:
	var gained := GameState.click()
	_spawn_floating_number(gained)
	_bounce_click_button()


func _spawn_floating_number(amount: float) -> void:
	var lbl := Label.new()
	lbl.text = "+%s" % NumberFormat.format(amount)
	lbl.add_theme_font_size_override("font_size", 22)
	lbl.add_theme_color_override("font_color", Color(1, 0.85, 0.4))
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(lbl)
	var btn_rect := click_button.get_global_rect()
	var start_pos: Vector2 = btn_rect.position + Vector2(btn_rect.size.x * 0.5 - 12.0, btn_rect.size.y * 0.2)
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


func _on_credits_button_pressed() -> void:
	credits_dialog.popup_centered()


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
