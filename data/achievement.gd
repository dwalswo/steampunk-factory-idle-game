extends Resource
class_name Achievement

## condition_type: "scrap_earned" (lifetime), "building_owned" (needs condition_building_id),
## "total_buildings", "prestige_count" (banked blueprints), or "clicks".
@export var id: String
@export var display_name: String
@export var description: String
@export var condition_type: String = "scrap_earned"
@export var condition_building_id: String = ""
@export var condition_target: float = 0.0
