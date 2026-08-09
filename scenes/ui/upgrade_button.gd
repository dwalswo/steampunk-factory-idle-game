extends Button

var upgrade: Upgrade


func setup(u: Upgrade) -> void:
	upgrade = u
	icon = u.icon
	tooltip_text = "%s\n%s\nCost: %s scrap" % [u.display_name, u.description, NumberFormat.format(u.cost)]
	refresh()


func refresh() -> void:
	if upgrade == null:
		return
	visible = GameState.is_upgrade_unlocked(upgrade) and not GameState.purchased_upgrades.has(upgrade.id)
	disabled = GameState.scrap < upgrade.cost


func _on_pressed() -> void:
	GameState.buy_upgrade(upgrade.id)
