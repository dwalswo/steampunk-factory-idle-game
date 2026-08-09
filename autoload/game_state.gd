extends Node

signal scrap_changed(amount: float)
signal production_changed(rate: float)
signal building_purchased(building_id: String, owned_count: int)
signal upgrade_purchased(upgrade_id: String)
signal offline_earnings(amount: float, seconds: float)

const SAVE_PATH := "user://savegame.json"
const AUTOSAVE_INTERVAL := 15.0
const COST_GROWTH := 1.15
const MAX_OFFLINE_SECONDS := 8.0 * 3600.0

var scrap: float = 0.0
var click_power: float = 1.0
var production_per_sec: float = 0.0

var buildings: Array[Building] = []
var upgrades: Array[Upgrade] = []
var owned: Dictionary = {}              # building id -> int count
var purchased_upgrades: Dictionary = {} # upgrade id -> true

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

	get_tree().auto_accept_quit = false


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		save_game()
		get_tree().quit()


func _process(delta: float) -> void:
	if production_per_sec > 0.0:
		_add_scrap(production_per_sec * delta)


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


func click() -> float:
	var gained := click_power
	_add_scrap(gained)
	return gained


func _add_scrap(amount: float) -> void:
	scrap += amount
	scrap_changed.emit(scrap)


func get_owned(building_id: String) -> int:
	return owned.get(building_id, 0)


func get_building_cost(building: Building) -> float:
	return building.base_cost * pow(COST_GROWTH, get_owned(building.id))


func get_building_production(building: Building) -> float:
	var prod := building.base_production
	for u in upgrades:
		if purchased_upgrades.has(u.id) and u.target_type == "building" and u.target_building_id == building.id:
			prod *= u.multiplier
	return prod


func buy_building(building_id: String) -> bool:
	var building := find_building(building_id)
	if building == null:
		return false
	var cost := get_building_cost(building)
	if scrap < cost:
		return false
	scrap -= cost
	owned[building_id] = get_owned(building_id) + 1
	_recalculate_production()
	scrap_changed.emit(scrap)
	building_purchased.emit(building_id, owned[building_id])
	return true


func buy_upgrade(upgrade_id: String) -> bool:
	var upgrade := find_upgrade(upgrade_id)
	if upgrade == null or purchased_upgrades.has(upgrade_id):
		return false
	if scrap < upgrade.cost:
		return false
	scrap -= upgrade.cost
	purchased_upgrades[upgrade_id] = true
	if upgrade.target_type == "click":
		click_power *= upgrade.multiplier
	else:
		_recalculate_production()
	scrap_changed.emit(scrap)
	upgrade_purchased.emit(upgrade_id)
	return true


func is_upgrade_unlocked(upgrade: Upgrade) -> bool:
	if upgrade.unlock_building_id == "":
		return true
	return get_owned(upgrade.unlock_building_id) >= upgrade.unlock_owned_count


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


func save_game() -> void:
	var data := {
		"scrap": scrap,
		"click_power": click_power,
		"owned": owned,
		"purchased_upgrades": purchased_upgrades.keys(),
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
	var last_ts := float(parsed.get("timestamp", Time.get_unix_time_from_system()))
	var elapsed: float = Time.get_unix_time_from_system() - last_ts
	_pending_offline_seconds = clamp(elapsed, 0.0, MAX_OFFLINE_SECONDS)
