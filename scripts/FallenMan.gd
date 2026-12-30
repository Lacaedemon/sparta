class_name FallenMan
extends RefCounted
## A man who has fallen while he ran (Unit._sim_prone) does not run on: his legs do nothing for him until
## he is up. He slides along the ground until its friction stops him.

const WorldScaleRef = preload("res://scripts/WorldScale.gd")

## The friction of a man's body sliding on firm dry ground, by default (Unit.slide_friction): 0.59 to 0.62
## was measured for a human body on dry asphalt and concrete (https://www.earticle.net/Article/A135032).
## No measured value for grass was found, so the same is taken for every ground's firm footing.
const SLIDE_FRICTION: float = 0.6
const GRAVITY: float = 9.81 * WorldScaleRef.WU_PER_M


## Is man `i` of `unit` down?
static func is_down(unit: Unit, i: int) -> bool:
	return i < unit._sim_prone.size() and unit._sim_prone[i] > 0.0


## His velocity after `delta` of sliding from `vel` at `pos`, the ground there as slippery as a foot finds it.
static func slid(unit: Unit, pos: Vector2, vel: Vector2, delta: float) -> Vector2:
	return vel.move_toward(Vector2.ZERO,
			unit.slide_friction * GroundField.foot_friction_at(pos) * GRAVITY * delta)
