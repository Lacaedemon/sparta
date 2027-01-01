class_name DoctrineRegistry
## Phase 3 of the chain-of-command battle AI (docs/battle-ai-design.md): loads doctrine
## profile data files (data/doctrines/*.json) into the plain Dictionaries General.gd reads.
## Mirrors LoadoutRegistry's "load once, O(1) dictionary lookup, no per-call allocation"
## pattern and CampaignLoader's "parse_*() is pure, load_*() reads the file" split, so the
## parsing itself is directly unit-testable without touching the filesystem.
##
## A doctrine profile authored by a non-programmer needs only:
##   name                       display name (for debug/tooling use; the runtime never
##                              branches on it).
##   plans                      array of plan-name strings this doctrine knows (see
##                              General.gd's PLAN_* constants for the recognised names).
##   envelop_ratio_threshold    General.select_plan picks "envelop" (if it's in `plans`) once
##                              the team's own living-unit count is at least this multiple of
##                              the enemy's; otherwise "advance_line" (or the base plan).
##                              A low threshold picks envelop readily (aggressive); a high
##                              one needs a lopsided advantage first (cautious). REQUIRED of
##                              every profile, including one whose `plans` omits "envelop" --
##                              select_plan never reads it there, so the value is inert rather
##                              than a claim that the doctrine envelops (screening.json is the
##                              shipped example). Omitting it fails the whole profile to {},
##                              which silently reverts that army to the built-in defaults.
##   envelop_wings              optional: "one" (the default) sends units round one end of the
##                              enemy's line, "both" round both (WingsSent).
##   envelop_onto               optional: "flank" or "rear", where they fall on him
##                              (RoundTheFlank). Left out, horse take the rear and foot the flank.
##   wing_share                 optional, 0.0-1.0: the part of the line sent in each wing; a
##                              third if left out.
##   defend_ratio_threshold     optional: General.select_plan picks "defend" (if known) when
##                              the team's active unit ratio drops at or below this threshold
##                              (e.g. falling back to defense when outnumbered).
##   reserve_fraction           0.0-1.0: the fraction of the team's own units held back as
##                              reserves instead of joining an active subcommander group.
##   reserve_commit_morale_threshold
##                              once the active groups' units-weighted average morale drops
##                              below this, reserves fold into the active groups. A high
##                              threshold commits at the first sign of trouble; a low one holds
##                              reserves until the line is close to breaking.
##   skirmisher_screen          optional: whether this doctrine pushes its light troops out
##                              ahead of the heavy line during the approach and recalls them
##                              through its intervals as the enemy closes (SkirmisherScreen).
##                              Absent means no screen, so every doctrine without the key
##                              keeps the behaviour it had before the directive existed.
##   reserve_instructions       optional: what the officers of the reserve are told before the battle
##                              (StandingInstructions), an array of {"when", "go"}. "when" is
##                              "friends_surrounded", "friends_taken_in_flank" or
##                              "horse_round_the_wing" (FoeComeRound); "go" is "own_sight" or
##                              "signal". second_line.json and fourth_line.json are the shipped
##                              examples. Absent means they are told nothing.
##   pursue_routers             whether UnitLeader's fallback targeting chases down a routing
##                              enemy (true) or leaves it be, holding the line instead (false).
##   subcommander_rank          phase 4 (docs/battle-ai-design.md): the period/faction rank
##                              title a group's AI subcommander is known by when the player
##                              delegates a unit group to it (e.g. a Marian-era Roman army's
##                              "Tribune") -- pure flavor text, read by PlayerDelegation.
##                              subcommander_rank_title and shown in the HUD's unit info panel
##                              (see OfficerRank.title_for for the per-unit, non-doctrine-driven
##                              analogue this complements).
##
## Doctrine data has no runtime dependency beyond plain JSON -- LLMs may draft it offline (see
## the design doc's "Doctrine profiles are data; LLMs stay offline" section), but the runtime
## here is a deterministic dictionary lookup like every other data table in this game.

const DOCTRINE_DIR := "res://data/doctrines/"

const REQUIRED_KEYS := [
	"name", "plans", "envelop_ratio_threshold", "reserve_fraction",
	"reserve_commit_morale_threshold", "pursue_routers", "subcommander_rank",
]

## The named forms of going round the enemy's flank, by the key that picks each.
const ENVELOP_FORMS := {
	"envelop_wings": [WingsSent.ONE_WING, WingsSent.BOTH_WINGS],
	"envelop_onto": [RoundTheFlank.ONTO_FLANK, RoundTheFlank.ONTO_REAR],
}

## Cache: doctrine id (filename stem, e.g. "aggressive") -> parsed Dictionary. Built lazily on
## first lookup (not at class load like LoadoutRegistry's literal tables, since these are files
## on disk), but every doctrine loaded is then O(1) to re-fetch, and never mutated after load.
static var _cache: Dictionary = {}


