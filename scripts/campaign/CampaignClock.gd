extends RefCounted
## Fixed-tick, pausable campaign clock -- the time half of the campaign layer's
## foundation (docs/campaign-layer-design.md, "Time model").
##
## Campaign time advances in fixed discrete ticks, never in frame-delta time, for the
## same reason battles run on Replay.PHYSICS_TPS: a session that fires the same tick
## sequence reaches the same state. advance() is the only place real seconds enter,
## and it converts them to a WHOLE number of ticks; nothing downstream sees anything
## but the tick count. Pause gates that counter and nothing else -- while paused the
## player still inspects the map and queues orders, the pause-to-plan loop of the
## genre. Speed scales ticks per real second and never changes what a tick means, so
## the same orders at 1x and at 8x produce the same campaign history. Tick-to-calendar
## conversion lives in CampaignCalendar; this script owns only the counter, the pause
## flag and the speed ladder.

## Speed multipliers the speed control offers, slowest first. Pausing is a separate
## flag rather than a speed of zero, so the chosen speed survives a pause/resume pair.
const DEFAULT_SPEEDS: Array[float] = [1.0, 2.0, 4.0, 8.0]
## Ticks per real second at 1x; a day spans ticks_per_day / ticks_per_second real seconds (12 s at the 24-tick default).
const DEFAULT_TICKS_PER_SECOND := 2.0
const MIN_TICKS_PER_SECOND := 0.001  # floor so the advance rate stays strictly positive

var speeds: Array[float]
var ticks_per_second: float

var _tick: int = 0
var _speed_index: int = 0
var _paused: bool = true
var _carry: float = 0.0
# Campaign seconds that battles have taken beyond the last whole tick (charge).
var _seconds_past: float = 0.0


func _init(
	p_speeds: Array[float] = DEFAULT_SPEEDS,
	p_ticks_per_second: float = DEFAULT_TICKS_PER_SECOND
) -> void:
	speeds = DEFAULT_SPEEDS.duplicate() if p_speeds.is_empty() else p_speeds.duplicate()
	ticks_per_second = maxf(p_ticks_per_second, MIN_TICKS_PER_SECOND)


func tick() -> int:
	return _tick


func is_paused() -> bool:
	return _paused


## Pausing drops the accumulated part-tick, so a pause/resume pair never fires a tick
## the player did not watch accumulate.
func set_paused(paused: bool) -> void:
	_paused = paused
	if paused:
		_carry = 0.0


func toggle_pause() -> bool:
	set_paused(not _paused)
	return _paused


func speed_index() -> int:
	return _speed_index


func speed() -> float:
	return speeds[_speed_index]


func set_speed_index(index: int) -> void:
	_speed_index = clampi(index, 0, speeds.size() - 1)


## Step to the next speed on the ladder, wrapping past the fastest -- the one-key
## speed control.
func cycle_speed() -> int:
	set_speed_index((_speed_index + 1) % speeds.size())
	return _speed_index


## Advance by `seconds` of real time, returning how many whole ticks fired (0 while
## paused). The caller steps the simulation that many times; the fractional remainder
## carries into the next call, so frame boundaries never swallow a tick and the rate
## does not drift as the session runs. This is where real time stops: a replay records
## and reproduces the tick count, never the wall-clock seconds behind it, which do not
## recur across machines or frame rates.
func advance(seconds: float) -> int:
	if _paused or seconds <= 0.0:
		return 0
	_carry += seconds * ticks_per_second * speed()
	var fired := int(_carry)
	_carry -= float(fired)
	_tick += fired
	return fired


## Charge what a battle took, `seconds` of campaign time, to the whole world: a tick fires for each
## `seconds_per_tick` of it, and the rest waits for the next battle. Time passes so even while the
## clock is paused, since the men have fought for it. Returns the ticks fired.
func charge(seconds: float, seconds_per_tick: float) -> int:
	_seconds_past += maxf(seconds, 0.0)
	var fired := int(_seconds_past / seconds_per_tick)
	_seconds_past -= fired * seconds_per_tick
	_tick += fired
	return fired


## Campaign seconds since the last whole tick, as battles have been charged.
func seconds_past() -> float:
	return _seconds_past


## Put the counter at an absolute tick, bypassing real time: the replay and test path,
## and how a campaign picks its frozen clock back up after a battle. Absolute rather
## than relative, so a restore cannot double the date by adding to a clock already run.
func set_tick(tick: int, p_seconds_past: float = 0.0) -> void:
	_tick = maxi(tick, 0)
	_seconds_past = maxf(p_seconds_past, 0.0)
