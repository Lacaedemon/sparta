extends RefCounted
## What the armies on the campaign map eat (docs/campaign-layer-design.md, "Logistics"). Each province
## has food in it, which its land slowly grows again. An army eats of the province it is in and fills
## its packs there. Once the land is bare it lives off its packs, and after that it goes hungry: its men
## lose heart and go home. Food is counted in rations, what one man eats in a day.

const CampaignStateRef = preload("res://scripts/campaign/CampaignState.gd")
const Supply = preload("res://scripts/campaign/CampaignSupply.gd")

## What travels with the state through a battle (snapshot).
const KEPT: Array[String] = ["on", "left", "eats", "feeds", "least", "full_days", "carries", "days_in_a_turn", "arrives", "disheartens", "deserts"]

var on: bool = false
## Province id -> the rations left in it. One that is missing is full.
var left: Dictionary = {}
## What a man of each type eats, his beast with him. About 3 lb of grain a day for a man and 10 lb of
## feed for a horse, after Engels' reckoning for Alexander's army. Polybius (6.39) has three times that.
var eats: Dictionary = {"Spearmen": 1.0, "Infantry": 1.0, "Archers": 1.0, "Cavalry": 1.0 + 10.0 / 3.0}
## What a province grows on an average day, as a multiple of what the army it began the war with eats, and
## in rations at the least. It holds `full_days` of that when it is full. These and the rest are our own figures.
var feeds: float = 1.5
var least: float = 300.0
var full_days: float = 30.0
## For how many days an army carries food, and how many days go by in a turn.
var carries: float = 10.0
var days_in_a_turn: int = 10
## The share of a load from home that is left after each road between two provinces. At 0 nothing is sent.
var arrives: float = 0.8
## The morale that a day without food costs, and the share of the men who leave in it.
var disheartens: float = 5.0
var deserts: float = 0.02
## The armies that have eaten the last of their food, as {faction, id (the province)}, to tell of and clear.
var ran_out: Array = []


## The rations that `regiments` eat in a day.
func eaten(regiments: Array) -> float:
	return regiments.reduce(func(sum: float, r: Dictionary) -> float: return sum + eats[r["type"]] * int(r["count"]), 0.0)


## The rations that the province `id` holds when it is full.
func holds(state: CampaignStateRef, id: int) -> float:
	return full_days * maxf(least, feeds * eaten(state.provinces[id]["first_army"]))


## The rations that it grows in a day at this time of year.
func grown(state: CampaignStateRef, id: int) -> float:
	return holds(state, id) / full_days * state.year.growth()


## The rations that lie in the province `id`.
func lies_in(state: CampaignStateRef, id: int) -> float:
	return left.get(id, holds(state, id))


## For how many days the packs of `regiments` last. An army fresh from home has them full.
func in_packs(regiments: Array) -> float:
	return regiments.reduce(func(sum: float, r: Dictionary) -> float:
			return sum + r.get("food", carries) * eats[r["type"]] * int(r["count"]), 0.0) / maxf(eaten(regiments), 1.0)


## For how many days `regiments` can live in the province `id`, INF if they need not draw on what it holds.
func lasts(state: CampaignStateRef, regiments: Array, id: int) -> float:
	var short: float = eaten(regiments) - grown(state, id) - Supply.inflow(state, state.owner_of(id), id)
	return INF if short <= 0.0 else (lies_in(state, id) + in_packs(regiments) * eaten(regiments)) / short


## One day: the land grows, and every army eats, the one in a province before those that march through.
func day(state: CampaignStateRef) -> void:
	if not on:
		return
	state.year.pass_day()
	var spares: Dictionary = Supply.spares(state)
	for id: int in state.provinces:
		left[id] = lies_in(state, id) + grown(state, id) + Supply.bring(state, state.owner_of(id), id, state.regiments_of(id), spares)
		_eat(state.regiments_of(id), id, state.owner_of(id))
		left[id] = minf(left[id], holds(state, id))
	for column: Dictionary in state.marches:
		var near: int = column["from" if column["gone_m"] * 2.0 < column["length_m"] else "to"]
		left[near] += Supply.bring(state, column["faction"], near, column["regiments"], spares)
		_eat(column["regiments"], near, column["faction"])
	state.marches = state.marches.filter(func(column: Dictionary) -> bool: return not column["regiments"].is_empty())


## `regiments` eat for a day, off the province `id` first. They can gather two days' food in a day.
func _eat(regiments: Array, id: int, faction: int) -> void:
	if regiments.is_empty():
		return
	var need: float = eaten(regiments)
	var packs: float = in_packs(regiments)
	var found: float = minf(left[id], need * minf(2.0, 1.0 + carries - packs))
	left[id] -= found
	var after: float = packs + found / need - 1.0
	for r: Dictionary in regiments:
		r["food"] = maxf(after, 0.0)
		r["morale"] = maxf(0.0, float(r["morale"]) - disheartens * maxf(-after, 0.0))
		r["count"] = int(r["count"]) - ceili(int(r["count"]) * deserts * maxf(-after, 0.0) - 1e-6)
	regiments.assign(regiments.filter(func(r: Dictionary) -> bool: return int(r["count"]) > 0))
	if packs > 0.0 and after <= 0.0:
		ran_out.append({"faction": faction, "id": id})
