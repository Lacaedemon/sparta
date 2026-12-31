class_name ModelPlan
## The plan a model makes for the enemy's general, once, before the battle. It settles what a doctrine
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
# What an army in several lines is asked in place of "reserve_fraction": its rear lines are its reserve.
const LINES_FIRST := "lines_first"

const QUESTION := """You are the general of an ancient army, making your plan before a battle.
Your officers carry it out without you: you give no orders once the fighting starts.

%s
Decide:
- plan: "advance_line" (the whole line goes forward together), "envelop" (a wing, horse if it can, goes round
  the flank of the enemy while the rest hold him in front) or "defend" (hold the ground and receive him).
%s
- reserve_commit_morale: the reserve, or its next line, joins the fight once the morale of the men in it falls
  below this, 0 to 100.
- pursue_routers: whether your men chase foes who run.
- skirmisher_screen: whether light troops go out ahead of the line.
- reserve_instructions: up to %d things the officers of the reserve are told beforehand. "when" is
  "friends_surrounded" (a friend is pressed from two sides), "friends_taken_in_flank" (a foe attacks a
  friend from beside or behind) or "horse_round_the_wing" (enemy horse come round the side of the line).
  "go" is "own_sight" (the officer goes when he sees it himself) or "signal" (he waits for yours).
- reason: one or two sentences on why.

Answer with one JSON object with exactly those keys, and nothing else."""


const HELD_BACK := """- reserve_fraction: the part of your units held back behind the line, 0 to %s. It is rounded down to
  whole units, taken from the end of the list above."""
const LINES_IN := """- lines_first: how many of your %d lines go in from the start, 1 to %d. The others wait behind as the
  reserve, and go in one after another."""


## `lines` is how many lines his army is drawn up in.
static func question(brief: String, lines: int = 1) -> String:
	var back: String = HELD_BACK % MOST_HELD_BACK if lines < 2 else LINES_IN % [lines, lines]
	return QUESTION % [brief, back, MOST_INSTRUCTIONS]


## What `text` holds as JSON, or null: anything may come back, and none of it is an error of the game.
static func as_json(text: String) -> Variant:
	var json := JSON.new()
	return json.data if json.parse(text) == OK else null


## The plan in a model's `answer`, whose JSON may stand in a fenced block or have a line around it.
static func read_from(answer: String) -> Dictionary:
	var from: int = maxi(answer.find("{"), 0)
	return checked(as_json(answer.substr(from, answer.rfind("}") - from + 1)))


## `raw` as a plan with every key present and in range, or {} when it is not one. A number out of range
## or an instruction not known here refuses the whole of it: a plan half understood is not his plan.
static func checked(raw: Variant) -> Dictionary:
	if typeof(raw) == TYPE_DICTIONARY and raw.has(LINES_FIRST):
		if not (raw[LINES_FIRST] is float or raw[LINES_FIRST] is int) or raw[LINES_FIRST] < 1:
			return {}
		raw = raw.merged({"reserve_fraction": 0.0})
	if typeof(raw) != TYPE_DICTIONARY or not raw.has_all(KEYS) or not raw["plan"] in PLANS:
		return {}
	if not (_within(raw["reserve_fraction"], MOST_HELD_BACK) and _within(raw["reserve_commit_morale"], 100.0)
			and raw["pursue_routers"] is bool and raw["skirmisher_screen"] is bool
			and raw["reserve_instructions"] is Array and raw["reason"] is String):
		return {}
	var told: Array = raw["reserve_instructions"]
	if told.size() > MOST_INSTRUCTIONS or not told.all(_is_instruction):
		return {}
	var plan: Dictionary = {
		"plan": raw["plan"], "reserve_fraction": _kept(raw["reserve_fraction"]),
		"reserve_commit_morale": _kept(raw["reserve_commit_morale"]),
		"pursue_routers": raw["pursue_routers"], "skirmisher_screen": raw["skirmisher_screen"],
		"reserve_instructions": told.map(func(i: Dictionary) -> Dictionary: return {"when": i["when"], "go": i["go"]}),
		"reason": raw["reason"].left(LONGEST_REASON),
	}
	if raw.has(LINES_FIRST):
		plan[LINES_FIRST] = int(raw[LINES_FIRST])
	return plan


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
		LINES_FIRST: plan.get(LINES_FIRST, 1),
	})


static func _within(value: Variant, most: float) -> bool:
	return (value is float or value is int) and value >= 0.0 and value <= most


## The number as a replay file gives it back, so that the battle and its replay fight by the same one.
static func _kept(value: float) -> float:
	return String.num(value, DECIMALS).to_float()


static func _is_instruction(item: Variant) -> bool:
	return item is Dictionary and item.get("when") in FoeComeRound.EVENTS \
			and item.get("go") in StandingInstructions.WAYS