## The parsed doctrine profile for `id` (e.g. "aggressive"), or {} if the file is missing or
## malformed. Reads data/doctrines/<id>.json the first time `id` is requested; later calls are
## a plain dictionary lookup.
static func doctrine(id: String) -> Dictionary:
	if _cache.has(id):
		return _cache[id]
	var parsed: Dictionary = load_doctrine(DOCTRINE_DIR.path_join(id + ".json"))
	_cache[id] = parsed
	return parsed


## Read and parse a doctrine profile from `path` (res://...). Returns {} on any error. Split
## from parse_doctrine() (pure) so the parsing/validation logic is unit-testable without
## touching the filesystem, mirroring CampaignLoader.load_map/parse_map.
static func load_doctrine(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_warning("Doctrine profile: file not found: %s" % path)
		return {}
	var text := FileAccess.get_file_as_string(path)
	if text == "":
		push_warning("Doctrine profile: empty or unreadable file: %s" % path)
		return {}
	var json := JSON.new()
	if json.parse(text) != OK:
		push_warning("Doctrine profile: invalid JSON in %s (line %d): %s"
				% [path, json.get_error_line(), json.get_error_message()])
		return {}
	if typeof(json.data) != TYPE_DICTIONARY:
		push_warning("Doctrine profile: %s must contain a JSON object" % path)
		return {}
	return parse_doctrine(json.data)


## Validate and convert an already-parsed doctrine dict into the in-memory format (typed plan
## array, clamped reserve fraction). Returns {} on any error.
static func parse_doctrine(raw: Dictionary) -> Dictionary:
	for key in REQUIRED_KEYS:
		if not raw.has(key):
			push_warning("Doctrine profile: missing required key '%s'" % key)
			return {}
	var raw_plans: Variant = raw["plans"]
	if typeof(raw_plans) != TYPE_ARRAY or raw_plans.is_empty():
		push_warning("Doctrine profile: 'plans' must be a non-empty array")
		return {}
	var plans: Array[String] = []
	for p in raw_plans:
		plans.append(str(p))
	var out: Dictionary = {
		"name": str(raw.get("name", "Doctrine")),
		"plans": plans,
		"envelop_ratio_threshold": float(raw["envelop_ratio_threshold"]),
		"reserve_fraction": clampf(float(raw["reserve_fraction"]), 0.0, 1.0),
		"reserve_commit_morale_threshold": float(raw["reserve_commit_morale_threshold"]),
		"pursue_routers": bool(raw["pursue_routers"]),
		"subcommander_rank": str(raw["subcommander_rank"]),
	}
	if raw.has("defend_ratio_threshold"):
		out["defend_ratio_threshold"] = float(raw["defend_ratio_threshold"])
	for key in ENVELOP_FORMS:
		if raw.has(key):
			if raw[key] not in ENVELOP_FORMS[key]:
				push_warning("Doctrine profile: '%s' must be one of %s" % [key, ENVELOP_FORMS[key]])
				return {}
			out[key] = raw[key]
	if raw.has("wing_share"):
		out["wing_share"] = clampf(float(raw["wing_share"]), 0.0, 1.0)
	if raw.has("lines_first"):
		out["lines_first"] = int(raw["lines_first"])
	if raw.has("skirmisher_screen"):
		out["skirmisher_screen"] = bool(raw["skirmisher_screen"])
	if raw.has("reserve_instructions"):
		out["reserve_instructions"] = parse_reserve_instructions(raw["reserve_instructions"])
	return out


## A doctrine's "reserve_instructions", less any that name an event or a way of going not known here.
static func parse_reserve_instructions(raw: Variant) -> Array:
	var out: Array = []
	if typeof(raw) != TYPE_ARRAY:
		push_warning("Doctrine profile: 'reserve_instructions' must be an array")
		return out
	for item in raw:
		if typeof(item) == TYPE_DICTIONARY and item.get("when") in FoeComeRound.EVENTS \
				and item.get("go") in StandingInstructions.WAYS:
			out.append({"when": item["when"], "go": item["go"]})
		else:
			push_warning("Doctrine profile: reserve instruction not understood: %s" % str(item))
	return out


## Every doctrine id with a data file on disk, sorted -- for tooling/tests that want to iterate
## the roster without hard-coding filenames.
static func doctrine_ids() -> PackedStringArray:
	var out: PackedStringArray = []
	var dir := DirAccess.open(DOCTRINE_DIR)
	if dir == null:
		return out
	dir.list_dir_begin()
	var fname := dir.get_next()
	while fname != "":
		if fname.ends_with(".json"):
			out.append(fname.trim_suffix(".json"))
		fname = dir.get_next()
	dir.list_dir_end()
	out.sort()
	return out
