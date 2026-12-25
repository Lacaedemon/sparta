class_name OrderDispatch
extends RefCounted
## The orders on their way from each general to his units, and when each arrives. Battle hands it
## every order as it is given and carries out what it returns; it writes nothing on a unit itself.

var rules: Dictionary = {}            # OrderCarriage.parse's shape
var posts: Dictionary = {}            # team -> where its general stands
var terrain: Array = []               # the battle's terrain patches, which can stop a signal
var carried: Array = []               # orders on their way, in the order given
var _next_seq: int = 0
var _standing := OrderStanding.new()


func _init(p_rules: Dictionary, p_terrain: Array = []) -> void:
	rules = p_rules
	terrain = p_terrain


func reading() -> int:
	return int(rules["reading"])


## Send one parcel (OrderParcel.split's shape) out from `team`'s general to each unit it is for.
## `signalled` is whether a call or a flag can say it. `own` is the team's units still in hand.
func send(parcel: Dictionary, team: int, signalled: bool, own: Array) -> void:
	var bearers: Array = []
	for uid in parcel["to"]:
		var bearer: Dictionary = OrderBearer.make(int(uid), _means(signalled), posts[team])
		var unit: Unit = OrderBearer._found(own, int(uid))
		if signalled and unit != null and _by_signal():
			SignalReach.settle(bearer, unit, rules, terrain)
		bearers.append(bearer)
	carried.append({"seq": _next_seq, "team": team, "friend": int(parcel.get("friend", -1)),
			"cmd": parcel["cmd"], "bearers": bearers})
	_next_seq += 1


## A trumpet or a flag that cannot say the order gives way to a rider.
func _means(signalled: bool) -> int:
	return OrderCarriage.Reading.RIDER if _by_signal() and not signalled else reading()


func _by_signal() -> bool:
	return reading() == OrderCarriage.Reading.TRUMPET or reading() == OrderCarriage.Reading.FLAG


## Take every order on by `delta` seconds. Returns those whose men now all have the word, in the order
## given, less those that no longer hold. `by_uid` finds a unit; `own` gives a team's units in hand.
func step(delta: float, by_uid: Callable, own: Callable) -> Array:
	var due: Array = []
	var still: Array = []
	for order: Dictionary in carried:
		var line: Array = own.call(int(order["team"]))
		var on_the_way: Array = []
		for bearer: Dictionary in order["bearers"]:
			var unit: Unit = by_uid.call(int(bearer["uid"]))
			if unit != null and unit.state != Unit.State.DEAD \
					and not OrderBearer.step(bearer, unit, line, rules, delta):
				on_the_way.append(bearer)
		order["bearers"] = on_the_way
		if on_the_way.is_empty():
			due.append(order)
		else:
			still.append(order)
	carried = still
	return due.filter(func(order: Dictionary) -> bool: return _standing.holds(order, by_uid))


## The last order about `matter` (OrderStanding.settles) still on its way to `uid`, or not yet sent off
## (`waiting`, commands). Empty when there is none. A general who asks for one file more means one more
## than he asked for last, not one more than the men, who have not heard yet, still stand in.
func last_sent(uid: int, matter: String, waiting: Array) -> Dictionary:
	var cmds: Array = []
	for order: Dictionary in carried:
		if not order["cmd"].has("directive") and not _standing.lapsed(order, uid, matter):
			cmds.append(order["cmd"])
	cmds += waiting
	cmds.reverse()
	for cmd: Dictionary in cmds:
		if cmd["units"].has(uid) and OrderStanding.settles(cmd).has(matter):
			return cmd
	return {}


func to_snapshot_dict() -> Dictionary:
	return {"posts": posts.duplicate(), "carried": carried.duplicate(true), "next_seq": _next_seq,
			"standing": _standing.to_snapshot_dict()}


func apply_snapshot_dict(d: Dictionary) -> void:
	posts = (d["posts"] as Dictionary).duplicate()
	carried = (d["carried"] as Array).duplicate(true)
	_next_seq = int(d["next_seq"])
	_standing.apply_snapshot_dict(d["standing"])
