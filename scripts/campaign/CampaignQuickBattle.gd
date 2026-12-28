extends RefCounted
## A battle settled on the map. The regiments (CampaignArmy) stand in line in their order, and
## each fights the foe standing nearest across from it until it breaks and leaves the field. The
## side with none standing has lost. A regiment with more than one foe upon it loses heart as in a
## battle that is played out (UnitMorale), so a side that is beaten at one place soon gives way
## at the next. Pure functions: the chance in a battle comes in as each side's `edge`.

const CampaignArmyRef = preload("res://scripts/campaign/CampaignArmy.gd")
const Figures = preload("res://scripts/campaign/CampaignQuickBattleFigures.gd")

const STEP_S := 0.5


## The outcome, as CampaignState.resolve_attack takes it. Each side's `edge` (above 0)
## multiplies the foes it fells.
static func fight(attacker: Array, defender: Array, attacker_edge: float = 1.0, defender_edge: float = 1.0,
		learnt: float = CampaignArmyRef.LEARNT_IN_A_FIGHT) -> Dictionary:
	var lines: Array = [_line(attacker, attacker_edge), _line(defender, defender_edge)]
	var seconds: float = Figures.UNFOUGHT_S
	while lines.all(func(line: Array) -> bool: return line.any(_stands)):
		for i in [0, 1]:
			for r: Dictionary in lines[i]:
				r["foe"] = _across(r, lines[1 - i]) if _stands(r) else {}
				r["upon"] = 0.0
		for r: Dictionary in lines[0] + lines[1]:
			if not r["foe"].is_empty():
				r["foe"]["upon"] += r["men"]
				r["foe"]["lost"] += r["men"] * r["edge"] * STEP_S * Figures.FELLS[r["type"]][r["foe"]["type"]] \
						* exp(Figures.TRAINING_TELLS * (r["skill"] - r["foe"]["skill"]))
		for r: Dictionary in lines[0] + lines[1]:
			_lose_heart(r)
		for r: Dictionary in lines[0] + lines[1]:
			_take_losses(r)
		seconds += STEP_S
	return {"attacker_won": lines[0].any(_stands), "attacker": _left(attacker, lines[0], learnt),
			"defender": _left(defender, lines[1], learnt), "seconds": seconds}


static func _line(army: Array, edge: float) -> Array:
	var out: Array = []
	for r: Dictionary in army:
		out.append({"type": r["type"], "men": float(r["count"]), "came": float(r["count"]), "edge": edge,
				"skill": r["training"] - CampaignArmyRef.TYPES[r["type"]]["training"], "place": out.size() - (army.size() - 1) / 2.0,
				"shaken": Figures.MORALE_TELLS * (1.0 - r["morale"] / CampaignArmyRef.FULL_MORALE), "lost": 0.0, "upon": 0.0, "broke": false})
	return out


static func _stands(r: Dictionary) -> bool:
	return not r["broke"]


static func _across(r: Dictionary, foes: Array) -> Dictionary:
	return foes.filter(_stands).reduce(func(best: Dictionary, f: Dictionary) -> Dictionary:
			return f if absf(f["place"] - r["place"]) < absf(best["place"] - r["place"]) else best)


## A step's worth of what the foes upon `r` cost it in heart, beyond what the one across from it
## does: that much is in its measured breaking point already.
static func _lose_heart(r: Dictionary) -> void:
	if not r["foe"].is_empty():
		r["shaken"] += STEP_S * maxf(0.0, _heart_lost(r["men"], r["upon"]) - _heart_lost(r["men"], r["foe"]["men"]))


static func _take_losses(r: Dictionary) -> void:
	if r["foe"].is_empty():
		return
	r["men"] = maxf(0.0, r["men"] - r["lost"])
	r["lost"] = 0.0
	var at: float = Figures.BREAKS_AT[r["type"]][r["foe"]["type"]]
	if r["men"] <= r["came"] * (at + (1.0 - at) * r["shaken"]):
		r["broke"] = true
		r["men"] *= Figures.GETS_AWAY[r["type"]][r["foe"]["type"]]


## The share of its heart that a regiment of `men` loses in a second with `foes` upon it.
static func _heart_lost(men: float, foes: float) -> float:
	var ratio: float = men / maxf(1.0, foes)
	var loss: float = UnitMorale.OUTNUMBERED_MORALE_EROSION_PER_SEC * maxf(0.0, 1.0 - ratio)
	if ratio < UnitMorale.COMBAT_BALANCE_LOSING:
		loss += UnitMorale.LOSING_DECISIVELY_COMBAT_MORALE_EROSION_PER_SEC
	elif ratio < UnitMorale.COMBAT_BALANCE_BALANCED:
		loss += UnitMorale.LOSING_COMBAT_MORALE_EROSION_PER_SEC
	return loss / CampaignArmyRef.FULL_MORALE


## The regiments of `army` with men left, those that broke with a rallied regiment's morale.
static func _left(army: Array, line: Array, learnt: float) -> Array:
	var out: Array = []
	for i in range(army.size()):
		var men: int = roundi(line[i]["men"])
		if men > 0:
			out.append(CampaignArmyRef.regiment(army[i]["type"], men,
					Unit.RALLY_MORALE if line[i]["broke"] else army[i]["morale"],
					CampaignArmyRef.hardened(army[i]["training"], learnt)))
	return out
