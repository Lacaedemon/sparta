extends RefCounted
## A campaign army: an ordered list of regiments. Each regiment is a plain Dictionary,
## {type, count, morale, training}, so it travels through a snapshot and a battle as it is.
## Morale runs 0 to 100 and training 0 to 1, as Unit's own do. Pure functions, no scene.

## Every type a regiment can be, with the men and the training it is raised with. The names and
## the figures are those of Battle._default_loadout, and a test holds the two together.
const TYPES := {
	"Spearmen": {"men": 140, "training": 0.75},
	"Infantry": {"men": 120, "training": 0.5},
	"Archers": {"men": 90, "training": 0.3},
	"Cavalry": {"men": 80, "training": 0.6},
}
## What a province's bare "army" number raises: this many regiments, taken from this line in
## turn. It is the line a battle deploys by default.
const LINE: Array[String] = ["Spearmen", "Infantry", "Archers", "Cavalry", "Cavalry"]
const FULL_MORALE := 100.0
## The share of what a regiment has still to learn that it learns in a fight it comes through.
## A guess: no source gives a figure for how fast a unit hardens.
const LEARNT_IN_A_FIGHT := 0.1


## A regiment of `type`. A figure left negative is the type's own.
static func regiment(type: String, count: int = -1, morale: float = FULL_MORALE, training: float = -1.0) -> Dictionary:
	return {
		"type": type,
		"count": count if count >= 0 else int(TYPES[type]["men"]),
		"morale": morale,
		"training": training if training >= 0.0 else float(TYPES[type]["training"]),
	}


## `n` full regiments, off LINE in turn.
static func raise(n: int) -> Array:
	var out: Array = []
	for i in range(n):
		out.append(regiment(LINE[i % LINE.size()]))
	return out


## The regiments of a map file's list, or null, with a warning naming `where`, if one is no
## regiment. Only its type must be given.
static func parse(raw: Variant, where: String) -> Variant:
	if typeof(raw) != TYPE_ARRAY:
		push_warning("%s 'regiments' must be an array of {type, count, morale, training}" % where)
		return null
	var out: Array = []
	for r: Variant in raw:
		if typeof(r) != TYPE_DICTIONARY or not TYPES.has(str(r.get("type", ""))):
			push_warning("%s has a regiment that is none of %s: %s" % [where, ", ".join(TYPES.keys()), r])
			return null
		var own: Dictionary = regiment(str(r["type"]))
		for key: String in ["count", "morale", "training"]:
			if r.has(key) and typeof(r[key]) != TYPE_INT and typeof(r[key]) != TYPE_FLOAT:
				push_warning("%s has a regiment whose '%s' is no number: %s" % [where, key, r])
				return null
		own["count"] = int(r.get("count", own["count"]))
		own["morale"] = float(r.get("morale", own["morale"]))
		own["training"] = float(r.get("training", own["training"]))
		if own["count"] < 1 or own["morale"] <= 0.0 or own["morale"] > FULL_MORALE \
				or own["training"] < 0.0 or own["training"] > 1.0:
			push_warning("%s has a regiment with a figure out of range: %s" % [where, r])
			return null
		out.append(own)
	return out


static func men(army: Array) -> int:
	return army.reduce(func(sum: int, r: Dictionary) -> int: return sum + int(r["count"]), 0)


## What the army weighs, in full regiments: 60 of 120 infantry are half a one.
static func weight(army: Array) -> float:
	return army.reduce(func(sum: float, r: Dictionary) -> float:
			return sum + float(r["count"]) / float(TYPES[r["type"]]["men"]), 0.0)


## Its weight as a whole number, which is 0 only for an army with no men.
static func strength(army: Array) -> int:
	return 0 if army.is_empty() else maxi(1, roundi(weight(army)))


## The army with `share` of each regiment's men left. No regiment is lost while any share is.
static func thinned(army: Array, share: float) -> Array:
	var out: Array = []
	for r: Dictionary in army:
		var left: Dictionary = r.duplicate()
		left["count"] = ceili(float(r["count"]) * share)
		if left["count"] > 0:
			out.append(left)
	return out


## The training a regiment has after a fight, from what it had before and the share `learnt` of
## what it had still to learn.
static func hardened(training: float, learnt: float = LEARNT_IN_A_FIGHT) -> float:
	return minf(1.0, training + (1.0 - training) * learnt)


## The army after a rest that gives each regiment back `morale`.
static func rested(army: Array, morale: float) -> Array:
	return army.map(func(r: Dictionary) -> Dictionary:
			return r.merged({"morale": minf(FULL_MORALE, float(r["morale"]) + morale)}, true))


## The army for the player to read: "2 Cavalry (160 men), 1 Archers (45 men), morale 80%", each
## type once, in the order it stands in the army. The morale is that of the average man, and is
## left out while it is full.
static func label(army: Array) -> String:
	var by_type: Dictionary = {}
	for r: Dictionary in army:
		by_type.get_or_add(r["type"], []).append(r)
	var parts: PackedStringArray = []
	for type: String in by_type:
		parts.append("%d %s (%s)" % [by_type[type].size(), type, count_label(men(by_type[type]))])
	var morale: float = army.reduce(func(sum: float, r: Dictionary) -> float:
			return sum + float(r["morale"]) * int(r["count"]), 0.0) / maxi(1, men(army))
	if roundi(morale) < FULL_MORALE:
		parts.append("morale %d%%" % roundi(morale))
	return ", ".join(parts)


static func count_label(n: int) -> String:
	return "1 man" if n == 1 else "%d men" % n
