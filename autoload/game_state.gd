extends Node

signal scrap_changed(amount: float)
signal production_changed(rate: float)
signal building_purchased(building_id: String, owned_count: int)
signal upgrade_purchased(upgrade_id: String)
signal offline_earnings(amount: float, seconds: float)
signal buy_amount_changed(mode: String)
signal achievement_unlocked(achievement_id: String)
signal golden_gear_ready()
signal factory_rebuilt(blueprints_gained: int)
signal frenzy_changed(active: bool, multiplier: float, seconds_left: float)

const SAVE_PATH := "user://savegame.json"
const AUTOSAVE_INTERVAL := 15.0
const COST_GROWTH := 1.15
const MAX_OFFLINE_SECONDS := 8.0 * 3600.0
const BLUEPRINT_DIVISOR := 1000000.0
const BLUEPRINT_BONUS_PER_POINT := 0.02
const GOLDEN_GEAR_MIN_INTERVAL := 90.0
const GOLDEN_GEAR_MAX_INTERVAL := 180.0
const FRENZY_MULTIPLIER := 3.0
const FRENZY_DURATION := 30.0
const WINDFALL_MINUTES := 4.0

var scrap: float = 0.0
var click_power: float = 1.0
var production_per_sec: float = 0.0

var buildings: Array[Building] = []
var upgrades: Array[Upgrade] = []
var achievements: Array[Achievement] = []
var owned: Dictionary = {}              # building id -> int count
var purchased_upgrades: Dictionary = {} # upgrade id -> true
var unlocked_achievements: Dictionary = {} # achievement id -> true

var buy_amount_mode: String = "1" # "1" | "10" | "100" | "max"

# Prestige
var lifetime_scrap: float = 0.0
var banked_blueprints: int = 0

# Stats
var total_clicks: int = 0
var total_playtime_seconds: float = 0.0
var total_golden_gears_clicked: int = 0

# Settings
var audio_muted: bool = false

# Golden gear / frenzy (runtime only, not persisted)
var frenzy_active: bool = false
var frenzy_seconds_left: float = 0.0
var _golden_gear_timer: Timer

var _autosave_timer: Timer
var _pending_offline_seconds: float = 0.0

# Set once at startup if there were offline earnings; consumed by Main._ready().
# A signal won't work here because GameState._ready() (autoload) runs and would
# emit before Main._ready() has a chance to connect to it.
var unclaimed_offline_amount: float = 0.0
var unclaimed_offline_seconds: float = 0.0


func _ready() -> void:
	_load_data_resources()
	_load_game()
	_recalculate_production()

	if _pending_offline_seconds > 0.0 and production_per_sec > 0.0:
		var earned := production_per_sec * _pending_offline_seconds
		_add_scrap(earned)
		unclaimed_offline_amount = earned
		unclaimed_offline_seconds = _pending_offline_seconds
		offline_earnings.emit(earned, _pending_offline_seconds)

	_autosave_timer = Timer.new()
	_autosave_timer.wait_time = AUTOSAVE_INTERVAL
	_autosave_timer.autostart = true
	_autosave_timer.timeout.connect(save_game)
	add_child(_autosave_timer)

	_golden_gear_timer = Timer.new()
	_golden_gear_timer.one_shot = true
	_golden_gear_timer.timeout.connect(_on_golden_gear_timer_timeout)
	add_child(_golden_gear_timer)
	_schedule_next_golden_gear()

	AudioServer.set_bus_mute(AudioServer.get_bus_index("Master"), audio_muted)

	get_tree().auto_accept_quit = false

	_check_achievements()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		save_game()
		get_tree().quit()


func _process(delta: float) -> void:
	total_playtime_seconds += delta
	if production_per_sec > 0.0:
		_add_scrap(production_per_sec * delta)
	if frenzy_active:
		frenzy_seconds_left -= delta
		if frenzy_seconds_left <= 0.0:
			frenzy_active = false
			frenzy_seconds_left = 0.0
			_recalculate_production()
			frenzy_changed.emit(false, 1.0, 0.0)


func _load_data_resources() -> void:
	buildings.clear()
	for file_name in DirAccess.get_files_at("res://data/buildings"):
		if file_name.ends_with(".tres"):
			var b := load("res://data/buildings/%s" % file_name) as Building
			if b:
				buildings.append(b)
	buildings.sort_custom(func(a: Building, b: Building) -> bool: return a.base_cost < b.base_cost)

	upgrades.clear()
	for file_name in DirAccess.get_files_at("res://data/upgrades"):
		if file_name.ends_with(".tres"):
			var u := load("res://data/upgrades/%s" % file_name) as Upgrade
			if u:
				upgrades.append(u)
	upgrades.sort_custom(func(a: Upgrade, b: Upgrade) -> bool: return a.cost < b.cost)

	achievements.clear()
	for file_name in DirAccess.get_files_at("res://data/achievements"):
		if file_name.ends_with(".tres"):
			var ach := load("res://data/achievements/%s" % file_name) as Achievement
			if ach:
				achievements.append(ach)
	achievements.sort_custom(func(a: Achievement, b: Achievement) -> bool: return a.condition_target < b.condition_target)


