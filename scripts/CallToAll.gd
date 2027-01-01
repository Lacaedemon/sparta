class_name CallToAll
extends RefCounted
## A trumpet call that every unit in earshot obeys, whoever it was meant for
## (OrderCarriage.Reading.TRUMPET_TO_ALL). At Gergovia Caesar had the recall sounded: the legion with him
## halted, and the others, beyond a wide valley, did not hear it (Gallic War 7.47).
##
## Each unit's own trumpeter takes the call up, so it goes round a hill from unit to unit. A company has
## its own trumpeter, beside its herald and its signalman (Asclepiodotus, Tactics 2.9 and 6.3). That he
## sounds the general's call again for the next is our inference.
##
## The call names nobody: a unit that was not picked out goes in at the foe nearest it, if it sees one. Where
## the call is the signal for what units were told beforehand, all who wait for it do as they were told.


## How long the call sounded at `from` takes to each unit of `own` it reaches, in seconds by uid. A
## trumpeter who hears it sounds it on after "telling_s". Nearest in time first, so each unit hears it as
## early as it can.
static func hearers(from: Vector2, rules: Dictionary, terrain: Array, own: Array) -> Dictionary:
	var heard: Dictionary = {}
	var sooner: Dictionary = {}   # the best found so far for those still to be settled
	var at: Vector2 = from
	var sounded: float = 0.0
	while true:
		for u: Unit in own:
			if not heard.has(u.uid) and SignalReach.reaches(OrderCarriage.Reading.TRUMPET, at, u.position,
					rules, terrain):
				var there: float = sounded + SignalReach.time_to(OrderCarriage.Reading.TRUMPET, at, u.position)
				sooner[u.uid] = minf(there, sooner.get(u.uid, INF))
		var next: Unit = null
		for u: Unit in own:
			if sooner.has(u.uid) and (next == null or sooner[u.uid] < sooner[next.uid]):
				next = u
		if next == null:
			return heard
		heard[next.uid] = sooner[next.uid]
		sooner.erase(next.uid)
		at = next.position
		sounded = heard[next.uid] + float(rules["telling_s"])
	return heard


## What `cmd` says to those of `own` who hear it (`heard`, hearers) and were not picked out for it, as
## OrderParcel.split's parcels. `foe_of` gives the foe a unit would go in at, or null.
static func parcels(cmd: Dictionary, heard: Dictionary, own: Array, foe_of: Callable) -> Array:
	var out: Array = []
	var picked: Array = cmd["units"].map(func(uid) -> int: return int(uid))
	for u: Unit in own:
		if not heard.has(u.uid) or picked.has(u.uid):
			continue
		match int(cmd["target"]):
			OrderParcel.BattleRef.ORDER_DISENGAGE, OrderParcel.BattleRef.ORDER_ON_SIGNAL:
				out.append(_to(u, cmd, {}))
			OrderParcel.BattleRef.ORDER_CANCEL_ONLY:
				for i in range(u.orders.size() - 1, -1, -1):   # halt: it drops all it had to do
					out.append(_to(u, cmd, {"frontage": i, "cancels": OrderParcel.order_name(u, i)}))
			_:
				var foe: Unit = null if u.target_enemy != null or u.state == Unit.State.FIGHTING \
						else foe_of.call(u)
				if foe != null:
					out.append({"cmd": {"units": [u.uid], "x": foe.position.x, "y": foe.position.y,
							"target": foe.uid, "mode": OrderParcel.BattleRef.OrderMode.NORMAL}, "to": [u.uid]})
	return out


static func _to(u: Unit, cmd: Dictionary, changes: Dictionary) -> Dictionary:
	return {"cmd": cmd.duplicate(true).merged({"units": [u.uid]}.merged(changes), true), "to": [u.uid]}


## The unit of `foes` nearest `u`, or null with none.
static func nearest(u: Unit, foes: Array) -> Unit:
	var best: Unit = null
	for foe: Unit in foes:
		if best == null or u.position.distance_squared_to(foe.position) \
				< u.position.distance_squared_to(best.position):
			best = foe
	return best
