class_name RosterColumn
extends VBoxContainer
## One side's army on the custom battle screen: its faction, how many regiments of each of the
## faction's units it fields, and what that comes to.

signal changed

const FactionRef = preload("res://scripts/Faction.gd")
const CampaignArmyRef = preload("res://scripts/campaign/CampaignArmy.gd")

## The most regiments of one unit that a player may pick. The army as a whole has no limit.
const MOST_OF_A_UNIT := 40

var faction: int
var heading: String
var most_of_a_unit: int
var _faction_option := OptionButton.new()
var _rows := VBoxContainer.new()
var _total := Label.new()
var _counts: Dictionary = {}   # roster name -> SpinBox, in the faction's own order


func _init(title: String, first_faction: int, most: int = MOST_OF_A_UNIT) -> void:
	heading = title
	faction = first_faction
	most_of_a_unit = most


func _ready() -> void:
	custom_minimum_size = Vector2(280, 0)
	var label := Label.new()
	label.text = heading
	label.add_theme_font_size_override("font_size", 14)
	add_child(label)
	for id in FactionRef.ALL_TYPES:
		_faction_option.add_item(FactionRef.get_faction_name(id), id)
	_faction_option.select(faction)
	_faction_option.item_selected.connect(pick_faction)
	add_child(_faction_option)
	add_child(_rows)
	add_child(_total)
	pick_faction(faction)


## Take the side's units from `id`'s roster, one regiment of each.
func pick_faction(id: int) -> void:
	faction = id
	_counts.clear()
	for row in _rows.get_children():
		row.queue_free()
	for unit_name: String in FactionRef.get_roster(id):
		_add_row(unit_name)
	_show_total()


func set_count(unit_name: String, count: int) -> void:
	_counts[unit_name].value = count


## The regiments picked, by roster name: all of one unit, then all of the next.
func roster() -> Array[String]:
	var out: Array[String] = []
	for unit_name: String in _counts:
		for i in range(int(_counts[unit_name].value)):
			out.append(unit_name)
	return out


func _add_row(unit_name: String) -> void:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = unit_name
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	var count := SpinBox.new()
	count.max_value = most_of_a_unit
	count.value = 1
	count.value_changed.connect(func(_v: float) -> void: _show_total())
	row.add_child(count)
	_rows.add_child(row)
	_counts[unit_name] = count


func _show_total() -> void:
	var picked: Array[String] = roster()
	var men: int = 0
	for unit_name in picked:
		men += CampaignArmyRef.TYPES[FactionRef.get_unit_type(unit_name)]["men"]
	_total.text = "%d %s, %s" % [picked.size(), "regiment" if picked.size() == 1 else "regiments",
			CampaignArmyRef.count_label(men)]
	changed.emit()
