extends Resource
class_name Upgrade

## target_type: "click" boosts click power, "building" boosts one building's production,
## "global" multiplies all production and click power.
@export var id: String
@export var display_name: String
@export var description: String
@export var cost: float = 0.0
@export var icon: Texture2D
@export var target_type: String = "click"
@export var target_building_id: String = ""
@export var multiplier: float = 2.0
## Unlock gates. All non-default gates set must be satisfied. Leave at defaults for "always visible".
@export var unlock_building_id: String = ""
@export var unlock_owned_count: int = 1
@export var unlock_lifetime_scrap: float = 0.0
@export var unlock_total_buildings: int = 0
