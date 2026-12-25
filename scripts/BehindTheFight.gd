class_name BehindTheFight
extends RefCounted
## What horse sent at a foe do where friends already fighting stand across their way: the guide pulls
## up a rank's distance behind them, as behind a friend on the march (KeepBehind), and goes on once the
## ground ahead is clear or a foe is near enough to charge (ChargeGround). Ridden on into their rear, the
## leading ranks stop against solid men while the rest come on, and the block strings out.
##
## No source read so far tells which of the two horse did, so both are kept, each under its own name.


## What the horse do there (Unit.behind_the_fight). WAIT: pull up behind the friends. PRESS_ON: ride on
## into their rear, and get through where the men leave room.
enum Way { WAIT, PRESS_ON }


## The foe on whose flank or into whose rear `unit` is ordered, null under any other order: its way leads
## to a point beside him (UnitTargeting.attack_approach_point), not to him.
static func beside_whom(unit: Unit) -> Unit:
	return unit.target_enemy if unit.order_mode == Unit.ORDER_ATTACK_FLANK \
			or unit.order_mode == Unit.ORDER_ATTACK_REAR else null


## The pace `unit` keeps on its way to `to`, closing on `foe`, at most `pace_wanted`, with the block's
## half-extents `extents`: slowed to a halt behind friends who fight on the ground its front will cover.
static func pace(unit: Unit, foe: Unit, to: Vector2, extents: Vector2, pace_wanted: float) -> float:
	if not unit.is_cavalry or unit.behind_the_fight != Way.WAIT or foe == null:
		return pace_wanted
	var way: Vector2 = to - unit.position
	var brake: float = unit.arrival_brake_rate()
	if way.length_squared() < 1.0 or brake <= 0.0 or ChargeGround.reached(unit, foe.position, foe):   # tuned in wu
		return pace_wanted
	var out: float = pace_wanted
	for f in FriendsGround.standing(unit):
		if f.is_engaged():
			var room: float = KeepBehind.room_behind(unit, f, way.normalized(), extents, f._ground_box)
			if is_finite(room):
				out = minf(out, sqrt(2.0 * brake * maxf(0.0, room)))
	return out
