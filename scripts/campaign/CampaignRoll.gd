extends RefCounted
## The muster roll of one side of a campaign clash: which units on the field are which regiment
## of its army, and what became of each. A regiment that breaks and gets clear of the field is
## not lost: its men come back to the army. Only men who fell on the field are gone.

const CampaignArmyRef = preload("res://scripts/campaign/CampaignArmy.gd")

var _army: Array
var _learnt: float
# By place in the army, the units that are that regiment (itself, and any it left behind as a
# rearguard), and [men, morale] of those of them that got clear of the field.
var _units: Array = []
var _escaped: Array = []


## `army` is the whole army of that side, and `units` those of its regiments that deployed,
## in the army's order. The rest stood in reserve. `learnt` is as CampaignArmy.hardened has it.
func _init(army: Array, units: Array[Unit], learnt: float = CampaignArmyRef.LEARNT_IN_A_FIGHT) -> void:
	_army = army
	_learnt = learnt
	for i in range(units.size()):
		_units.append([])
		_escaped.append([])
		_enter(units[i], i)


func _enter(u: Unit, i: int) -> void:
	_units[i].append(u)
	u.escaped.connect(func() -> void: _escaped[i].append(_left_of(u)))


## Enters `part`, split off from `parent`, with the regiment that `parent` is of, if it is on
## this roll.
func split_off(part: Unit, parent: Unit) -> void:
	for i in range(_units.size()):
		if _units[i].has(parent):
			_enter(part, i)
			return


## The army as the battle leaves it, without the regiments that were destroyed. All who come
## through a fight have learnt from it.
func army_now() -> Array:
	var out: Array = []
	for i in range(_army.size()):
		if i >= _units.size():
			out.append(_army[i].duplicate())
			continue
		var left: Array = _escaped[i].duplicate()
		for u: Variant in _units[i]:
			if is_instance_valid(u) and u.state != Unit.State.DEAD:
				left.append(_left_of(u))
		var men: int = 0
		var morale: float = 0.0
		for part: Array in left:
			men += part[0]
			morale += part[0] * part[1]
		if men > 0:
			out.append(CampaignArmyRef.regiment(_army[i]["type"], men, morale / men,
					CampaignArmyRef.hardened(float(_army[i]["training"]), _learnt)))
	return out


## The men of `u` and their morale. Men who ran have the morale of men who have stopped
## running, as a unit that rallies on the field has.
func _left_of(u: Unit) -> Array:
	return [u.soldiers, maxf(u.morale, Unit.RALLY_MORALE)]
