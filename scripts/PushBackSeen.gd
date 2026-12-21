class_name PushBackSeen
extends PushBackOut
## What each man of a push-back crowd (PushBackCrowd) showed his comrades on the last tick: how he
## was going, how far his place lay, and whether he stopped short of them. A comrade reads these of
## him, never what he does this tick, which nobody but he knows yet. A man added this tick, of whom
## his unit kept no reading, and a man of a crowd built by hand, are seen as he goes this tick.

## His velocity as the tick began (Unit._vel_at_step).
var seen := PackedVector2Array()
## His way to his own place as he read it when he stepped on the last tick (Unit._place_at_step),
## laid from where he stands as this tick begins; zero for a man with no place to go to.
var seen_place := PackedVector2Array()
## 1 when he stopped short of his comrades as the tick began (Unit._stops_at_step).
var seen_stops := PackedByteArray()


## Fill in, for man `k` of the crowd, what his comrades saw of man `i` of `u`, he himself.
func _saw(k: int, u: Unit, i: int) -> void:
	var n: int = u._sim_soldier_pos.size()
	if i < u._vel_at_step.size():
		seen[k] = u._vel_at_step[i]
	if u._place_at_step.size() == n:
		seen_place[k] = u._place_at_step[i]
	if u._stops_at_step.size() == n:
		seen_stops[k] = u._stops_at_step[i]


## Whether man `i` of `u`, going at `vel`, stops short of his comrades: he does not run from the
## enemy (PushBackUnits._runs) and rides no runner down (SoldierPursuitStep.chasing). A running man
## presses on into his comrades, and so does a rider riding at a runner he sees: he gallops at a man,
## not at a place in the ranks.
static func stops_short(u: Unit, i: int, vel: Vector2) -> bool:
	var flight: PackedVector2Array = u._sim_flight_dir
	return not (i < flight.size() and PushBackUnits._runs(vel, flight[i])) \
			and not SoldierPursuitStep.chasing(u, i)


## Each man of `u`, 1 for one who stops short of his comrades (stops_short) as he is going now.
static func stops_of(u: Unit) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(u._sim_soldier_pos.size())
	for i in range(out.size()):
		var vel: Vector2 = u._sim_body_vel[i] if i < u._sim_body_vel.size() else Vector2.ZERO
		out[i] = 1 if stops_short(u, i, vel) else 0
	return out
