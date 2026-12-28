class_name PushBackRuns
extends RefCounted
## SoldierPushBack's runner: whether a man runs from the enemy, as PushBackUnits.gather reads it.


## Whether a man runs from the enemy (Crowd.runs), by what he himself does this tick: he has a way of
## flight of his own (`way`, Unit._sim_flight_dir: the way he chose from the threat he saw when he
## last looked round, SoldierLookRound; ZERO for a man who stands to fight, or who is not fleeing),
## and his own step, as it left him before contact (`vel`), moves him. It need not move him along
## that way: a runner going round a foe or a comrade on his way still runs. A man barely moving is
## standing, by the rule ManContact uses to tell a moving body from one at rest
## (SoldierCombat.STATIC_FRICTION_VELOCITY_GATE, SoldierEnemyContact).
static func runs(vel: Vector2, way: Vector2) -> bool:
	return way != Vector2.ZERO \
			and vel.length_squared() > pow(SoldierCombat.STATIC_FRICTION_VELOCITY_GATE, 2.0)
