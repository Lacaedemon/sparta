class_name DemoPutBack
extends RefCounted
## Lets a demo dump read a unit and leave it as it found it. Some reads fill in what they find
## missing or out of date: the plan of a drill under way (Unit._refresh_explicatio_follow), and who
## stands in which file or place of the block (Unit.formation_slots). Made by a dump, between two
## ticks, such a read would settle them sooner than the battle does, from where the men stand then,
## and a battle that is dumped could go another way than one that is not.
##
## So a dump takes every variable of each unit's script before it reads (take), and puts back those
## that a read gave another value (put_back). No list of names needs to be kept. An array comes back as
## the very array the tick left, not a copy, since the battle may share it; a read must therefore
## give a variable a new array and never write into the old one. test_demo_put_back.gd holds the
## reads to that.


## Every variable of the script of `u`, by name, as it is now.
static func take(u: Unit) -> Dictionary:
	var out: Dictionary = {}
	for p in u.get_property_list():
		if p["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE:
			out[p["name"]] = u.get(p["name"])
	# The one object a read writes into: a deal of places under way notes that it is out of date.
	if u._deal_under_way != null:
		out["_deal_under_way.due"] = u._deal_under_way.due
	return out


## Put back what has another value in `u` than in `kept`, which take() gave.
static func put_back(u: Unit, kept: Dictionary) -> void:
	for field in kept:
		if field == "_deal_under_way.due":
			kept["_deal_under_way"].due = kept[field]
		elif not is_same(u.get(field), kept[field]):
			u.set(field, kept[field])
