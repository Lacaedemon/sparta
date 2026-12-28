class_name ModelPlan
## A plan made for the enemy's general before the battle, as a model may make one. It settles what a doctrine
## settles (DoctrineRegistry) and nothing else: how the army means to fight, how much of it he holds
## back and when he sends that in, and what its officers are told beforehand. It names no point on the
## field and no unit's path, so General, Subcommander and UnitLeader carry it out as they do any doctrine.

const PLANS := [General.PLAN_ADVANCE_LINE, General.PLAN_ENVELOP, General.PLAN_DEFEND]
const MOST_HELD_BACK := 0.5
const MOST_INSTRUCTIONS := 3
const LONGEST_REASON := 400
const DECIMALS := 3   # few enough to come back the same from a replay file
const KEYS := ["plan", "reserve_fraction", "reserve_commit_morale", "pursue_routers",
		"skirmisher_screen", "reserve_instructions", "reason"]


## `raw` as a plan with every key present and in range, or {} when it is not one. A number out of range
## or an instruction not known here refuses the whole of it: a plan half understood is not his plan.
static func checked(raw: Variant) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY or not raw.has_all(KEYS) or not raw["plan"] in PLANS:
		return {}
	if not (_within(raw["reserve_fraction"], MOST_HELD_BACK) and _within(raw["reserve_commit_morale"], 100.0)
			and raw["pursue_routers"] is bool and raw["skirmisher_screen"] is bool
			and raw["reserve_instructions"] is Array and raw["reason"] is String):
		return {}
	var told: Array = raw["reserve_instructions"]
	if told.size() > MOST_INSTRUCTIONS or not told.all(_is_instruction):
		return {}
	return {
		"plan": raw["plan"], "reserve_fraction": _kept(raw["reserve_fraction"]),
		"reserve_commit_morale": _kept(raw["reserve_commit_morale"]),
		"pursue_routers": raw["pursue_routers"], "skirmisher_screen": raw["skirmisher_screen"],
		"reserve_instructions": told.map(func(i: Dictionary) -> Dictionary: return {"when": i["when"], "go": i["go"]}),
		"reason": raw["reason"].left(LONGEST_REASON),
	}


## `plan` (as `checked` returns it) as the doctrine the general fights by. A general who has settled on
## going round the flanks does so at any odds, so the odds an ordinary doctrine waits for are nought.
static func doctrine(plan: Dictionary) -> Dictionary:
	if plan.is_empty():
		return {}
	var flanks: bool = plan["plan"] == General.PLAN_ENVELOP
	return DoctrineRegistry.parse_doctrine({
		"name": "Made before the battle", "envelop_ratio_threshold": 0.0,
		"plans": [General.PLAN_ADVANCE_LINE, General.PLAN_ENVELOP] if flanks else [plan["plan"]],
		"reserve_fraction": plan["reserve_fraction"],
		"reserve_commit_morale_threshold": plan["reserve_commit_morale"],
		"pursue_routers": plan["pursue_routers"], "skirmisher_screen": plan["skirmisher_screen"],
		"reserve_instructions": plan["reserve_instructions"], "subcommander_rank": "Legate",
	})


static func _within(value: Variant, most: float) -> bool:
	return (value is float or value is int) and value >= 0.0 and value <= most


## The number as a replay file gives it back, so that the battle and its replay fight by the same one.
static func _kept(value: float) -> float:
	return String.num(value, DECIMALS).to_float()


static func _is_instruction(item: Variant) -> bool:
	return item is Dictionary and item.get("when") in FoeComeRound.EVENTS \
			and item.get("go") in StandingInstructions.WAYS
