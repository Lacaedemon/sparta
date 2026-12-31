class_name DemoTurns
extends RefCounted
## Whether each man of a clip turns his body no faster than a man can (DemoDefects' `snapped_round`).

## The furthest a man turns in a second, in degrees: the pace of a man on foot, the quicker of the two. A
## rider is held to it as well, since a dump does not say who is mounted. It is Unit.CONVERSIO_TURN_RATE, which
## a test holds it to: the offline analyzer does not load the game's own scripts.
const MOST_IN_A_SECOND := 360.0
## Two samples further apart than this say nothing: he could have turned right round between them.
const FARTHEST_SAMPLES := 29


## The furthest any man turned between two samples of the men's `facing`, in degrees. A man of a unit that
## starts the clip in flight has no facing ([0, 0]) until the first tick, and is passed over.
static func furthest(prev: Array, cur: Array) -> float:
	var most := 0.0
	for i in range(mini(prev.size(), cur.size())):
		if prev[i] != cur[i] and _way(prev[i]) != Vector2.ZERO:
			most = maxf(most, absf(rad_to_deg(_way(prev[i]).angle_to(_way(cur[i])))))
	return most


## The verdict on unit `uid`, from its samples' `ticks` and its men's `facings` at each: the quickest turn
## of any man in degrees a second, what rounding alone can add (`rounding`, in degrees) taken off. Samples
## between which the headcount changed are passed over, since the men are then not one to one.
static func verdict(uid: int, ticks: Array, facings: Array, rounding: float, tps: float = 60.0) -> Dictionary:
	var readings: Array = []
	var worst := 0.0
	for i in range(1, ticks.size()):
		var apart: int = int(ticks[i]) - int(ticks[i - 1])
		if apart <= 0 or apart > FARTHEST_SAMPLES or facings[i].size() != facings[i - 1].size():
			continue
		var pace: float = maxf(0.0, furthest(facings[i - 1], facings[i]) - rounding) * tps / apart
		worst = maxf(worst, pace)
		readings.append([ticks[i], pace, pace > MOST_IN_A_SECOND])
	return DemoWhen.stamp({"uid": uid, "metric": "snapped_round", "pass": worst <= MOST_IN_A_SECOND,
			"worst": worst, "threshold": MOST_IN_A_SECOND}, readings)


static func _way(pair: Array) -> Vector2:
	return Vector2(float(pair[0]), float(pair[1]))
