class_name TierGaps
extends RefCounted
## How far each unit of a tick stands from its nearest enemy, as the simulation-tier pass judges it
## (Battle._tick_tier_transitions, FormationTier): read once per tick from the units' positions and
## blocks, so the pass and stepping_men ask the same question of the same reading.

var units: Array
## Each block's half-extents and grid rotation, read once per tick rather than once per pair: a
## block in a relief swap reads its extents off the live slots, an O(soldiers) rebuild. A promotion
## or demotion inside the pass keeps the headcount and the grid, so the reading stays exact for the
## rest of the pass.
var halves: Array[Vector2] = []
var angles := PackedFloat64Array()
## How far each block reaches at the most, whichever way: its half-diagonal.
var reaches := PackedFloat64Array()
## A block above `edge_gap_max` men is judged by its centre for its own tier decision; every other
## block by the edge gap, the big enemy's reach included (see FormationTier.judged_by_edge).
var by_edge: Array[bool] = []


func _init(p_units: Array, edge_gap_max: int) -> void:
	units = p_units
	halves.resize(units.size())
	angles.resize(units.size())
	reaches.resize(units.size())
	by_edge.resize(units.size())
	for i in units.size():
		var w := units[i] as Unit
		if w != null and w.state != Unit.State.DEAD:
			by_edge[i] = FormationTier.judged_by_edge(w.max_soldiers, edge_gap_max)
			halves[i] = w.tier_half_extents()
			angles[i] = w.soldier_block_world_angle()
			reaches[i] = halves[i].length()


## The distance from unit `i` (a live one) to its nearest enemy: by the gap between the two blocks'
## edges when it is edge-judged (a deep block's front can stand hundreds of wu ahead of its centre),
## by the centre distance when it is not. INF with no enemy in play.
func nearest(i: int) -> float:
	var u := units[i] as Unit
	var nearest_gap: float = INF
	for j in units.size():
		var e := units[j] as Unit
		if e == null or e.team == u.team or e.state == Unit.State.DEAD:
			continue
		var between: Vector2 = e.position - u.position
		var gap: float = between.length()
		# One whose blocks' corners could not come nearer than the nearest so far is no nearer. The
		# margin is far more than the rounding of the reaches.
		if gap - (reaches[i] + reaches[j]) * 1.001 >= nearest_gap:
			continue
		if by_edge[i]:
			gap = FormationTier.edge_gap(gap,
					FormationTier.support_reach(halves[i], angles[i], between),
					FormationTier.support_reach(halves[j], angles[j], -between))
		if gap < nearest_gap:
			nearest_gap = gap
	# A unit whose target routs counts the centre distance to that quarry as one more gap:
	# the one routing unit measured for its tier.
	var quarry = u.target_enemy if is_instance_valid(u.target_enemy) else null
	if quarry != null and quarry.state == Unit.State.ROUTING and quarry.team != u.team:
		nearest_gap = minf(nearest_gap, u.position.distance_to(quarry.position))
	return nearest_gap


## The units of `all` whose men step before a battle's first tier pass: every one but those that
## pass is to send to the far tier (a close unit of `live`, the units it judges, past `demote_range`
## that TierTransition.can_demote lets go). A unit spawns close-tier with no men on the field yet,
## and the first step would put them there, all of a far corps with them, for the one tick until the
## pass takes them off. The pass itself still decides, after that tick's orders: a unit one of them
## keeps close has its men on the field from its next step.
static func stepping_men(all: Array, live: Array, edge_gap_max: int, demote_range: float) -> Array:
	var gaps := TierGaps.new(live, edge_gap_max)
	var reinforced: Dictionary = TierTransition.live_reinforcement_targets(live)
	var out: Array = all.duplicate()
	for i in live.size():
		var u := live[i] as Unit
		if u == null or u.state == Unit.State.DEAD \
				or not TierTransition.can_demote(u, reinforced.has(u)):
			continue
		var gap: float = gaps.nearest(i)
		if gap != INF and FormationTier.gap_demotes(gap, demote_range):
			out.erase(u)
	return out
