class_name GroundField
extends RefCounted
## Where each ground type lies on the battlefield: ground_at(pos) returns the
## ground record (GroundTypes) of the spot at `pos`, for the man standing there
## to read (docs/terrain-design.md, rule 1). The open field is the default ground;
## terrain patches lay other ground over it.
##
## Pure and deterministic: a lookup is a function of position alone, so replays
## read the same ground every run. Where patches overlap, the last-registered one
## wins -- the same precedence PathField.speed_at gives speed zones, so a patch's
## ground and its speed scale always agree about which patch a spot belongs to.
##
## A man's footing in a shove reads foot_friction_at (SoldierCombat's friction
## anchor). His pace, on foot or horse, reads the rivers and the rises (WaterUnderfoot); other ground
## starts to weigh on it in later terrain steps.

## The live battle's ground; built in Battle._ready, cleared in _exit_tree.
static var active: GroundField = null

var _default: Dictionary
var _rects: Array[Rect2] = []
var _grounds: Array[Dictionary] = []
## The rivers cut through this ground, in the map's order.
var rivers: Array[River] = []
## The hills on it that men can climb.
var rises: Array[Rise] = []
## The trunks and boulders that stand on this ground; null where there are none.
var standing: StandingBodies = null


func _init(default_ground: Dictionary) -> void:
	assert(not default_ground.is_empty(), "a ground field needs a default ground")
	_default = default_ground


## Lay `ground` over `rect`. Later calls win where rects overlap.
func add_rect(rect: Rect2, ground: Dictionary) -> void:
	assert(not ground.is_empty(), "a ground patch needs a ground type")
	_rects.append(rect)
	_grounds.append(ground)


## The ground at `pos`: the last-registered patch containing it, else the default.
func ground_at(pos: Vector2) -> Dictionary:
	for i in range(_rects.size() - 1, -1, -1):
		if _rects[i].has_point(pos):
			return _grounds[i]
	return _default


## The foot friction, relative to firm ground, at `pos` on the live battle's
## ground; 1.0 (firm ground) when no battle has published a field.
static func foot_friction_at(pos: Vector2) -> float:
	if active == null:
		return 1.0
	return float(active.ground_at(pos)["foot_friction"])


## The depth of river water at `pos`: the deepest where rivers meet, 0 on dry ground.
func river_depth_at(pos: Vector2) -> float:
	var depth: float = 0.0
	for river in rivers:
		depth = maxf(depth, river.depth_at(pos))
	return depth


## Which way the river water at `pos` runs, and how fast: the fastest where rivers meet, zero on dry ground.
func river_current_at(pos: Vector2) -> Vector2:
	var out := Vector2.ZERO
	for river in rivers:
		var here: Vector2 = river.current_at(pos)
		if here.length_squared() > out.length_squared():
			out = here
	return out


## Whether any river here can chill a man (ColdWater).
func has_cold_river() -> bool:
	return rivers.any(func(river: River) -> bool: return river.colder > 0.0)


## The river water at `pos` that can chill a man: how deep it is, and how many degrees colder than he. The coldest
## where rivers meet, zero on dry ground and in water that chills nobody.
func river_cold_at(pos: Vector2) -> Vector2:
	var out := Vector2.ZERO
	for river in rivers:
		if river.colder > out.y and river.depth_at(pos) > 0.0:
			out = Vector2(river.depth_at(pos), river.colder)
	return out


## Whether every spot here is dry and level.
func is_plain() -> bool:
	return rivers.is_empty() and rises.is_empty()


## Which way the ground at `pos` climbs, as rise over run: the first river holding `pos` says, cut as it is into
## whatever it crosses, and elsewhere the rises there together. Zero on the level field.
func slope_at(pos: Vector2) -> Vector2:
	for river in rivers:
		if river.rect.has_point(pos):
			return river.slope_at(pos)
	var out := Vector2.ZERO
	for rise in rises:
		out += rise.slope_at(pos)
	return out


## How many patches lie over the default ground.
func patch_count() -> int:
	return _rects.size()


## The ground field a terrain patch table describes, on the shipped ground table.
## A patch's ground comes from GroundTypes.for_patch; impassable patches with no
## ground of their own are left out, since no man stands on them.
static func from_terrain(terrain: Array) -> GroundField:
	var out := GroundField.new(GroundTypes.default_ground())
	for patch in terrain:
		var ground: Dictionary = GroundTypes.for_patch(patch)
		if not ground.is_empty():
			out.add_rect(patch["rect"], ground)
	return out
