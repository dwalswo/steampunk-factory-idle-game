extends PanelContainer

signal buy_pressed(building_id: String)

@onready var icon_rect: TextureRect = %Icon
@onready var name_label: Label = %NameLabel
@onready var desc_label: Label = %DescLabel
@onready var owned_label: Label = %OwnedLabel
@onready var prod_label: Label = %ProdLabel
@onready var buy_button: Button = %BuyButton

var building: Building


func setup(b: Building) -> void:
	building = b
	icon_rect.texture = b.icon
	name_label.text = b.display_name
	desc_label.text = b.description
	refresh()


func refresh() -> void:
	if building == null:
		return
	var n := GameState.get_owned(building.id)
	owned_label.text = "Owned: %d" % n
	var per_unit := GameState.get_building_production(building)
	prod_label.text = "+%s/s each" % NumberFormat.format(per_unit)
	var cost := GameState.get_building_cost(building)
	buy_button.text = "Buy\n%s scrap" % NumberFormat.format(cost)
	buy_button.disabled = GameState.scrap < cost


func _on_buy_button_pressed() -> void:
	buy_pressed.emit(building.id)
