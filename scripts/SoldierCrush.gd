class_name SoldierCrush
extends RefCounted
## Crush damage (compressive asphyxia), per man: the harm comes from the force on his own body this
## soldier tick (Unit._sim_compression, written by SoldierPushBack), not from his unit. Figures from
## Hopkins, Pountney, Hayes and Sheppard, "Crowd pressure monitoring", in Smith and Dickie (eds.),
## Engineering for Crowd Safety (Elsevier, 1993), as quoted in G. K. Still's notes on crowd pressure
## (https://gkstill.com/CV/Modelling/Pressure.html):
## - in one case death was estimated to follow about 15 s of a load of 6227 N;
## - in another, death followed 4 to 6 minutes of a load of 1112 N (250 lbf).
## The time a load takes to kill falls as a power of the load, fitted through the two fatal cases:
## t(F) = light_time_s * (light_load_n / F) ^ k, with
## k = ln(light_time_s / heavy_time_s) / ln(heavy_load_n / light_load_n), 1.74 at the defaults.
## Each tick he loses delta / t(F) of his full health, under any load (one man's push, about 120 N,
## takes hours), and does not recover: the dead fall through SoldierMelee.reap. So loads borne one
## after another add up as one unbroken load would, while the cited times are for one unbroken load.
## His compression (SoldierSqueeze) counts the press from each side in full, so his chest bears
## `chest_share` of it (an assumption: half). A rider's chest bears only his own mass's share of
## horse and man.
## TODO(#2423): let crush harm recover when the load breaks.

const WorldScaleRef = preload("res://scripts/WorldScale.gd")

## Newtons in one unit of compression. Compression is relative mass times wu/s^2: relative mass 1
## is 80 kg (SoldierCombat.relative_mass_from_kg) and 1 wu is 1/20 m (WorldScale.M_PER_WU), so one
## unit is 80 kg * 0.05 m/s^2 = 4 kg m/s^2 = 4 N.
const NEWTONS_PER_UNIT: float = SoldierCombat.CONTACT_MASS_BASELINE_KG * WorldScaleRef.M_PER_WU
## Defaults, from Hopkins et al. (1993) above, and the share of compression on the chest.
const HEAVY_LOAD_N: float = 6227.0
const HEAVY_TIME_S: float = 15.0
const LIGHT_LOAD_N: float = 1112.0
const LIGHT_TIME_S: float = 300.0   # the middle of 4 to 6 minutes
const CHEST_SHARE: float = 0.5

## Process-wide tuning for tests, not saved in a replay; see the defaults above.
static var heavy_load_n: float = HEAVY_LOAD_N
static var heavy_time_s: float = HEAVY_TIME_S
static var light_load_n: float = LIGHT_LOAD_N
static var light_time_s: float = LIGHT_TIME_S
static var chest_share: float = CHEST_SHARE


## Put every parameter back to its default.
static func reset() -> void:
	heavy_load_n = HEAVY_LOAD_N
	heavy_time_s = HEAVY_TIME_S
	light_load_n = LIGHT_LOAD_N
	light_time_s = LIGHT_TIME_S
	chest_share = CHEST_SHARE


## The load (N) on the chest of a man with `compression` (relative mass * wu/s^2) on him.
static func load_n(compression: float) -> float:
	return chest_share * maxf(0.0, compression) * NEWTONS_PER_UNIT


## How long (s) a load of `force` N held unbroken takes to kill: INF for no load.
static func time_to_kill(force: float) -> float:
	assert(heavy_load_n > light_load_n and light_load_n > 0.0 and light_time_s > heavy_time_s
			and heavy_time_s > 0.0, "the heavier fatal case kills sooner than the lighter one, under a load")
	if force <= 0.0:
		return INF
	var k: float = log(light_time_s / heavy_time_s) / log(heavy_load_n / light_load_n)
	return light_time_s * pow(light_load_n / force, k)


## The health a man of `max_health` loses to `compression` borne for `delta` seconds.
static func harm(compression: float, delta: float, max_health: float) -> float:
	var t: float = time_to_kill(load_n(compression))
	return 0.0 if is_inf(t) else max_health * maxf(0.0, delta) / t


## Harm every man of `bodies` (the units PushBackUnits.resolve just wrote compression onto) by
## the load on him this tick, and lay out the men it kills (SoldierMelee.reap, which closes their
## compression up with them, as it does for a man a blow killed earlier in the tick). Counts the
## men it reads in SimOps.CRUSH_CHECK, once for the pass.
static func harm_all(bodies: Array[Unit], delta: float) -> void:
	var checked: int = 0
	for u in bodies:
		var n: int = u._sim_soldier_hp.size()
		checked += n
		assert(u._sim_compression.size() == n,
				"each man's compression is his own: written this tick and closed up by every reap since")
		var profile: Dictionary = u.combat_profile()
		var own: float = SoldierCombat.relative_mass_from_kg(profile["body_mass_kg"]) / profile["mass"]
		var killed: bool = false
		for i in range(n):
			var lost: float = harm(u._sim_compression[i] * minf(1.0, own), delta, profile["max_health"])
			if lost > 0.0 and u._sim_soldier_hp[i] > 0.0:
				u._sim_soldier_hp[i] -= lost
				killed = killed or u._sim_soldier_hp[i] <= 0.0
		if killed:
			SoldierMelee.reap(u, null)
	SimOps.add(SimOps.CRUSH_CHECK, checked)
