class_name OrderDispatch
extends RefCounted
## The orders on their way from each general to his units, and when each arrives. Battle hands it
## every order as it is given and carries out what it returns; it writes nothing on a unit itself.

var rules: Dictionary = {}            # OrderCarriage.parse's shape
var posts: Dictionary = {}            # team -> where its general stands
var terrain: Array = []               # the battle's terrain patches, which can stop a signal
var carried: Array = []               # orders on their way, in the order given
var quiet: bool = false               # whether no unit fights as an order is given: a call carries farther
var _next_seq: int = 0
var _standing := OrderStanding.new()


func _init(p_rules: Dictionary, p_terrain: Array = []) -> void:
	rules = p_rules
	terrain = p_terrain


func reading() -> int:
	return int(rules["reading"])


## Send one parcel (OrderParcel.split's shape) out from `team`'s general to each unit it is for.
## `signals` are the readings of OrderCarriage, a call and a flag, that can say it, the one he would
## rather use first. `own` is the team's units still in hand. `heard` is how long a call to all takes to
## each unit that hears it (hearers), by uid.
func send(parcel: Dictionary, team: int, signals: Array, own: Array, heard: Dictionary = {}) -> void:
	var bearers: Array = []
	for uid in parcel["to"]:
		var unit: Unit = OrderBearer._found(own, int(uid))
		var by: int = OrderCarriage.Reading.TRUMPET if heard.has(uid) \
				else _means(unit, posts[team], signals)
		var bearer: Dictionary = OrderBearer.make(int(uid), by, posts[team])
		if heard.has(uid):
			bearer["wait"] = heard[uid]
		elif SignalReach.is_signal(by):
			bearer["wait"] = SignalReach.time_to(by, posts[team], unit.position)
		bearers.append(bearer)
	carried.append({"seq": _next_seq, "team": team, "friend": int(parcel.get("friend", -1)),
			"cmd": parcel["cmd"], "bearers": bearers})
	_next_seq += 1


## How the order goes from the general at `from` to `unit`. A trumpet or a flag that cannot say it, or
## does not reach the men, gives way to a rider. A general who uses every means he has takes the first
## signal that does both, then tells an officer within a shout himself, and sends a rider to the rest.
func _means(unit: Unit, from: Vector2, signals: Array) -> int:
	var every: bool = reading() == OrderCarriage.Reading.ALL_MEANS
	var way: int = OrderCarriage.Reading.TRUMPET if reading() == OrderCarriage.Reading.TRUMPET_TO_ALL \
			else reading()
	if not every and not SignalReach.is_signal(way):
		return way
	if unit == null:
		return OrderCarriage.Reading.RIDER
	for signal_by: int in signals:
		if (every or signal_by == way) \
				and SignalReach.reaches(signal_by, from, unit.position, _carrying(), terrain):
			return signal_by
	if every and OrderBearer.gap_to(from, unit) <= float(rules["shout"]):
		return OrderCarriage.Reading.WORD_ALONG_LINE
	return OrderCarriage.Reading.RIDER


## The rules, with the distance a call carries as it is now.
func _carrying() -> Dictionary:
	return rules.merged({"earshot": float(rules["earshot"]) * float(rules["quiet_times"])}, true) if quiet \
			else rules


## Who of `own` hears a call `team`'s general sounds now, and after how long (CallToAll.hearers).
func hearers(team: int, own: Array) -> Dictionary:
	return CallToAll.hearers(posts[team], _carrying(), terrain, own)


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
