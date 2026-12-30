class_name CallsForHelp
extends RefCounted
## An officer whose men are giving way in a fight asks for help, and is told yes or no. He asks when no
## fresh friend stands near enough to relieve him of his own accord (UnitLeader). He asks once, and again
## only if he was refused and his men's morale has since fallen a good way further.
##
## At Gaugamela Parmenio, hard pressed on the left, sent riders to Alexander for help. In Plutarch
## Alexander refuses (Alexander 33); in Arrian he turns back to him (Anabasis 3.15). So the general may
## do either: he sends a unit he holds in reserve if he has one to spare and the man who asks is worse
## off than the general's doctrine lets a line get (its "reserve_commit_morale_threshold"). The unit goes
## to stand behind the one that asked (FollowsInReserve), and once there relieves it as any fresh friend
## would. Where orders travel, the plea, the order and the answer each ride. An officer of the player's
## asks the player; to send him a friend is to grant it, and until one is sent he has been told nothing.

const DIRECTIVE_COMING := "help_is_coming"
const DIRECTIVE_NO := "no_help"
const ANSWERS := [DIRECTIVE_COMING, DIRECTIVE_NO]

var asks_below: float = UnitLeader.RELIEF_MORALE_THRESHOLD
var asks_again_at: float = 0.5   # the share of the morale he first asked at, at which he asks again

var asked: Dictionary = {}    # uid -> his men's morale as he last asked
var refused: Dictionary = {}  # uid -> true once he knows that nobody was sent
var pleas: Array = []         # uids of those whose plea has come to the general, not yet answered
var sent: Dictionary = {}     # uid -> {"by": the uid of the unit sent to him, "directive": what it was told}


## Those of `units` whose officers now ask for help. `helped` is func(u: Unit) -> bool, whether he can
## see for himself that a friend is there to help him or on the way.
func callers(units: Array, helped: Callable) -> Array:
	_put_by(units)
	return units.filter(func(u: Unit) -> bool:
		var again: bool = refused.has(u.uid) and u.morale <= asked.get(u.uid, 0.0) * asks_again_at
		if u.morale >= asks_below or u.state != Unit.State.FIGHTING or helped.call(u) \
				or (asked.has(u.uid) and not again):
			return false
		asked[u.uid] = u.morale
		refused.erase(u.uid)
		return true)


## The unit of `reserve` the general sends to `asker`: the nearest that is fresh and not sent to another.
## Null when he has none, or thinks that `asker` can hold on: its morale is not yet below `threshold`.
func helper_for(asker: Unit, reserve: Array, threshold: float) -> Unit:
	var best: Unit = null
	var taken: Array = sent.values().map(func(s: Dictionary) -> int: return int(s["by"]))
	for u: Unit in reserve:
		var free: bool = u.state in [Unit.State.IDLE, Unit.State.MOVING] and u.morale >= asks_below \
				and not taken.has(u.uid) and not UnitLeader.is_sent_to_a_friend(u)
		if free and (best == null or asker.position.distance_squared_to(u.position) \
				< asker.position.distance_squared_to(best.position)):
			best = u
	return best if asker.morale < threshold else null


## Send `helper` to stand `behind` `asker`, square behind it, until it takes over its fight.
func send(helper: Unit, asker: Unit, behind: float) -> void:
	sent[asker.uid] = {"by": helper.uid,
			"directive": FollowsInReserve.place(helper, asker, asker.facing, 0.0, behind)}


## Put what the general told those he sent to help over whatever else he would have `directives` say.
func over(directives: Dictionary) -> void:
	for order: Dictionary in sent.values():
		directives[int(order["by"])] = order["directive"]


## The officer of unit `uid` hears the general's `answer`.
func hear(uid: int, answer: String) -> void:
	if answer == DIRECTIVE_NO:
		refused[uid] = true


## Put by what is over: the plea of one whose men have taken heart again, or who is no longer among
## `units`, and the errand of one who has come to blows, or fallen, or run. One left alone by the last
## knows that nobody comes.
func _put_by(units: Array) -> void:
	var now: Dictionary = {}
	for u: Unit in units:
		now[u.uid] = u
	for uid in asked.keys() + sent.keys():
		if not now.has(uid) or now[uid].morale >= asks_below:
			for about: Dictionary in [asked, refused, sent]:
				about.erase(uid)
	for uid in sent.keys():
		var helper: Unit = now.get(int(sent[uid]["by"]))
		if helper == null or helper.state == Unit.State.FIGHTING or UnitLeader.is_sent_to_a_friend(helper):
			sent.erase(uid)
			if helper == null:
				refused[uid] = true


func to_snapshot_dict() -> Dictionary:
	return {"asked": asked.duplicate(), "refused": refused.duplicate(), "pleas": pleas.duplicate(),
			"sent": sent.duplicate(true)}


func apply_snapshot_dict(d: Dictionary) -> void:
	for key in ["asked", "refused", "pleas", "sent"]:
		set(key, d[key].duplicate(true))
