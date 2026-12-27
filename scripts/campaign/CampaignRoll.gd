extends RefCounted
## The muster roll of one side of a campaign clash: which unit on the field is which regiment
## of its army, and what became of each. A regiment that breaks and gets clear of the field is
## not lost: its men come back to the army. Only men who fell on the field are gone.

const CampaignArmyRef = preload("res://scripts/campaign/CampaignArmy.gd")

var _army: Array
var _units: Array[Unit] = []
var _escaped: Dictionary = {}   # the regiment as it left the field, by its place in the army


## `army` is the whole army of that side, and `units` those of its regiments that deployed,
## in the army's order. The rest stood in reserve.
func _init(army: Array, units: Array[Unit]) -> void:
	_army = army
	_units = units
	for i in range(units.size()):
		units[i].escaped.connect(_on_escaped.bind(i))


func _on_escaped(i: int) -> void:
	_escaped[i] = _as_it_is(i)


## The army as the battle leaves it, without the regiments that were destroyed.
func army_now() -> Array:
	var out: Array = []
	for i in range(_army.size()):
		if i >= _units.size():
			out.append(_army[i].duplicate())
		elif _escaped.has(i):
			out.append(_escaped[i])
		elif is_instance_valid(_units[i]) and _units[i].state != Unit.State.DEAD and _units[i].soldiers > 0:
			out.append(_as_it_is(i))
	return out


## Regiment `i` with its unit's men and morale. Men who ran have the morale of men who have
## stopped running, as a unit that rallies on the field has, and all who come through a fight
## have learnt from it.
func _as_it_is(i: int) -> Dictionary:
	var u: Unit = _units[i]
	return CampaignArmyRef.regiment(_army[i]["type"], u.soldiers, maxf(u.morale, Unit.RALLY_MORALE),
			CampaignArmyRef.hardened(float(_army[i]["training"])))
