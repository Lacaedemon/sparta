class_name SoughtFoe
extends RefCounted
## What a unit does when the foe it was sent against goes out of its side's sight, under fog of war. Its
## leader cannot tell where he has gone, only where he was last seen, so he marches his men there. If
## anyone on his side sees the foe on the way, he goes for him again. If the men come to the place and see
## nobody, the order is done: they halt, or go on to whatever they were to do next.
##
## The march is an ordinary move order at the head of the unit's queue that also names the foe
## (Order.target_uid), so it turns, goes round rock and friends and halts as any march does. Whether a
## commander of a given time went on or halted to send out scouts is not something the sources reached
## settle; this is the sim's reading.


## Once a tick, before `u`'s order is looked at: lose the foe it is after, or find him again.
static func tend(u: Unit) -> void:
	var battle: Node = u._owning_battle
	if battle == null or not battle.has_method("last_seen") or not battle.is_fog_active():
		return
	if is_looking(u):
		var found: Unit = battle.seen_by(u.team, u.current_order.target_uid)
		if found != null:
			_go_for(u, found)
	elif _has_lost(u):
		var entry: Dictionary = battle.contacts_of(u.team).get(u.target_enemy.uid, {})
		_go_and_look(u, entry.get("position", Vector2.INF))
		entry["sent"] = u.uid   # so no other is sent to look (LooksForFoes)


## Whether `u` is on its way to where a foe it has lost was last seen.
static func is_looking(u: Unit) -> bool:
	return u.current_order != null and u.current_order.type == Order.Type.MOVE \
			and u.current_order.target_uid >= 0


## What the panel says of a unit on the march, `travel` being how far and which way it still has to go.
static func told_as(u: Unit, travel: String) -> String:
	var battle: Node = u._owning_battle
	var foe: Unit = battle.unit_by_uid(u.current_order.target_uid) if battle != null and is_looking(u) else null
	return "Moving %s" % travel if foe == null else "Looking for %s, last seen %s" % [foe.unit_name, travel]


## Whether nobody on `u`'s side sees the foe `u` was sent against. Men at blows know whom they fight, and a
## leader after a man of a rout goes by his own eyes (RunnerAhead).
static func _has_lost(u: Unit) -> bool:
	var foe: Unit = u.target_enemy
	if foe == null or foe.state == Unit.State.DEAD or u.state == Unit.State.FIGHTING or u._in_enemy_contact:
		return false
	if u.current_order != null and u.current_order.type != Order.Type.ATTACK:
		return false
	return u._runner_uid != foe.uid and not u._enemy_is_perceived(foe)


static func _go_and_look(u: Unit, place: Vector2) -> void:
	var foe_uid: int = u.target_enemy.uid
	u._interrupt_current_order()
	u.target_enemy = null
	u.has_move_target = false
	if not place.is_finite():   # his side never saw that foe: there is nowhere to go
		u.retire_current_order()
		return
	# At the pace he went after him: a pursuit stance keeps its trot.
	var march: Order = Order.new_move(place, u.order_mode, Unit.GAIT_JOG if u._pursuit_stance() else -1)
	march.target_uid = foe_uid
	_put_first(u, march)
	u._start_promoted_move()


static func _go_for(u: Unit, foe: Unit) -> void:
	var mode: int = u.current_order.order_mode
	u._interrupt_current_order()
	u.has_move_target = false
	u.target_enemy = foe
	_put_first(u, Order.new_attack(foe.uid, mode))


## `order` takes the place of the one `u` is on; those queued behind it stay.
static func _put_first(u: Unit, order: Order) -> void:
	if u.orders.is_empty():
		u.orders.append(order)
	else:
		u.orders[0] = order
	u.current_order = order
