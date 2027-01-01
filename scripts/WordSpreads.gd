class_name WordSpreads
extends RefCounted
## How the word gets about in an army that passes it on by mouth. Nobody in the line can see the whole
## of it, so nobody picks a way for the word: each unit that has it shouts it over to every neighbour
## within a shout, and each hears it first from whoever had it soonest. So it comes to a unit by the
## quickest way there is, which is not always the one through the fewest units: a long front takes the
## word a while to run along, and two short blocks beside it may have passed it on by then.
##
## Time is counted in ground: the word goes along a front at a shout in the time one shout takes, so a
## shout over to the next unit counts as that much ground.


## The unit that `goal` first has the word by way of, among those who are told it next by `holder`,
## whose officer at `at` has it now (or by the general at `at`, when `holder` is null). `own` are the
## units that pass it on. Null when it cannot get there, as some gap on every way is wider than `shout`.
static func first_told(at: Vector2, holder: Unit, goal: Unit, own: Array, shout: float) -> Unit:
	var told: Dictionary = {}      # uid -> true, once it has the word
	var heard: Dictionary = {}     # uid -> [when, where its officer stands who heard, who was told first]
	var teller: Unit = holder
	var from: Vector2 = at
	var when: float = 0.0
	var first: Unit = null
	var units: Array = WordAlongLine.nearest_first(own, at)
	var half: Dictionary = {}      # uid -> its block's half extents
	for u: Unit in units:
		half[u.uid] = u._formation_local_half_extents()
	while true:
		if teller != null:
			told[teller.uid] = true
		for u: Unit in units:
			if told.has(u.uid):
				continue
			var teller_at: Vector2 = from if teller == null else WordAlongLine.edge_toward(teller,
					u.position, half[teller.uid])
			var hearer: Vector2 = WordAlongLine.edge_toward(u, teller_at, half[u.uid])
			if teller_at.distance_to(hearer) > shout:
				continue
			var then: float = when + from.distance_to(teller_at) + shout
			if not heard.has(u.uid) or then < float(heard[u.uid][0]):
				heard[u.uid] = [then, hearer, u if first == null else first]
		teller = _next_to_hear(units, told, heard)
		if teller == null:
			return null
		when = heard[teller.uid][0]
		from = heard[teller.uid][1]
		first = heard[teller.uid][2]
		if teller == goal:
			return first
	return null


## Who hears it next: the one of `units` not yet `told` whom it reaches soonest, or null for nobody.
static func _next_to_hear(units: Array, told: Dictionary, heard: Dictionary) -> Unit:
	var next: Unit = null
	for u: Unit in units:
		if heard.has(u.uid) and not told.has(u.uid) \
				and (next == null or float(heard[u.uid][0]) < float(heard[next.uid][0])):
			next = u
	return next
