class_name WingsSent
extends RefCounted
## The units a general who means to envelop has sent round the end of the enemy's line, while the rest of
## his men hold it in front. He sends them once in a battle; whom he sent, and to which hand, stands until
## they have fallen on, whatever he thinks of next. The first unit's officer leads and the others follow in
## his track (RoundTheFlank); should he fall or his men run, the next takes the lead, and men who rally come
## last. None of them is held back as a reserve meanwhile.
##
## Of those on the side they are sent to he takes the furthest out: horse if there are any, else foot (who
## could not keep up with horse), and no archers.
##
## Two forms, each named (a doctrine's "envelop_wings"):
## - ONE_WING goes round one end, as the Spartan right did at the Nemea (Xenophon, Hellenica 4.2.19-21).
##   The side with more horse goes, else the one with less ground to cover, else the right.
## - BOTH_WINGS goes round both, as Hannibal's Africans closed on both flanks at Cannae (Polybius 3.115).

const ONE_WING := "one"
const BOTH_WINGS := "both"
## The part of the line sent in each wing, where a doctrine does not say ("wing_share").
const WING_SHARE := 1.0 / 3.0
## The fewest units left to hold the enemy in front: one alone would have nobody to work with.
const MIN_HOLDING := 2

var wings: Array = []   # {"uids": those on their way, the leader first, "in": those at blows, "task": his directive}


## Take the general's `decision` for this tick (General.decide_army) and give {uid: directive} for the
## units on their way round. They are taken out of its groups, and once fallen on form one of their own.
func directives(decision: Dictionary, known: Array, doctrine: Dictionary, field: Rect2) -> Dictionary:
	if wings.is_empty() and decision["plan"] == General.PLAN_ENVELOP:
		wings = chosen(LineOfFoes.standing(decision["active_units"]), known, doctrine, field)
	var out: Dictionary = {}
	var roster: Array = decision["active_units"] + decision["reserve_units"]
	for wing: Dictionary in wings:
		var at_blows: Array = []
		var before: int = -1
		for uid: int in wing["uids"] + wing["in"]:
			for u: Unit in roster.filter(func(a: Unit) -> bool: return a.uid == uid):
				for others: Array in decision["groups"] + [decision["reserve_units"]]:
					others.erase(u)
				if wing["uids"].has(uid) and u.state in [Unit.State.FIGHTING, Unit.State.ROUTING]:
					wing["uids"].erase(uid)
					wing["in" if u.state == Unit.State.FIGHTING else "uids"].append(uid)
				if wing["in"].has(uid):
					at_blows.append(u)
				elif u.state != Unit.State.ROUTING:
					out[uid] = (wing["task"] as Dictionary).merged({"ward_uid": before})
					before = uid
		if not at_blows.is_empty():
			decision["groups"].append(at_blows)
	return out


## The wings to send of `active`; none if too few would hold or no way is open, one of both if one way is.
static func chosen(active: Array, known: Array, doctrine: Dictionary, field: Rect2,
		holding: int = MIN_HOLDING) -> Array:
	var ahead: Vector2 = LineOfFoes.front_of(active, General._team_advance_axis(active, known))
	var sides: int = 2 if doctrine.get("envelop_wings", ONE_WING) == BOTH_WINGS else 1
	var most: int = (active.size() - holding) / sides
	var share: float = float(doctrine.get("wing_share", WING_SHARE))
	if ahead == Vector2.ZERO or most < 1 or share <= 0.0:
		return []
	most = clampi(roundi(active.size() * share), 1, most)
	var found: Array = []
	for out: Vector2 in [Vector2(-ahead.y, ahead.x), Vector2(ahead.y, -ahead.x)]:   # the right, then the left
		var wing: Dictionary = _on_side(active, known, doctrine, field, ahead, out, most)
		if not wing.is_empty():
			found.append(wing)
	if sides == 1 and found.size() == 2:
		var second: bool = found[1]["horse"] > found[0]["horse"] or found[1]["horse"] == found[0]["horse"] \
				and found[1]["way"] < found[0]["way"] - 1.0   # 1 wu: as good as level
		return [found[1 if second else 0]]
	return found


static func _on_side(active: Array, known: Array, doctrine: Dictionary, field: Rect2,
		ahead: Vector2, out: Vector2, most: int) -> Dictionary:
	var from: float = General._centroid(active).dot(ahead)
	var line: Array = LineOfFoes.of(known, active[0].team, ahead, from)
	var middle: float = General._centroid(active).dot(out)
	# Not those at blows, nor so near the enemy's front that they would cross it at arm's length.
	var men: Array = active.filter(func(u: Unit) -> bool: return u.position.dot(out) > middle \
			and not u.is_ranged and u.state in [Unit.State.IDLE, Unit.State.MOVING] \
			and u.position.dot(ahead) <= RoundTheFlank.before(u, line, ahead))
	var horse: Array = men.filter(func(u: Unit) -> bool: return u.is_cavalry)
	men = men if horse.is_empty() else horse
	if men.is_empty():
		return {}
	men.sort_custom(func(a: Unit, b: Unit) -> bool: return a.position.dot(out) > b.position.dot(out))
	men = men.slice(0, most)
	var last: Unit = LineOfFoes.end_of(line, out)   # whose end he must pass
	var end: float = LineOfFoes.reach([last], out)
	if LineOfFoes.furthest_out(men[0], last, out, ahead, RoundTheFlank.before(men[0], line, ahead), field) \
			< end + men[0].tier_half_extents().x + RoundTheFlank.BERTH + RoundTheFlank.SHIFT:
		return {}
	var onto: String = RoundTheFlank.ONTO_FLANK if horse.is_empty() else RoundTheFlank.ONTO_REAR
	return {"uids": men.map(func(u: Unit) -> int: return u.uid), "in": [], "horse": mini(horse.size(), most),
			"way": end - men[0].position.dot(out), "task": {"type": RoundTheFlank.DIRECTIVE,
			"onto": doctrine.get("envelop_onto", onto), "field": field, "from": from,
			"out_x": out.x, "out_y": out.y, "ahead_x": ahead.x, "ahead_y": ahead.y}}
