class_name LooksForFoes
extends RefCounted
## What a side's officers do about foes it has lost sight of, under fog of war. Of those its officers know
## of, each is looked for by one unit: the nearest that stands with nothing to do and no word from its
## general. It marches to where the foe was last seen (SoughtFoe), and once it, or anyone on its side, sees
## him, the others go for him too. Where it finds nobody, nobody is sent again until he is seen anew.
##
## Works on the side's own table of last-known places (Perception.record_contacts), and keeps in each entry
## who was sent ("sent") and that the place was found empty ("empty"). Seeing the foe writes the entry afresh.


## The marches to give now: [{"unit": Unit, "foe": uid, "place": Vector2}]. `idle` are the units with
## nothing to do, `contacts` the side's table and `seen` the foes it sees now (uid -> true).
## `knows` is func(u: Unit, foe_uid: int) -> bool, whether `u`'s officer has word of that foe, and
## `by_uid` func(uid: int) -> Unit, null for one no longer on the field.
static func sent(idle: Array, contacts: Dictionary, seen: Dictionary, knows: Callable, by_uid: Callable) -> Array:
	var out: Array = []
	var free: Array = idle.duplicate()
	for foe in contacts:
		var entry: Dictionary = contacts[foe]
		if seen.has(foe) or entry.has("empty") or _on_its_way(entry, foe, by_uid):
			continue
		var place: Vector2 = entry["position"]
		var nearest: Unit = null
		for u: Unit in free:
			if knows.call(u, foe) and (nearest == null or u.position.distance_squared_to(place) \
					< nearest.position.distance_squared_to(place)):
				nearest = u
		if nearest != null:
			free.erase(nearest)
			entry["sent"] = nearest.uid
			out.append({"unit": nearest, "foe": foe, "place": place})
	return out


## Whether a unit is still on its way to where `foe` was last seen, or has been there. One that was called
## off, broke or fell on the way leaves the look to another.
static func _on_its_way(entry: Dictionary, foe: int, by_uid: Callable) -> bool:
	if not entry.has("sent"):
		return false
	var u: Unit = by_uid.call(entry["sent"])
	if u != null and SoughtFoe.is_looking(u) and u.current_order.target_uid == foe:
		return true
	if u != null and u.current_order == null and u.state == Unit.State.IDLE:
		entry["empty"] = true   # he halted there
		return true
	entry.erase("sent")
	return false


## Drop from `contacts` those who left the field, dead or fled, in full view: seen the tick before `tick`
## and not among `units`, those on the field now. Of one who fell unseen the side goes on believing what it last saw.
static func forget_fallen(contacts: Dictionary, tick: int, units: Array) -> void:
	var here: Dictionary = {}
	for u: Unit in units:
		here[u.uid] = true
	for foe in contacts.keys():
		if int(contacts[foe]["tick"]) >= tick - 1 and not here.has(foe):
			contacts.erase(foe)
