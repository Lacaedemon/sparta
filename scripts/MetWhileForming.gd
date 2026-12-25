class_name MetWhileForming
extends RefCounted
## A unit holding to change its files or dress its ranks before a march, and a foe who comes up to it
## before it is done. Its men fight the foe in their reach, and the march waits. When he is beaten or
## gone, they finish forming and set off.
## A unit already in a fight when it is ordered off breaks it off instead: it holds to form for nobody.


## Whether `unit`, holding to re-form, has a foe to fight first. He becomes its target, as one it is
## ordered to attack would be.
static func fights(unit: Unit) -> bool:
	var leaf: Order = unit.active_leaf()
	if unit.current_order.breaking_off:
		return false
	if unit.state == Unit.State.FIGHTING and not leaf.reform_met_foe:
		return false
	var foe: Unit = _foe(unit)
	if foe != null:
		leaf.reform_met_foe = true
		unit.target_enemy = foe
	elif leaf.reform_met_foe:   # nobody left in reach: they go on forming, and follow nobody
		leaf.reform_met_foe = false
		unit.target_enemy = null
		unit.state = Unit.State.IDLE
		# The fight has moved and turned them: they form on the ground they hold now, each at a place
		# near him, to the front they were ordered to.
		if unit.deploy_facing != Vector2.ZERO:
			unit.facing = unit.deploy_facing
		unit._reform_where_men_stand()
	return foe != null


## Whether `unit`, holding to re-form on its way out of a fight, has been followed: it goes at once.
static func leaves(unit: Unit) -> bool:
	return unit.current_order.breaking_off and _foe(unit) != null


## The foe `unit` fights: the one it is fighting while he stays in contact, else the nearest who is.
static func _foe(unit: Unit) -> Unit:
	var nearest: Unit = null
	var least: float = INF
	for foe: Unit in unit._adjacent_engaged_enemy_units():
		var d_sq: float = unit.position.distance_squared_to(foe.position)
		if foe.state == Unit.State.ROUTING or not unit.in_melee_contact(foe,
				UnitTargeting.melee_contact_distance(unit.attack_range, Unit.RADIUS, foe), d_sq):
			continue
		if foe == unit.target_enemy:
			return foe
		if d_sq < least:
			least = d_sq
			nearest = foe
	return nearest
