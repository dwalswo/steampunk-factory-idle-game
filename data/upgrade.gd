extends Resource
class_name Upgrade

## target_type: "click" boosts GameState.click_power, "building" boosts one building's production.
@export var id: String
@export var display_name: String
@export var description: String
@export var cost: float = 0.0
@export var icon: Texture2D
@export var target_type: String = "click"
@export var target_building_id: String = ""
@export var multiplier: float = 2.0
## Hidden from the UI until this building is owned in the given quantity. Empty id = always visible.
@export var unlock_building_id: String = ""
@export var unlock_owned_count: int = 1
