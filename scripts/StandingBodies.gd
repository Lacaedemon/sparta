class_name StandingBodies
extends RefCounted
## The trunks and boulders that stand on the battlefield, each a round body a man walks round
## (StepRound) and none walks through. They stand where a terrain patch's ground has an obstacle
## spacing (GroundTypes): one to each square of that side, so a hectare holds as many as the ground
## says, each somewhere within its own square. Where in it is dealt from the patch's own place on
## the map, so a map has the same trees in every battle and every replay of it.

## How much of its square a body may stand in, as a share of the side: the rest is left clear, so no
## two stand closer than (1 - ROAM) of the spacing, centre to centre. The sim's own scatter: a wood
## of trees 4.8 m apart keeps a man's way 1.6 m wide between any two trunks.
const ROAM: float = 0.6

## Each patch's bodies: {rect, spacing, radius, columns, rows, spots}, a spot INF where none stands.
var _patches: Array[Dictionary] = []


## The bodies a battle's `terrain` stands on its ground `field`, or null for a map with none. A spot
## under a later patch, in a river's water or inside rock is left empty.
static func from_terrain(terrain: Array, field: GroundField, roam: float = ROAM) -> StandingBodies:
	var out := StandingBodies.new()
	for patch in terrain:
		var ground: Dictionary = GroundTypes.for_patch(patch)
		if float(ground.get("obstacle_spacing", 0.0)) <= 0.0:
			continue
		var laid: Dictionary = scatter(patch["rect"], float(ground["obstacle_spacing"]),
				float(ground["obstacle_diameter"]) * 0.5, roam)
		laid["trunks"] = str(patch.get("type", "")) == "forest"
		for i in range(laid["spots"].size()):
			var spot: Vector2 = laid["spots"][i]
			if field.ground_at(spot) != ground or field.river_depth_at(spot) > 0.0 \
					or terrain.any(func(p: Dictionary) -> bool: return str(p.get("kind", "block")) == "block" \
							and (p["rect"] as Rect2).grow(laid["radius"]).has_point(spot)):
				laid["spots"][i] = Vector2.INF
		out._patches.append(laid)
	return null if out._patches.is_empty() else out


## One body of `radius` in each whole square of side `spacing` that `rect` holds.
static func scatter(rect: Rect2, spacing: float, radius: float, roam: float = ROAM) -> Dictionary:
	var deal := RandomNumberGenerator.new()
	deal.seed = int(rect.position.x) * 73856093 ^ int(rect.position.y) * 19349663
	var columns: int = floori(rect.size.x / spacing)
	var rows: int = floori(rect.size.y / spacing)
	var spots := PackedVector2Array()
	for row in range(rows):
		for column in range(columns):
			var off := Vector2(deal.randf() - 0.5, deal.randf() - 0.5) * roam
			spots.append(rect.position + (Vector2(column + 0.5, row + 0.5) + off) * spacing)
	return {"rect": rect, "spacing": spacing, "radius": radius, "columns": columns, "rows": rows,
			"spots": spots}


## The bodies whose centres stand within `reach` of `pos`, each as (x, y, radius).
func near(pos: Vector2, reach: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	for patch in _patches:
		var rect: Rect2 = patch["rect"]
		if not rect.grow(reach).has_point(pos):
			continue
		var side: float = patch["spacing"]
		var low := Vector2i(((pos - rect.position - Vector2(reach, reach)) / side).floor())
		var high := Vector2i(((pos - rect.position + Vector2(reach, reach)) / side).floor())
		for row in range(maxi(0, low.y), mini(patch["rows"] - 1, high.y) + 1):
			for column in range(maxi(0, low.x), mini(patch["columns"] - 1, high.x) + 1):
				var spot: Vector2 = patch["spots"][row * int(patch["columns"]) + column]
				if spot.distance_squared_to(pos) <= reach * reach:
					out.append(Vector3(spot.x, spot.y, patch["radius"]))
	return out


## The ground from which `near` can find a body within `reach`: elsewhere there is none.
func ground_within(reach: float) -> Array[Rect2]:
	var out: Array[Rect2] = []
	for patch in _patches:
		out.append((patch["rect"] as Rect2).grow(reach))
	return out


## Where a body of radius `r` that began the tick at `from` stands once the trunks and boulders have
## held it out of `pos`. One that began the tick overlapping them is taken no deeper than it was,
## and walks out on its own legs (StepRound). Each body that holds it off is appended to `by`, as
## (x, y of its centre, how far from the centre it held it out).
func held_off(from: Vector2, pos: Vector2, r: float, by := PackedVector3Array()) -> Vector2:
	for body in near(pos, r + widest()):
		var centre := Vector2(body.x, body.y)
		var clear: float = minf(r + body.z, from.distance_to(centre))
		if pos.distance_to(centre) < clear:
			var out: Vector2 = pos - centre if pos != centre else from - centre
			var next: Vector2 = centre + out.normalized() * clear
			if next != pos:   # the roundoff can leave him where he stood: then it moved him nowhere
				pos = next
				by.append(Vector3(centre.x, centre.y, clear))
	return pos


## The largest radius of them all.
func widest() -> float:
	return _patches.reduce(func(most: float, p: Dictionary) -> float: return maxf(most, p["radius"]), 0.0)
