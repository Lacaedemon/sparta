class_name SoldierCrush
extends RefCounted
## Crush damage: a man pressed hard enough for long enough, between bodies or between bodies and
## rock, is harmed and can die of it (compressive asphyxia: the chest is held so it cannot
## expand). Per man and bottom-up: the harm comes from the force on his own body this soldier
## tick (Unit._sim_compression, written by SoldierPushBack), not from any state of his unit.
##
## The figures are from Hopkins, Pountney, Hayes and Sheppard, "Crowd pressure monitoring", in
## Smith and Dickie (eds.), Engineering for Crowd Safety (Elsevier, 1993), as quoted in G. K.
## Still's notes on crowd pressure (https://gkstill.com/CV/Modelling/Pressure.html):
## - men tolerated a load of about 623 N (140 lbf) pressed on them before it grew intolerable;
## - in one case death was estimated to follow about 15 s of a load of 6227 N;
## - in another, death followed 4 to 6 minutes of a load of 1112 N (250 lbf).
## Below the tolerable load a man breathes against it and takes no harm. Above it, the time a
## load takes to kill him falls as a power of the load, fitted through the two fatal cases:
##   t(F) = light_time_s * (light_load_n / F) ^ k,
##   k = ln(light_time_s / heavy_time_s) / ln(heavy_load_n / light_load_n),
## which is 1.74 at the defaults. Each tick he loses delta / t(F) of his full health, so the harm
## grows with both the load and how long it lasts, and a load held unbroken kills him in t(F).
## Getting his breath back once the load comes off is not modelled: the harm is a wound like any
## other, and a man it kills falls as any other casualty does (SoldierMelee.reap).
##
## The load on his chest: his compression sums the force of every contact on him, rock included,
## and a man held still between two sides is pressed by each side with the whole squeeze, so the
## load is half that sum.

const WorldScaleRef = preload("res://scripts/WorldScale.gd")

## Newtons in one unit of compression (relative mass * wu/s^2): the contact-mass baseline in kg
## times metres per world unit.
const NEWTONS_PER_UNIT: float = SoldierCombat.CONTACT_MASS_BASELINE_KG * WorldScaleRef.M_PER_WU
## Defaults, from Hopkins et al. (1993) above.
const TOLERABLE_LOAD_N: float = 623.0
const HEAVY_LOAD_N: float = 6227.0
const HEAVY_TIME_S: float = 15.0
const LIGHT_LOAD_N: float = 1112.0
const LIGHT_TIME_S: float = 300.0   # the middle of 4 to 6 minutes

## The load (N) a man bears without harm; scenarios and tests may set it.
static var tolerable_load_n: float = TOLERABLE_LOAD_N
## The heavier fatal case: its load (N) and the time (s) it took to kill.
static var heavy_load_n: float = HEAVY_LOAD_N
static var heavy_time_s: float = HEAVY_TIME_S
## The lighter fatal case: its load (N) and the time (s) it took to kill.
static var light_load_n: float = LIGHT_LOAD_N
static var light_time_s: float = LIGHT_TIME_S


## Put every parameter back to its default.
static func reset() -> void:
	tolerable_load_n = TOLERABLE_LOAD_N
	heavy_load_n = HEAVY_LOAD_N
	heavy_time_s = HEAVY_TIME_S
	light_load_n = LIGHT_LOAD_N
	light_time_s = LIGHT_TIME_S


## The load (N) on the chest of a man with `compression` (relative mass * wu/s^2) on him.
static func load_n(compression: float) -> float:
	return 0.5 * maxf(0.0, compression) * NEWTONS_PER_UNIT


## How long (s) a load of `force` N held unbroken takes to kill a man: INF at or below the
## tolerable load.
static func time_to_kill(force: float) -> float:
	if force <= tolerable_load_n or force <= 0.0:
		return INF
	var k: float = log(light_time_s / heavy_time_s) / log(heavy_load_n / light_load_n)
	return light_time_s * pow(light_load_n / force, k)


## The health a man of `max_health` loses to `compression` borne for `delta` seconds.
static func harm(compression: float, delta: float, max_health: float) -> float:
	var t: float = time_to_kill(load_n(compression))
	return 0.0 if is_inf(t) else max_health * maxf(0.0, delta) / t


## Harm every man of `bodies` (the units SoldierPushBack.resolve just wrote compression onto) by
## the load on him this tick, and lay out the men it kills.
static func harm_all(bodies: Array[Unit], delta: float) -> void:
	for u in bodies:
		var n: int = u._sim_soldier_hp.size()
		if u._sim_compression.size() != n:
			continue
		var max_health: float = u.combat_profile()["max_health"]
		var killed: bool = false
		for i in range(n):
			var lost: float = harm(u._sim_compression[i], delta, max_health)
			if lost > 0.0 and u._sim_soldier_hp[i] > 0.0:
				u._sim_soldier_hp[i] -= lost
				killed = killed or u._sim_soldier_hp[i] <= 0.0
		if killed:
			SoldierMelee.reap(u, null)