func click() -> float:
	var gained := get_effective_click_power()
	_add_scrap(gained)
	total_clicks += 1
	_check_achievements()
	return gained


func _add_scrap(amount: float) -> void:
	scrap += amount
	lifetime_scrap += amount
	scrap_changed.emit(scrap)


func get_owned(building_id: String) -> int:
	return owned.get(building_id, 0)


func get_total_buildings_owned() -> int:
	var total := 0
	for n in owned.values():
		total += int(n)
	return total


func get_building_cost(building: Building) -> float:
	return building.base_cost * pow(COST_GROWTH, get_owned(building.id))


func get_bulk_cost(building: Building, n: int) -> float:
	if n <= 0:
		return 0.0
	var first_cost := get_building_cost(building)
	return first_cost * (pow(COST_GROWTH, n) - 1.0) / (COST_GROWTH - 1.0)


func get_max_affordable(building: Building) -> int:
	var first_cost := get_building_cost(building)
	if first_cost <= 0.0 or scrap < first_cost:
		return 0
	var n := int(floor(log(scrap * (COST_GROWTH - 1.0) / first_cost + 1.0) / log(COST_GROWTH)))
	n = max(n, 0)
	while n > 0 and get_bulk_cost(building, n) > scrap:
		n -= 1
	while get_bulk_cost(building, n + 1) <= scrap:
		n += 1
	return n


func get_buy_count(building: Building) -> int:
	if buy_amount_mode == "max":
		return get_max_affordable(building)
	return int(buy_amount_mode)


func set_buy_amount(mode: String) -> void:
	if mode != "1" and mode != "10" and mode != "100" and mode != "max":
		return
	buy_amount_mode = mode
	buy_amount_changed.emit(mode)


func get_prestige_multiplier() -> float:
	return 1.0 + float(banked_blueprints) * BLUEPRINT_BONUS_PER_POINT


func get_global_multiplier() -> float:
	var mult := get_prestige_multiplier()
	if frenzy_active:
		mult *= FRENZY_MULTIPLIER
	for u in upgrades:
		if purchased_upgrades.has(u.id) and u.target_type == "global":
			mult *= u.multiplier
	return mult


func get_effective_click_power() -> float:
	return click_power * get_global_multiplier()


func get_building_production(building: Building) -> float:
	var prod := building.base_production
	for u in upgrades:
		if purchased_upgrades.has(u.id) and u.target_type == "building" and u.target_building_id == building.id:
			prod *= u.multiplier
	return prod * get_global_multiplier()


func buy_building(building_id: String) -> bool:
	var building := find_building(building_id)
	if building == null:
		return false
	var count := get_buy_count(building)
	if count <= 0:
		return false
	var cost := get_bulk_cost(building, count)
	if scrap < cost:
		return false
	scrap -= cost
	owned[building_id] = get_owned(building_id) + count
	_recalculate_production()
	scrap_changed.emit(scrap)
	building_purchased.emit(building_id, owned[building_id])
	_check_achievements()
	return true


func buy_upgrade(upgrade_id: String) -> bool:
	var upgrade := find_upgrade(upgrade_id)
	if upgrade == null or purchased_upgrades.has(upgrade_id):
		return false
	if scrap < upgrade.cost:
		return false
	scrap -= upgrade.cost
	purchased_upgrades[upgrade_id] = true
	if upgrade.target_type == "click" or upgrade.target_type == "global":
		if upgrade.target_type == "click":
			click_power *= upgrade.multiplier
		_recalculate_production()
	else:
		_recalculate_production()
	scrap_changed.emit(scrap)
	upgrade_purchased.emit(upgrade_id)
	_check_achievements()
	return true


func is_upgrade_unlocked(upgrade: Upgrade) -> bool:
	if upgrade.unlock_building_id != "" and get_owned(upgrade.unlock_building_id) < upgrade.unlock_owned_count:
		return false
	if upgrade.unlock_lifetime_scrap > 0.0 and lifetime_scrap < upgrade.unlock_lifetime_scrap:
		return false
	if upgrade.unlock_total_buildings > 0 and get_total_buildings_owned() < upgrade.unlock_total_buildings:
		return false
	return true


func find_building(id: String) -> Building:
	for b in buildings:
		if b.id == id:
			return b
	return null


func find_upgrade(id: String) -> Upgrade:
	for u in upgrades:
		if u.id == id:
			return u
	return null


func _recalculate_production() -> void:
	var total := 0.0
	for b in buildings:
		var n := get_owned(b.id)
		if n <= 0:
			continue
		total += get_building_production(b) * n
	production_per_sec = total
	production_changed.emit(total)


# --- Prestige ---

func get_available_blueprints() -> int:
	var total := int(floor(sqrt(lifetime_scrap / BLUEPRINT_DIVISOR)))
	return max(total - banked_blueprints, 0)


func rebuild_factory() -> int:
	var gained := get_available_blueprints()
	if gained <= 0:
		return 0
	banked_blueprints += gained
	scrap = 0.0
	owned.clear()
	purchased_upgrades.clear()
	click_power = 1.0
	_recalculate_production()
	scrap_changed.emit(scrap)
	factory_rebuilt.emit(gained)
	_check_achievements()
	save_game()
	return gained


