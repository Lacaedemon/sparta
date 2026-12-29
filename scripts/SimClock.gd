class_name SimClock
## How long a tick is for the men, and how fast ticks go by for whoever watches.
##
## A battle's slow motion makes each tick shorter: the same number of ticks a second, each moving the
## men less. That is part of how the battle was fought, so a replay has to repeat it tick for tick.
## Watching a replay slowly must not touch it. It runs fewer ticks a second instead, each as long as
## it was when the battle was fought.

## Ticks a second at full speed. The simulation counts its seconds by this, never by the engine's own
## rate, which a replay watched slowly turns down.
static var ticks_per_s: int = ProjectSettings.get_setting("physics/common/physics_ticks_per_second")

const NUDGE: float = 2.3e-16   ## about the last digit of a float
const ROUND: float = 1e6


## The pace the battle is fought at: 1 is full speed, 0.5 makes each tick half as long.
static func pace() -> float:
	return roundf(Engine.time_scale * ticks_per_s / Engine.physics_ticks_per_second * ROUND) / ROUND


## Fight on at this pace, and leave the speed it is watched at alone.
static func fight_at(new_pace: float) -> void:
	_run(new_pace, Engine.physics_ticks_per_second)


## Watch at this share of full speed, and leave the length of a tick alone. The speed can be one tick
## a second off: a battle fought at a tenth and watched at a tenth runs at 5 a second, not 6, since no
## pace of the engine makes a tick of the recorded length at 6.
static func watch_at(share: float) -> void:
	_run(pace(), maxi(1, roundi(ticks_per_s * share)))


## Back to full speed, both ways.
static func reset() -> void:
	_run(1.0, ticks_per_s)


## The engine makes a tick (1 / ticks a second) * time_scale long. That can miss the recorded length
## by a last digit, which is enough to part two battles, so take the neighbour that hits it, or else
## run one tick more or less a second.
static func _run(new_pace: float, rate: int) -> void:
	var length: float = (1.0 / ticks_per_s) * new_pace
	for ticks: int in [rate, rate + 1, maxi(1, rate - 1)]:
		var scale: float = new_pace * ticks / ticks_per_s
		for by: float in [1.0, 1.0 + NUDGE, 1.0 - NUDGE]:
			if (1.0 / ticks) * (scale * by) == length:
				Engine.physics_ticks_per_second = ticks
				Engine.time_scale = scale * by
				return
	Engine.physics_ticks_per_second = rate
	Engine.time_scale = new_pace * rate / ticks_per_s
