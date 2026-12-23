class_name PassThrough
## Whether a march through a friend's ranks is over, read off the men of both blocks. While it goes
## on, the men of the two units pass through each other (Order.friendly_target); once it is over
## they are solid to one another again, so it must not end with men still in among the others, nor
## before the two have met. Pure and static: reads the bodies, no state and no RNG.


## Over once the friend has left the line, or the last of `u`'s men has come out in front of the
## friend's foremost, or, for a unit that has no more marching or fighting to do, once no man of
## either stands in among the others: it went by without meeting them.
static func over(u: Unit, friend: Unit) -> bool:
	if not is_instance_valid(friend) or friend.state == Unit.State.DEAD \
			or friend.state == Unit.State.ROUTING:
		return true
	return room_ahead(u, friend, friend.facing) >= 0.0 \
			or not u.has_move_target and u.target_enemy == null and clear(u, friend)


## Whether the ground the two units' men stand on lies apart, along the friend's files or his ranks.
static func clear(u: Unit, friend: Unit) -> bool:
	for way: Vector2 in [friend.facing, -friend.facing, friend.facing.orthogonal(),
			-friend.facing.orthogonal()]:
		if room_ahead(u, friend, way) >= 0.0:
			return true
	return false


## The room between the hindmost of `u`'s men and the foremost of the friend's, body to body, looking
## along `way`: below zero while any of them stand level or the wrong way about.
static func room_ahead(u: Unit, friend: Unit, way: Vector2) -> float:
	var ours: Vector2 = _reach(u, way)
	var his: Vector2 = _reach(friend, way)
	return (u.position - friend.position).dot(way) + ours.x - his.y \
			- u.soldier_body_radius() - friend.soldier_body_radius()


## How far the block's men stand from its position along `way`, hindmost and foremost. A far-off
## block that keeps no bodies reaches as far as its places do.
static func _reach(u: Unit, way: Vector2) -> Vector2:
	if not u._sim_soldier_pos.is_empty():
		return ReinforceApproach.extent_along(u, way)
	var half: float = half_depth(u, u.soldier_block_world_angle(), way)
	return Vector2(-half, half)


## Half the depth along `way` of the ground `u`'s places take up, its ranks at world angle `angle`.
static func half_depth(u: Unit, angle: float, way: Vector2) -> float:
	return FormationTier.support_reach(u.soldier_block_half_extents(), angle, way)
