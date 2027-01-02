class_name GroundChoice
extends HBoxContainer
## Where a custom battle is fought: what kind of country lies between the armies, and how far
## apart they draw up.

const CountryRef = preload("res://scripts/Country.gd")
const BattleRef = preload("res://scripts/Battle.gd")
const WorldScaleRef = preload("res://scripts/WorldScale.gd")
const DistanceLegendRef = preload("res://scripts/DistanceLegend.gd")

const AS_USUAL := ""   ## the standard battlefield, with its one wood and its hill
const GAPS_M: Array[float] = [40.0, 80.0, 150.0]   ## beside the usual one, which comes first

var _country := OptionButton.new()
var _gap := OptionButton.new()


func _init(gaps_m: Array[float] = GAPS_M) -> void:
	_offer(_country, "Standard battlefield", AS_USUAL)
	for kind: String in CountryRef.table()["countries"]:
		_offer(_country, CountryRef.display_name(kind), kind)
	var lines: Array = BattleRef.SPAWN_LINE_YS
	_offer(_gap, "%d m apart" % roundi(DistanceLegendRef.metres_for_world(
			lines[1] - lines[0], WorldScaleRef.WU_PER_M)), 0.0)
	for gap_m in gaps_m:
		_offer(_gap, "%d m apart" % roundi(gap_m), gap_m)


func _ready() -> void:
	add_theme_constant_override("separation", 12)
	alignment = BoxContainer.ALIGNMENT_CENTER
	for part: Array in [["Ground", _country], ["Armies", _gap]]:
		var label := Label.new()
		label.text = part[0]
		add_child(label)
		add_child(part[1])


func pick(kind: String, gap_m: float) -> void:
	_country.select(_index_of(_country, kind))
	_gap.select(_index_of(_gap, gap_m))


## What was picked, as Battle reads it (CustomMatchup.ground). Whatever is left as usual is left out.
## Each call deals the country anew.
func picked() -> Dictionary:
	var out: Dictionary = {}
	if _country.get_selected_metadata() != AS_USUAL:
		out["country"] = _country.get_selected_metadata()
		out["country_seed"] = randi()
	if _gap.get_selected_metadata() > 0.0:
		out["deployment_gap_m"] = _gap.get_selected_metadata()
	return out


static func _offer(option: OptionButton, text: String, value: Variant) -> void:
	option.add_item(text)
	option.set_item_metadata(option.item_count - 1, value)


## Where `value` stands among those on offer, and the usual one when it is not.
static func _index_of(option: OptionButton, value: Variant) -> int:
	for i in range(option.item_count):
		if option.get_item_metadata(i) == value:
			return i
	return 0
