class_name SoldierCrush
extends RefCounted
## Crush damage: a man pressed hard enough for long enough is harmed and can die of it
## (compressive asphyxia). Per man and bottom-up: the harm comes from the force on his own body
## this soldier tick (Unit._sim_compression, written by SoldierPushBack), not from his unit.
##
## Figures from Hopkins, Pountney, Hayes and Sheppard, "Crowd pressure monitoring", in Smith and
## Dickie (eds.), Engineering for Crowd Safety (Elsevier, 1993), as quoted in G. K. Still's notes
## on crowd pressure (https://gkstill.com/CV/Modelling/Pressure.html):
## - men pushed against a 100 mm bar found about 623 N tolerable, and about 800 N when they could
##   push back; men here push back (SoldierPushBack), so 800 N is the load borne without harm;
## - in one case death was estimated to follow about 15 s of a load of 6227 N;
## - in another, death followed 4 to 6 minutes of a load of 1112 N (250 lbf).
## Above the tolerable load, the time a load takes to kill falls as a power of the load, fitted
## through the two fatal cases: t(F) = light_time_s * (light_load_n / F) ^ k, with
## k = ln(light_time_s / heavy_time_s) / ln(heavy_load_n / light_load_n), 1.74 at the defaults.
## Each tick he loses delta / t(F) of his full health. Recovery once the load comes off is not
## modelled: the harm is a wound like any other, and the dead fall through SoldierMelee.reap.
##
## The load on his chest is `chest_share` of his compression, which sums every contact on him: a
## man held still between two sides is pressed by each with the whole squeeze, so half by default
## (a man pressed from one side only, holding with his legs, is read at half his load).
## Compression counts every reaction SoldierPushBack applies, so a man held at the edge of his
## ground, a felled man held off rock, and a rider (horse and man as one body) are read the same.
# TODO(#2096): compression in a deep file is inflated by the men's stored velocity, so deep
# presses kill sooner than these figures say until it drains.
# TODO(#2097): the hold at the edge of a man's ground is not a wall and should not crush him.

const WorldScaleRef = preload("res://scripts/WorldScale.gd")

## Newtons in one unit of compression: the 80 kg contact-mass baseline times metres per wu.
const NEWTONS_PER_UNIT: float = SoldierCombat.CONTACT_MASS_BASELINE_KG * WorldScaleRef.M_PER_WU
## Defaults, from Hopkins et al. (1993) above, and the share of compression on the chest.
const TOLERABLE_LOAD_N: float = 800.0
const HEAVY_LOAD_N: float = 6227.0
const HEAVY_TIME_S: float = 15.0
const LIGHT_LOAD_N: float = 1112.0
const LIGHT_TIME_S: float = 300.0   # the middle of 4 to 6 minutes
const CHEST_SHARE: float = 0.5

## Process-wide tuning for tests, not saved in a replay; see the defaults above.
static var tolerable_load_n: float = TOLERABLE_LOAD_N
static var heavy_load_n: float = HEAVY_LOAD_N
static var heavy_time_s: float = HEAVY_TIME_S
static var light_load_n: float = LIGHT_LOAD_N
static var light_time_s: float = LIGHT_TIME_S
static var chest_share: float = CHEST_SHARE


## Put every parameter back to its default.
static func reset() -> void:
	tolerable_load_n = TOLERABLE_LOAD_N
	heavy_load_n = HEAVY_LOAD_N
	heavy_time_s = HEAVY_TIME_S
	light_load_n = LIGHT_LOAD_N
	light_time_s = LIGHT_TIME_S
	chest_share = CHEST_SHARE


## The load (N) on the chest of a man with `compression` (relative mass * wu/s^2) on him.
static func load_n(compression: float) -> float:
	return chest_share * maxf(0.0, compression) * NEWTONS_PER_UNIT


## How long (s) a load of `force` N held unbroken takes to kill: INF at or below the tolerable load.
static func time_to_kill(force: float) -> float:
	assert(heavy_load_n > light_load_n and light_time_s > heavy_time_s and heavy_time_s > 0.0,
			"the heavier fatal case kills sooner than the lighter one")
	if force <= tolerable_load_n or force <= 0.0:
		return INF
	var k: float = log(light_time_s / heavy_time_s) / log(heavy_load_n / light_load_n)
	return light_time_s * pow(light_load_n / force, k)


## The health a man of `max_health` loses to `compression` borne for `delta` seconds.
static func harm(compression: float, delta: float, max_health: float) -> float:
	var t: float = time_to_kill(load_n(compression))
	return 0.0 if is_inf(t) else max_health * maxf(0.0, delta) / t


## Harm every man of `bodies` (the units SoldierPushBack.resolve just wrote compression onto) by
## the load on him this tick, and lay out the men it kills, closing their compression up with them.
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
		if not killed:
			continue
		for i in range(n - 1, -1, -1):
			if u._sim_soldier_hp[i] <= 0.0:
				u._sim_compression.remove_at(i)   # reap closes every other array up the same way
		SoldierMelee.reap(u, null)
