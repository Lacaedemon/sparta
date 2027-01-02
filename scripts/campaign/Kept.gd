extends RefCounted
## Takes the named fields of an object into a plain Dictionary and puts them back, for what a battle
## carries across the change of scene (CampaignState.snapshot).


static func of(from: Object, fields: Array[String]) -> Dictionary:
	var kept: Dictionary = {}
	for field: String in fields:
		kept[field] = from.get(field)
	return kept.duplicate(true)


static func put_back(onto: Object, kept: Dictionary) -> void:
	for field: String in kept:
		onto.set(field, kept[field])
