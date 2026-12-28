extends RefCounted
## A battle settled on the map. The regiments (CampaignArmy) stand in line in their order, and
## each fights the foe standing nearest across from it until it breaks and leaves the field. The
## side with none standing has lost. A regiment with more than one foe upon it loses heart as in a
## battle that is played out (UnitMorale), so a line that is beaten at one place soon gives way
## at the next. The chance in a battle comes in as each side's `edge`.
const CampaignArmyRef = preload("res://scripts/campaign/CampaignArmy.gd")
const Figures = preload("res://scripts/campaign/CampaignQuickBattleFigures.gd")

const STEP_S := 0.5


## The outcome, as CampaignState.resolve_attack takes it. Each side's `edge` (above 0)
## multiplies the foes it fells.
static func fight(attacker: Array, defender: Array, attacker_edge: float = 1.0, defender_edge: float = 1.0,
		learnt: float = CampaignArmyRef.LEARNT_IN_A_FIGHT, figures: Figures = Figures.new()) -> Dictionary:
	var lines: Array = [_line(attacker, attacker_edge, figures), _line(defender, defender_edge, figures)]
	var seconds: float = figures.unfought_s
	while lines.all(func(line: Array) -> bool: return line.any(_stands)):
		for i in [0, 1]:
			for r: Dictionary in lines[i]:
				r["foe"] = _across(r, lines[1 - i]) if _stands(r) else {}
		for r: Dictionary in lines[0] + lines[1]:
			if not r["foe"].is_empty():
				r["foe"]["lost"] += r["men"] * r["edge"] * STEP_S * figures.fells[r["type"]][r["foe"]["type"]] \
						* exp(figures.training_tells * (r["skill"] - r["foe"]["skill"]))
		for i in [0, 1]:
			for r: Dictionary in lines[i]:
				_lose_heart(r, lines[1 - i], figures)
		for r: Dictionary in lines[0] + lines[1]:
			_take_losses(r, figures)
		seconds += STEP_S
	var won: bool = lines[0].any(_stands)
	return {"attacker_won": won, "attacker": _left(attacker, lines[0], learnt, false),
			"defender": _left(defender, lines[1], learnt, not won), "seconds": seconds}


static func _line(army: Array, edge: float, figures: Figures) -> Array:
	var out: Array = []
	for r: Dictionary in army:
		out.append({"type": r["type"], "men": float(r["count"]), "came": float(r["count"]), "edge": edge,
				"skill": r["training"] - CampaignArmyRef.TYPES[r["type"]]["training"],
				"place": out.size() - (army.size() - 1) / 2.0,
				"shaken": figures.morale_tells * (1.0 - r["morale"] / CampaignArmyRef.FULL_MORALE), "lost": 0.0,
				"foe": {}, "broke": false})
	return out


static func _stands(r: Dictionary) -> bool:
	return not r["broke"]


static func _across(r: Dictionary, foes: Array) -> Dictionary:
	return foes.filter(_stands).reduce(func(best: Dictionary, f: Dictionary) -> Dictionary:
			return f if absf(f["place"] - r["place"]) < absf(best["place"] - r["place"]) else best)


## The men upon `r`: all of those who fight it, and a share of a foe that stands beside them.
static func _men_upon(r: Dictionary, foes: Array, figures: Figures) -> float:
	var men: float = 0.0
	for f: Dictionary in foes.filter(_stands):
		if is_same(f["foe"], r) or is_same(r["foe"], f):
			men += f["men"]
		elif absf(f["place"] - r["place"]) <= figures.beside_places:
			men += f["men"] * figures.reaches_beside
	return men


## A step's worth of what the foes upon `r` cost it in heart, beyond what the one across from it
## does: that much is in its measured breaking point already.
static func _lose_heart(r: Dictionary, foes: Array, figures: Figures) -> void:
	if not r["foe"].is_empty():
		r["shaken"] += STEP_S * maxf(0.0, figures.heart_lost(r["men"], _men_upon(r, foes, figures)) \
				- figures.heart_lost(r["men"], r["foe"]["men"]))


static func _take_losses(r: Dictionary, figures: Figures) -> void:
	if r["foe"].is_empty():
		return
	r["men"] = maxf(0.0, r["men"] - r["lost"])
	r["lost"] = 0.0
	var at: float = figures.breaks_at[r["type"]][r["foe"]["type"]]
	if r["men"] <= r["came"] * (at + (1.0 - at) * r["shaken"]):
		r["broke"] = true
		r["men"] *= figures.gets_away[r["type"]][r["foe"]["type"]]


## The regiments of `army` with men left, those that broke with a rallied regiment's morale. One
## that still stands has a man left at the least, and so has a side that `holds` the ground.
static func _left(army: Array, line: Array, learnt: float, holds: bool) -> Array:
	var out: Array = []
	for i in range(army.size()):
		line[i]["foe"] = {}   # two that fought hold each other, and would never be freed
		var last: bool = holds and out.is_empty() and i == army.size() - 1
		var men: int = maxi(roundi(line[i]["men"]), 1 if last or not line[i]["broke"] else 0)
		if men > 0:
			out.append(CampaignArmyRef.regiment(army[i]["type"], men,
					Unit.RALLY_MORALE if line[i]["broke"] else army[i]["morale"],
					CampaignArmyRef.hardened(army[i]["training"], learnt)))
	return out
