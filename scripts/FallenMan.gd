class_name FallenMan
extends RefCounted
## A man who has fallen (Unit._sim_prone) does not run or walk on, in a rout or in the ranks: his legs do
## nothing for him until he is up. He slides along the ground until its friction stops him.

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


## Which of `unit`'s first `n` men lie on the ground as its step begins.
static func lying(unit: Unit, n: int) -> PackedInt32Array:
	var down := PackedInt32Array()
	for i in range(mini(n, unit._sim_prone.size())):
		if unit._sim_prone[i] > 0.0:
			down.push_back(i)
	return down


## The men `down` slide from where they lay, `from`, going at `vels`, whatever step their places gave them.
static func lie(unit: Unit, down: PackedInt32Array, from: PackedVector2Array, vels: PackedVector2Array,
		delta: float) -> void:
	for i in down:
		unit._sim_body_vel[i] = slid(unit, from[i], vels[i], delta)
		unit._sim_soldier_pos[i] = from[i] + unit._sim_body_vel[i] * delta
