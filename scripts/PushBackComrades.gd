class_name PushBackComrades
extends RefCounted
## SoldierPushBack's comrades who run into each other: they stop closing, and go on together.
## native/src/ copies this in C++ (native/README.md): change both together.

const Crowd = preload("res://scripts/PushBackCrowd.gd")
const GaitLimits = preload("res://scripts/GaitLimits.gd")


## Each pair of `pairs` that `comrades` names meets once, in that order (_go_together).
static func _meet(c: Crowd, pairs: PackedInt32Array, comrades: PackedInt32Array,
		before: PackedVector2Array) -> void:
	var native: RefCounted = NativeSim.push_back()
	if native != null:
		native.go_together(c, pairs, comrades, before)
		return
	for q in comrades:
		_go_together(c, pairs[2 * q], pairs[2 * q + 1], before)


## Two touching comrades `i` and `j` of `c` who come together go on together along the line between
## them, at the speed their momentum gives both. But a man who stands has his feet planted: a blow
## that does not overcome his grip on the ground (SoldierCollision.overcomes_static_friction, the
## rule a struck defender stands by) goes into it, and he stops the other. A man on the move has no
## such hold, so two men running jostle, the one struck carried on as much as the other is checked;
## nor does he set his feet against the comrade he dresses on (PushBackDress).
## The one struck is carried no faster than a blow drives a man (SoldierCombat.KNOCKBACK_SPEED_MAX), or
## than his own legs take him (_legs), or than he went already, as PushBackStruck holds a runner an
## enemy strikes: run into from behind by a comrade on a horse, he does not leave at the horse's pace.
## The one who struck him is then checked to what speed he took: he does not ride on through a
## comrade. That he gives way to him so is a guess; no source here tells of it.
## `before` is each man's velocity as his own step left it. Neither gains energy by it: the speed
## they share lies between the two they came with.
static func _go_together(c: Crowd, i: int, j: int, before: PackedVector2Array) -> void:
	if c.down[i] == 1 or c.down[j] == 1:
		return
	var gap: Vector2 = c.pos[i] - c.pos[j]
	var d: float = gap.length()
	# TODO(#2157): a relative margin, not roundoff; PushBackFelt._touching reads touching otherwise.
	if d <= SoldierPushBack.COINCIDENT or d > PushBackTouch.touch(c, i, j) * (1.0 + 1e-4):
		return
	var n: Vector2 = gap / d   # from j toward i
	var vi: float = c.vel[i].dot(n)
	var vj: float = c.vel[j].dot(n)
	if vj <= vi:
		return   # not closing
	var mi: float = maxf(c.mass[i], 0.01)
	var mj: float = maxf(c.mass[j], 0.01)
	var together: float = (mi * vi + mj * vj) / (mi + mj)
	var blow: float = (vj - vi) * mi * mj / (mi + mj)   # the momentum that passes between them
	var struck: int = i if absf(vi) < absf(vj) else j   # the slower: the one who may have his feet set
	var other: int = j if struck == i else i
	if c.dresses[struck] != other and not SoldierCollision.overcomes_static_friction(
			blow, before[struck].length_squared(), c.mass[struck], c.brace[struck]):
		together = vi if struck == i else vj
	var gain: Vector2 = n * (together - (vi if struck == i else vj))
	var took: Vector2 = SoldierCombat.capped_knockback_velocity(c.vel[struck], gain,
			maxf(SoldierCombat.KNOCKBACK_SPEED_MAX, _legs(c, struck)))
	if took != c.vel[struck] + gain:
		together = took.dot(n)   # the cap held him
	c.vel[struck] = took
	c.vel[other] += n * (together - (vj if struck == i else vi))


## The fastest (wu/s) man `m` of `c` may go on his own legs: his unit's men's (Crowd.group_legs), more
## for a man running from the enemy (GaitLimits.FLEE_SPEED_MULTIPLIER, as SoldierFlightStep runs him).
static func _legs(c: Crowd, m: int) -> float:
	return c.group_legs[c.group[m]] * (GaitLimits.FLEE_SPEED_MULTIPLIER if c.runs[m] == 1 else 1.0)
