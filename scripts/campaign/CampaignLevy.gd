extends RefCounted
## How the provinces of the campaign map raise new men. Each province raises a share of the army
## it began the war with every turn, for whoever holds it, and less for a conqueror. The men fill
## the worn regiments of the army that stands there. Those left over wait in the province until
## there are enough for a new regiment, of each type its first army had in turn. Pure functions,
## no scene.

const Army = preload("res://scripts/campaign/CampaignArmy.gd")

## The share of its first army that a province raises in a turn, and what is left of that under
## a conqueror. Guesses, tuned so that most wars between AI factions end within 60 turns: no
## source gives a rate for a turn.
const RATE := 0.2
const CONQUERED := 0.5
## Shares of a regiment are added up turn by turn, so a whole one may come out a hair short.
const WHOLE := 1.0 - 1e-6


## What a province raises in a turn, in full regiments: `rate` of `first`, the army it began
## with, times `conquered` if its holder is not the faction that held it then.
static func raised(first: Array, native: bool, rate: float = RATE, conquered: float = CONQUERED) -> float:
	return Army.weight(first) * rate * (1.0 if native else conquered)


## The army of a province after `waiting` men, in full regiments, have joined it, and those who
## still wait, as {regiments, waiting, formed}. `formed` counts the new regiments the province has
## formed in the war, so that they take the types of `first` in turn.
static func join(regiments: Array, waiting: float, first: Array, formed: int = 0) -> Dictionary:
	var out: Array = []
	for r: Dictionary in regiments:
		var full: int = Army.TYPES[r["type"]]["men"]
		var add: int = clampi(floori(waiting * full + 1e-6), 0, maxi(0, full - int(r["count"])))
		waiting -= float(add) / full
		out.append(_filled(r, add))
	while waiting >= WHOLE and not first.is_empty():
		out.append(Army.regiment(first[formed % first.size()]["type"]))
		formed += 1
		waiting -= 1.0
	return {"regiments": out, "waiting": maxf(0.0, waiting), "formed": formed}


## The regiment with `add` new men in it: in good heart, with only their type's first training.
static func _filled(r: Dictionary, add: int) -> Dictionary:
	if add == 0:
		return r
	var n: int = int(r["count"]) + add
	var raw: float = Army.TYPES[r["type"]]["training"]
	return r.merged({
		"count": n,
		"morale": (float(r["morale"]) * int(r["count"]) + Army.FULL_MORALE * add) / n,
		"training": (float(r["training"]) * int(r["count"]) + raw * add) / n,
	}, true)
