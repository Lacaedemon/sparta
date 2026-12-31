class_name WordToGeneral
extends RefCounted
## News on its way from the units to their general, and what he knows by it: riders brought Parmenio's
## plea to Alexander at Gaugamela (Plutarch, Alexander 33). A unit sends a man when it sees a foe the
## general has not been told of, and when it changes or refuses his order. That every unit sends a rider
## for each is our inference. Its own men act at once on what they see (UnitLeader); only his plans wait.
## What he sees from where he stands, and what was in view as the battle opened (or the fog was turned
## on), he needs no man for.
## A foe that every unit loses sight of he counts on no longer, and is told of afresh when it shows again.

const PerceptionRef = preload("res://scripts/Perception.gd")

var told: Dictionary = {}    # uid -> true: the foes the enemy's general knows of
var riders: Array = []       # plain data: "team", "from" (uid), "at", "wait", and "foes", "say", "ask" or "report"
var opened: bool = false


## Take in the foes `team`'s units see (`seen`, units) from `own`, its general standing at `post`, and
## send word of the new ones. `sees` is func(from: Vector2, reach: float, at: Vector2) -> bool. Returns
## those of `seen` he knows of.
func sight(team: int, own: Array, seen: Array, post: Vector2, sees: Callable) -> Array:
	var now: Dictionary = {}
	var by_man: Dictionary = {}   # uid of the unit that sends -> the foes he tells of
	for foe: Unit in seen:
		if not opened or told.has(foe.uid) or sees.call(post, Unit.DEFAULT_SIGHT_SCALE, foe.position):
			now[foe.uid] = true
		elif not _on_the_way(foe.uid):
			var witness: Unit = _witness(own, foe, sees)
			if witness != null:
				by_man.get_or_add(witness.uid, []).append(foe.uid)
	told = now
	opened = true
	for unit: Unit in own:
		if by_man.has(unit.uid):
			send(team, unit, {"foes": by_man[unit.uid]})
	return seen.filter(func(foe: Unit) -> bool: return told.has(foe.uid))


## `unit` sends a man to `team`'s general with `word`: {"foes": uids}, {"say": text, "who": its name} for the player,
## {"ask": true} where its officer asks for help (CallsForHelp), or
## {"report": [requested, granted, reason]}, an OrderOutcomeReport's.
func send(team: int, unit: Unit, word: Dictionary) -> void:
	riders.append({"team": team, "from": unit.uid, "at": unit.position, "wait": -1.0}.merged(word))


## Take every rider on by `delta` seconds towards his general (`posts`, by team). Returns the
## riders whose "say", "ask" or "report" has been told; foes told of are kept in `told`.
func step(delta: float, posts: Dictionary, rules: Dictionary) -> Array:
	var heard: Array = []
	var still: Array = []
	for rider: Dictionary in riders:
		if float(rider["wait"]) < 0.0:
			var post: Vector2 = posts[int(rider["team"])]
			rider["at"] = OrderBearer.ride(rider["at"], post, float(rules["rider_speed"]), 0.0, delta)
			if rider["at"].distance_to(post) <= float(rules["shout"]):
				rider["wait"] = float(rules["telling_s"])
			still.append(rider)
			continue
		rider["wait"] = float(rider["wait"]) - delta
		if rider["wait"] > 0.0:
			still.append(rider)
		elif rider.has("foes"):
			for uid in rider["foes"]:
				told[int(uid)] = true
		else:
			heard.append(rider)
	riders = still
	return heard


func _on_the_way(uid: int) -> bool:
	return riders.any(func(r: Dictionary) -> bool: return r.has("foes") and r["foes"].has(uid))


## The unit nearest `foe` among those that see it. Of two as near, the one with the lower uid.
static func _witness(own: Array, foe: Unit, sees: Callable) -> Unit:
	var best: Unit = null
	for u: Unit in own:
		if not sees.call(u.position, PerceptionRef.observer_range(u), foe.position):
			continue
		var by: float = u.position.distance_squared_to(foe.position)
		var least: float = INF if best == null else best.position.distance_squared_to(foe.position)
		if by < least or (by == least and u.uid < best.uid):
			best = u
	return best


func to_snapshot_dict() -> Dictionary:
	return {"told": told.duplicate(), "riders": riders.duplicate(true), "opened": opened}


func apply_snapshot_dict(d: Dictionary) -> void:
	told = (d["told"] as Dictionary).duplicate()
	riders = (d["riders"] as Array).duplicate(true)
	opened = bool(d["opened"])
