class_name PrebattleScreen
extends PanelContainer
## Unit selection prebattle setup screen for custom battle (non-campaign) modes.

## Each team's roster plus the Faction.Type it was drawn from -- the faction rides along so the
## battle can show that side's historical formation/form-up/doctrine names, which the roster
## names alone can't recover (Faction.ROSTER_UNIT_TYPES is many-to-one). `ground` is where they
## fight (GroundChoice.picked).
signal start_battle_requested(team_0_roster: Array, team_1_roster: Array,
		team_0_faction_id: int, team_1_faction_id: int, ground: Dictionary)

const FactionRef = preload("res://scripts/Faction.gd")

## Each team's side of the screen.
var armies: Array[RosterColumn] = [
	RosterColumn.new("Player Army (Team 0)", FactionRef.Type.SPARTA),
	RosterColumn.new("Enemy Army (Team 1)", FactionRef.Type.ROME),
]
var ground := GroundChoice.new()
var _start_btn := Button.new()


func _ready() -> void:
	var margin := MarginContainer.new()
	for side in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 12)
	add_child(margin)

	var main_vbox := VBoxContainer.new()
	main_vbox.add_theme_constant_override("separation", 10)
	margin.add_child(main_vbox)

	var title := Label.new()
	title.text = "Custom Battle Setup"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 20)
	main_vbox.add_child(title)

	var teams_hbox := HBoxContainer.new()
	teams_hbox.add_theme_constant_override("separation", 24)
	main_vbox.add_child(teams_hbox)
	for army in armies:
		army.changed.connect(_on_army_changed)
		teams_hbox.add_child(army)
	main_vbox.add_child(ground)

	_start_btn.text = "⚔ Start Custom Battle"
	_start_btn.custom_minimum_size = Vector2(200, 40)
	_start_btn.pressed.connect(_on_start_pressed)
	main_vbox.add_child(_start_btn)


## A battle with one side already empty ends on its very first tick (Battle._check_victory
## sees that side never had anything in play) -- disable the button rather than let the
## player start a battle that instantly declares victory/defeat with no explanation.
func _on_army_changed() -> void:
	_start_btn.disabled = armies.any(func(army: RosterColumn) -> bool: return army.roster().is_empty())


func _on_start_pressed() -> void:
	start_battle_requested.emit(armies[0].roster(), armies[1].roster(),
			armies[0].faction, armies[1].faction, ground.picked())
