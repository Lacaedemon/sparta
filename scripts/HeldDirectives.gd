class_name HeldDirectives
extends RefCounted
## What each of the enemy's unit leaders was last told by his general, and acts on until told
## otherwise. The general makes up his mind afresh each time he looks (General, Subcommander); his
## leaders hear of it when the messenger comes. What they see for themselves they act on at once. The
## plan the battle opens with was settled beforehand, so every leader has it from the start.

var held: Dictionary = {}   # uid -> the directive its leader has
var sent: Dictionary = {}   # uid -> the directive last sent to him
var opened: bool = false


## Take in the general's directives for `units`. Returns {uid: directive} for those to send word to: a
## changed mind goes out once the rider before it has got there. He says nothing to a unit
## busy at a task (_busy); to one that stands free, saying nothing is itself word: go on as you see fit.
func changed(units: Array, directives: Dictionary, moved: float) -> Dictionary:
	var out: Dictionary = {}
	for u: Unit in units:
		var now: Dictionary = directives.get(u.uid, {})
		if opened and not directives.has(u.uid) and _busy(u, sent.get(u.uid, {})):
			continue
		if not opened:
			held[u.uid] = now
			sent[u.uid] = now
		elif held.get(u.uid, {}) == sent.get(u.uid, {}) and differs(sent.get(u.uid, {}), now, moved):
			sent[u.uid] = now
			out[u.uid] = now
	opened = true
	return out


## Whether `u`, last told `told`, is at a task its general would leave it to: a fight, a chase, a relief,
## or guarding a friend who is still in his. Not a unit told to fall back, who would go on doing so.
static func _busy(u: Unit, told: Dictionary) -> bool:
	if String(told.get("type", "")) == SkirmisherScreen.DIRECTIVE_WITHDRAW:
		return false
	var doing: int = -1 if u.current_order == null else int(u.current_order.type)
	return u.state == Unit.State.FIGHTING or UnitLeader.is_chasing_live_target(u) \
			or doing == Order.Type.RELIEF or doing == Order.Type.REINFORCE \
			or (u.support_target != null and u.support_target.state == Unit.State.FIGHTING)


## Whether `b` asks for something else than `a`: another task, another man to support, or a mark more
## than `moved` world units away.
static func differs(a: Dictionary, b: Dictionary, moved: float) -> bool:
	if a.get("type", "") != b.get("type", "") or a.get("ward_uid", -1) != b.get("ward_uid", -1):
		return true
	return _mark(a).distance_to(_mark(b)) > moved


## The point `directive` names, on the field or, for one who follows a friend, off that friend.
static func _mark(directive: Dictionary) -> Vector2:
	return Vector2(directive.get("x", directive.get("from_x", 0.0)),
			directive.get("y", directive.get("from_y", 0.0)))


func to_snapshot_dict() -> Dictionary:
	return {"held": held.duplicate(true), "sent": sent.duplicate(true), "opened": opened}


func apply_snapshot_dict(d: Dictionary) -> void:
	held = (d["held"] as Dictionary).duplicate(true)
	sent = (d["sent"] as Dictionary).duplicate(true)
	opened = bool(d["opened"])
