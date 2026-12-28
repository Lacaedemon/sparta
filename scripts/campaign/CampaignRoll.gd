extends RefCounted
## The muster roll of one side of a campaign clash: which units on the field hold the men of
## which regiment of its army, and what became of each. A regiment that breaks and gets clear of
## the field is not lost: its men come back to the army. Only men who fell on the field are gone.
## Men who were merged into another regiment for the battle go back to their own after it.

const CampaignArmyRef = preload("res://scripts/campaign/CampaignArmy.gd")

var _army: Array
var _deployed: int
var _learnt: float
# By unit, the share of its men that is of each regiment, by that regiment's place in the army.
var _shares: Dictionary = {}
# [place in the army, men, morale] of the men who got clear of the field.
var _escaped: Array = []


## `army` is the whole army of that side, and `units` those of its regiments that deployed,
## in the army's order. The rest stood in reserve. `learnt` is as CampaignArmy.hardened has it.
func _init(army: Array, units: Array[Unit], learnt: float = CampaignArmyRef.LEARNT_IN_A_FIGHT) -> void:
	_army = army
	_deployed = units.size()
	_learnt = learnt
	for i in range(_deployed):
		_enter(units[i], {i: 1.0})


func _enter(u: Unit, shares: Dictionary) -> void:
	_shares[u] = shares
	u.escaped.connect(func() -> void: _escaped.append_array(_left_of(u)))
	u.pooling.connect(_on_pooling.bind(u))


## The men fallen before two units became one are each unit's own. After it, men fall alike.
func _on_pooling(other: Unit, host: Unit) -> void:
	var total: float = host.soldiers + other.soldiers
	var shares: Dictionary = {}
	for u: Unit in [host, other]:
		for i: int in _shares[u]:
			shares[i] = shares.get(i, 0.0) + _shares[u][i] * u.soldiers / total
	_shares[host] = shares


## Enters `part`, split off from `parent`, if `parent` is on this roll.
func split_off(part: Unit, parent: Unit) -> void:
	if _shares.has(parent):
		_enter(part, _shares[parent])


## The army as the battle leaves it, without the regiments that were destroyed. All who come
## through a fight have learnt from it.
func army_now() -> Array:
	var left: Array = _escaped.duplicate()
	for u: Variant in _shares:
		if is_instance_valid(u) and u.state != Unit.State.DEAD:
			left.append_array(_left_of(u))
	var out: Array = []
	for i in range(_deployed):
		var men: int = 0
		var morale: float = 0.0
		for part: Array in left:
			if part[0] == i:
				men += part[1]
				morale += part[1] * part[2]
		if men > 0:
			out.append(CampaignArmyRef.regiment(_army[i]["type"], men, morale / men,
					CampaignArmyRef.hardened(float(_army[i]["training"]), _learnt)))
	return out + _army.slice(_deployed).duplicate(true)


## The men of `u`, regiment by regiment as _escaped has them, no man lost to rounding. Men who
## ran have the morale of men who have stopped running, as a unit that rallies on the field has.
func _left_of(u: Unit) -> Array:
	var out: Array = []
	var share: float = 0.0
	var counted: int = 0
	for i: int in _shares[u]:
		share += _shares[u][i]
		var men: int = roundi(u.soldiers * share) - counted
		counted += men
		out.append([i, men, maxf(u.morale, Unit.RALLY_MORALE)])
	return out