# --- Settings ---

func set_audio_muted(muted: bool) -> void:
	audio_muted = muted
	AudioServer.set_bus_mute(AudioServer.get_bus_index("Master"), muted)
	save_game()


func reset_all_progress() -> void:
	var dir := DirAccess.open("user://")
	if dir and dir.file_exists("savegame.json"):
		dir.remove("savegame.json")
	scrap = 0.0
	click_power = 1.0
	production_per_sec = 0.0
	owned.clear()
	purchased_upgrades.clear()
	unlocked_achievements.clear()
	buy_amount_mode = "1"
	lifetime_scrap = 0.0
	banked_blueprints = 0
	total_clicks = 0
	total_playtime_seconds = 0.0
	total_golden_gears_clicked = 0
	frenzy_active = false
	frenzy_seconds_left = 0.0
	_recalculate_production()
	get_tree().reload_current_scene()


# --- Golden Gear / Frenzy ---

func _schedule_next_golden_gear() -> void:
	_golden_gear_timer.wait_time = randf_range(GOLDEN_GEAR_MIN_INTERVAL, GOLDEN_GEAR_MAX_INTERVAL)
	_golden_gear_timer.start()


func _on_golden_gear_timer_timeout() -> void:
	golden_gear_ready.emit()


func trigger_golden_gear_effect() -> Dictionary:
	total_golden_gears_clicked += 1
	_schedule_next_golden_gear()
	if randf() < 0.5:
		frenzy_active = true
		frenzy_seconds_left = FRENZY_DURATION
		_recalculate_production()
		frenzy_changed.emit(true, FRENZY_MULTIPLIER, FRENZY_DURATION)
		_check_achievements()
		return {"type": "frenzy", "multiplier": FRENZY_MULTIPLIER, "seconds": FRENZY_DURATION}
	else:
		var base_rate: float = max(production_per_sec, click_power)
		var bonus: float = base_rate * 60.0 * WINDFALL_MINUTES
		if bonus <= 0.0:
			bonus = 50.0
		_add_scrap(bonus)
		_check_achievements()
		return {"type": "windfall", "amount": bonus}


# --- Achievements ---

func _check_achievements() -> void:
	for ach in achievements:
		if unlocked_achievements.has(ach.id):
			continue
		if _is_achievement_met(ach):
			unlocked_achievements[ach.id] = true
			achievement_unlocked.emit(ach.id)


func _is_achievement_met(ach: Achievement) -> bool:
	match ach.condition_type:
		"scrap_earned":
			return lifetime_scrap >= ach.condition_target
		"building_owned":
			return get_owned(ach.condition_building_id) >= int(ach.condition_target)
		"total_buildings":
			return get_total_buildings_owned() >= int(ach.condition_target)
		"prestige_count":
			return banked_blueprints >= int(ach.condition_target)
		"clicks":
			return total_clicks >= int(ach.condition_target)
		_:
			return false


# --- Save / Load ---

func save_game() -> void:
	var data := {
		"scrap": scrap,
		"click_power": click_power,
		"owned": owned,
		"purchased_upgrades": purchased_upgrades.keys(),
		"unlocked_achievements": unlocked_achievements.keys(),
		"buy_amount_mode": buy_amount_mode,
		"lifetime_scrap": lifetime_scrap,
		"banked_blueprints": banked_blueprints,
		"total_clicks": total_clicks,
		"total_playtime_seconds": total_playtime_seconds,
		"total_golden_gears_clicked": total_golden_gears_clicked,
		"audio_muted": audio_muted,
		"timestamp": Time.get_unix_time_from_system(),
	}
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(data))
		f.close()


func _load_game() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if not f:
		return
	var text := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	scrap = float(parsed.get("scrap", 0.0))
	click_power = float(parsed.get("click_power", 1.0))
	var loaded_owned: Variant = parsed.get("owned", {})
	if typeof(loaded_owned) == TYPE_DICTIONARY:
		owned = loaded_owned
	for id in parsed.get("purchased_upgrades", []):
		purchased_upgrades[id] = true
	for id in parsed.get("unlocked_achievements", []):
		unlocked_achievements[id] = true
	buy_amount_mode = String(parsed.get("buy_amount_mode", "1"))
	lifetime_scrap = float(parsed.get("lifetime_scrap", scrap))
	banked_blueprints = int(parsed.get("banked_blueprints", 0))
	total_clicks = int(parsed.get("total_clicks", 0))
	total_playtime_seconds = float(parsed.get("total_playtime_seconds", 0.0))
	total_golden_gears_clicked = int(parsed.get("total_golden_gears_clicked", 0))
	audio_muted = bool(parsed.get("audio_muted", false))
	var last_ts := float(parsed.get("timestamp", Time.get_unix_time_from_system()))
	var elapsed: float = Time.get_unix_time_from_system() - last_ts
	_pending_offline_seconds = clamp(elapsed, 0.0, MAX_OFFLINE_SECONDS)
