class_name OfficersView
extends RefCounted
## What each of the enemy's officers knows of the foe, under fog where orders travel by messenger: whom
## he has in his own sight, and whom his general's last word told him of. A foe that only some other
## unit sees is nothing to him until word comes. The general's own share of this is WordToGeneral's.
##
## Of a foe he was told of he keeps track as long as any of his side sees that foe: how far a man's
## last news of a foe goes stale is not modelled.

var told: Dictionary = {}   # uid of the officer's unit -> {uid of a foe he was told of: true}
var on_the_way: Dictionary = {}   # uid -> true, while news of the foe alone rides to him
var opened: bool = false   # whether they have what was in view as the fog came on (or the battle opened)


## Word comes to the officer of unit `uid`, and with it the `foes` (uids) his general knew of as he sent it.
func hear(uid: int, foes: Array) -> void:
	var of: Dictionary = {}
	for foe in foes:
		of[int(foe)] = true
	told[uid] = of
	on_the_way.erase(uid)


## Of `all_units`, what all of his side see, those `u`'s officer knows of: his friends, and the foes above.
## `sees` is func(u: Unit, other: Unit) -> bool, whether `u` has `other` in its own sight.
func of(u: Unit, all_units: Array, sees: Callable) -> Array:
	var heard: Dictionary = told.get(u.uid, {})
	return all_units.filter(func(o: Unit) -> bool:
		return o.team == u.team or heard.has(o.uid) or sees.call(u, o))


## Those of `units` to whom the general now sends news of the foes he knows of, and no more: officers left
## to do as they see fit (no directive in `held` or `sent`) who know of no foe among `all_units`.
func to_be_told(units: Array, held: Dictionary, sent: Dictionary, all_units: Array, sees: Callable) -> Array:
	var out: Array = units.filter(func(u: Unit) -> bool:
		return held.get(u.uid, {}).is_empty() and sent.get(u.uid, {}).is_empty() \
				and not on_the_way.has(u.uid) and foes_in(of(u, all_units, sees), u.team).is_empty())
	for u: Unit in out:
		on_the_way[u.uid] = true
	return out


## The uids of the foes of `team` among `known`.
static func foes_in(known: Array, team: int) -> Array:
	return known.filter(func(o: Unit) -> bool: return o.team != team).map(func(o: Unit) -> int: return o.uid)


func to_snapshot_dict() -> Dictionary:
	return {"told": told.duplicate(true), "on_the_way": on_the_way.duplicate(), "opened": opened}


func apply_snapshot_dict(d: Dictionary) -> void:
	told = (d["told"] as Dictionary).duplicate(true)
	on_the_way = (d["on_the_way"] as Dictionary).duplicate()
	opened = bool(d["opened"])
