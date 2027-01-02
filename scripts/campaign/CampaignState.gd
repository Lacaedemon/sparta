extends RefCounted
## Campaign-map game state and rules (M2) — pure logic, no scene/Node deps so
## it runs headless and is unit-tested directly (test/unit/test_campaign_state.gd).
##
## A campaign is a single war: two or more factions contest a set of provinces,
## with per-pair war/peace stances. Each province has an owner and a stationed
## army, a list of regiments (CampaignArmy). On a faction's turn each of its armies may move once
## into an adjacent province — reinforcing a friendly one or attacking an enemy one it
## is at war with. A contested fight is auto-resolved here (move_or_attack) or decided
## by the tactical battle and applied via resolve_attack (M3). A faction wins by
## owning every province.
##
## State is built from a map dictionary (see scripts/campaign/CampaignLoader.gd); only
## the dynamic fields (owner, army) and the adjacency/names are kept here — geometry
## (polygons, label positions, colours) lives with the map data for the renderer.

const CampaignArmyRef = preload("res://scripts/campaign/CampaignArmy.gd")
const CampaignLevyRef = preload("res://scripts/campaign/CampaignLevy.gd")
const CampaignQuickBattleRef = preload("res://scripts/campaign/CampaignQuickBattle.gd")
const CampaignSightRef = preload("res://scripts/campaign/CampaignSight.gd")
const CampaignFoodRef = preload("res://scripts/campaign/CampaignFood.gd")
const CampaignYearRef = preload("res://scripts/campaign/CampaignYear.gd")
const Kept = preload("res://scripts/campaign/Kept.gd")

const NO_WINNER := -1
## fell_back_to of an army that had nowhere to go.
const NOWHERE := -1

# Default truce length (in turns) applied when a faction sues for peace in normal play.
# Suing for peace is meant to carry a commitment, so the gameplay callers
# (player toggle, AI diplomacy) pass this; the low-level make_peace() still defaults to
# no truce so map-seeded stances and tests can opt out.
const DEFAULT_TRUCE_TURNS := 3

# province id -> {id, name, owner, regiments}, plus an optional deployment_gap_m (metres
# between the two spawn lines when a clash over the province is fought out) carried
# verbatim from the map data when it declares one
var provinces: Dictionary = {}
# province id -> Array[int] of adjacent province ids
var adjacency: Dictionary = {}
# The rivers that part provinces, as the map has them (BorderRiver).
var rivers: Array = []
# faction id -> display name
var faction_names: Array[String] = []
# faction id -> {name, trait} ruler dictionary. Left untyped because GDScript 4 has no
# Array[Dictionary] (typed arrays only allow built-in element types). _init() guarantees
# every element is a {name, trait} dict, and the ruler_name()/ruler_trait() accessors
# read defensively, so the loss of a static element type is contained.
var faction_rulers: Array = []

var current_faction: int = 0
var turn: int = 1

# Province ids whose army has already acted this turn (can't move again until the
# owning faction's next turn). Reset whenever play returns to a faction.
var _acted: Dictionary = {}

# Diplomacy: factions are at war by default (this is a war campaign); only
# explicitly-made peace is recorded here, as a set of normalized "a-b" pair keys.
# A faction is never at war with itself. Maps/UI can later seed/change stances via
# make_peace()/declare_war(); for now the rules layer just gates attacks on it.
var _peace: Dictionary = {}

# Truce timers: pair_key -> turns remaining until war may be declared again.
# Only present while a truce is active; absent means no truce, so war is declarable.
# Ticked down once per full round in end_turn().
var _truce: Dictionary = {}

var _rng := RandomNumberGenerator.new()

# The defender's edge on its home ground, and the range of each side's luck. In a fight settled
# here both multiply the foes a side fells (CampaignQuickBattle.fight).
const DEFENDER_BONUS := 1.2
const ROLL_MIN := 0.75
const ROLL_MAX := 1.25

# The morale a regiment gets back in a turn that its army stays where it is. A guess, tuned so
# that men who broke (Unit.RALLY_MORALE) are themselves again in about four turns.
var rest_morale: float = 20.0
# As CampaignArmy.hardened has it, for fights on the map and those fought out alike.
var learnt_in_a_fight: float = CampaignArmyRef.LEARNT_IN_A_FIGHT
# As CampaignLevy.raised has them: what a province raises in a turn, and its share if conquered.
var levy_rate: float = CampaignLevyRef.RATE
var levy_conquered: float = CampaignLevyRef.CONQUERED
# province id -> new men, in full regiments, who wait there for enough to form a regiment.
var _waiting: Dictionary = {}
# province id -> how many new regiments it has formed.
var _formed: Dictionary = {}
# The armies under way between provinces (CampaignMarches), when the campaign runs in real time.
var marches: Array = []
# What a battle settled on the map is reckoned by.
var quick_battle_figures := CampaignQuickBattleRef.Figures.new()
# What each faction knows of the map. Kept up whether the fog of war is on or not, so that a
# player who turns it on remembers what he has seen.
var sight := CampaignSightRef.new()
# What the armies eat, and what food each province has left.
var food := CampaignFoodRef.new()
# The time of year, which goes on while armies need food.
var year: CampaignYearRef


## Build from a map dict: {faction_names:[...], provinces:[{id,name,owner,army,adj}, ...],
## where a province may list its `regiments` in place of the number `army`, and may also carry an optional deployment_gap_m (metres) that rides
## along onto its live record;
## peace:[[a,b], ...]}. `peace` is optional — listed pairs start at peace, everything
## else at war. A fixed `rng_seed` (>= 0) makes auto-resolve deterministic for
## tests; -1 randomises.
func _init(map: Dictionary, rng_seed: int = -1) -> void:
	rivers = map.get("rivers", [])
	year = CampaignYearRef.new(map.get("begins", CampaignYearRef.BEGINS))
	faction_names = []
	for fname in map.get("faction_names", []):
		faction_names.append(str(fname))
	faction_rulers = []
	for r in map.get("rulers", []):
		if faction_rulers.size() >= faction_names.size():
			break
		if typeof(r) == TYPE_DICTIONARY:
			faction_rulers.append({"name": str(r.get("name", "")), "trait": str(r.get("trait", "normal"))})
		else:
			faction_rulers.append({"name": "", "trait": "normal"})
	while faction_rulers.size() < faction_names.size():
		faction_rulers.append({"name": "", "trait": "normal"})
	for p in map.get("provinces", []):
		var id := int(p["id"])
		provinces[id] = {
			"id": id,
			"name": str(p.get("name", "Province %d" % id)),
			"owner": int(p.get("owner", 0)),
			"regiments": p["regiments"].duplicate(true) if p.has("regiments") \
					else CampaignArmyRef.raise(int(p.get("army", 0))),
		}
		# Who held it when the war began, and with what, is static too: it sets the men it raises.
		provinces[id]["first_owner"] = provinces[id]["owner"]
		provinces[id]["first_army"] = provinces[id]["regiments"].duplicate(true)
		# A province's deployment gap is static campaign data (its ground, not the war's
		# state), so it rides along for the clash capture and needs no snapshot/restore.
		if p.has("deployment_gap_m"):
			provinces[id]["deployment_gap_m"] = float(p["deployment_gap_m"])
		if p.has("country"):
			provinces[id]["country"] = str(p["country"])
		var adj: Array[int] = []
		for n in p.get("adj", []):
			adj.append(int(n))
		adjacency[id] = adj
	# Optional initial diplomacy: a map may list faction pairs that start at peace
	# (everything else defaults to war). This is how a neutral faction is seeded —
	# at peace with all belligerents until someone declares war. The shape
	# check is a defensive guard, not the primary validator: CampaignLoader.parse_map
	# already rejects malformed peace entries, so a well-formed map never trips it.
	for pair in map.get("peace", []):
		if typeof(pair) == TYPE_ARRAY and pair.size() >= 2:
			# An optional third element seeds an initial truce length.
			var truce_turns := int(pair[2]) if pair.size() >= 3 else 0
			make_peace(int(pair[0]), int(pair[1]), truce_turns)
	if rng_seed >= 0:
		_rng.seed = rng_seed
	else:
		_rng.randomize()
	sight.look(self)


func owner_of(id: int) -> int:
	return int(provinces[id]["owner"])


## The strength of the army in `id`, in full regiments (CampaignArmy.strength): 0 is no army.
func army_of(id: int) -> int:
	return CampaignArmyRef.strength(regiments_of(id))


## What that army weighs in a fight (CampaignArmy.weight), for a decision to go by: army_of rounds
## it, and so a handful of men would count for as much as a regiment.
func weight_of(id: int) -> float:
	return CampaignArmyRef.weight(regiments_of(id))


func regiments_of(id: int) -> Array:
	return provinces[id]["regiments"]


func are_adjacent(a: int, b: int) -> bool:
	return adjacency.has(a) and (b in adjacency[a])


## True if the army in `from_id` may act on `to_id` this turn: same-faction mover,
## the mover holds an army that hasn't acted, the two provinces are adjacent, and —
## if `to_id` belongs to another faction — the mover is at war with that faction.
func can_move(from_id: int, to_id: int) -> bool:
	if from_id == to_id:
		return false
	if not provinces.has(from_id) or not provinces.has(to_id):
		return false
	if owner_of(from_id) != current_faction:
		return false
	if army_of(from_id) <= 0:
		return false
	if _acted.has(from_id):
		return false
	# Must be adjacent, and — entering another faction's province (occupy or attack)
	# being an act of war — the mover must be at war with them. Reinforcing your own
	# province is always allowed.
	var to_owner := owner_of(to_id)
	return are_adjacent(from_id, to_id) \
			and (to_owner == current_faction or at_war(current_faction, to_owner))


# --- diplomacy ------------------------------------------------------

func _pair_key(a: int, b: int) -> String:
	return "%d-%d" % [mini(a, b), maxi(a, b)]


## Whether factions `a` and `b` are at war. Factions are at war by default; a faction
## is never at war with itself.
func at_war(a: int, b: int) -> bool:
	if a == b:
		return false
	return not _peace.has(_pair_key(a, b))


## Put factions `a` and `b` at war (symmetric). Blocked while a truce is active
## and a no-op if a == b. Returns true if the two are now at war.
func declare_war(a: int, b: int) -> bool:
	if a == b:
		return false
	if truce_remaining(a, b) > 0:
		return false
	_peace.erase(_pair_key(a, b))
	return true


## Put factions `a` and `b` at peace (symmetric). No-op if a == b. A positive
## `truce_turns` records a truce: declaring war is blocked until it expires.
## A larger value extends an existing truce; 0 leaves any current truce untouched.
func make_peace(a: int, b: int, truce_turns: int = 0) -> void:
	if a == b:
		return
	var key := _pair_key(a, b)
	_peace[key] = true
	if truce_turns > 0:
		_truce[key] = maxi(int(_truce.get(key, 0)), truce_turns)


## Turns remaining on the truce between `a` and `b` (0 if none, or for a == b). While
## this is positive, declare_war() is blocked.
func truce_remaining(a: int, b: int) -> int:
	if a == b:
		return 0
	return int(_truce.get(_pair_key(a, b), 0))


## Tick every active truce down one turn; expired ones are removed, which just
## re-enables declaring war (it does not auto-declare). Called once per full round.
func _tick_truces() -> void:
	for key in _truce.keys():
		var left := int(_truce[key]) - 1
		if left <= 0:
			_truce.erase(key)
		else:
			_truce[key] = left


## Move/attack the army in `from_id` into `to_id`. Caller must check can_move first.
## Returns a result dict describing what happened:
##   {ok, combat, reinforced, attacker_won, from, to, attacker, defender, defender_owner}
## and, of a fight, the men each side has left and where the beaten side went (resolve_attack).
## `defender_owner` is the faction that held `to` before the move (useful for messaging
## with 3+ factions, since `to`'s owner may change on capture).
func move_or_attack(from_id: int, to_id: int) -> Dictionary:
	if not can_move(from_id, to_id):
		return {"ok": false}
	var from: Dictionary = provinces[from_id]
	var to: Dictionary = provinces[to_id]
	var result := {
		"ok": true, "combat": false, "reinforced": false, "attacker_won": true,
		"from": from_id, "to": to_id, "attacker": army_of(from_id),
		"defender": army_of(to_id), "defender_owner": int(to["owner"]),
	}

	if to["owner"] == from["owner"]:
		# Reinforce a friendly province: stacks merge.
		to["regiments"] = to["regiments"] + from["regiments"]
		from["regiments"] = []
		result["reinforced"] = true
		_mark_acted(from_id, to_id)
		sight.look(self)
		return result

	if to["regiments"].is_empty():
		# Undefended enemy/neutral province: occupy it outright.
		to["owner"] = from["owner"]
		to["regiments"] = from["regiments"]
		from["regiments"] = []
		_mark_acted(from_id, to_id)
		sight.look(self, result["defender_owner"], to_id)
		return result

	# Contested: settle it here, by what each army is made of and a little luck, then apply the
	# outcome as a fought battle's is.
	return resolve_attack(from_id, to_id, fight_on_the_map(from["regiments"], to["regiments"],
			edge_of_an_attack(from_id, to_id), DEFENDER_BONUS))


## Settle a fight between two armies here, each side's `edge` being what the ground gives it, and
## its luck coming on top.
func fight_on_the_map(attacker: Array, defender: Array, attacker_edge: float, defender_edge: float) -> Dictionary:
	var attacker_luck: float = _rng.randf_range(ROLL_MIN, ROLL_MAX)
	var defender_luck: float = _rng.randf_range(ROLL_MIN, ROLL_MAX)
	return CampaignQuickBattleRef.fight(attacker, defender, attacker_luck * attacker_edge,
			defender_luck * defender_edge, learnt_in_a_fight, quick_battle_figures)


## Whether the army of `from_id` would take `to_id` if luck favoured neither side.
func expects_to_take(from_id: int, to_id: int) -> bool:
	return CampaignQuickBattleRef.fight(regiments_of(from_id), regiments_of(to_id),
			edge_of_an_attack(from_id, to_id), DEFENDER_BONUS,
			learnt_in_a_fight, quick_battle_figures)["attacker_won"]


## What the ground between the two provinces makes of the foes an attack from `from_id` fells.
func edge_of_an_attack(from_id: int, to_id: int) -> float:
	return 1.0 if BorderRiver.between(rivers, from_id, to_id).is_empty() else quick_battle_figures.over_a_river


## Apply a decided clash, `outcome` being {attacker_won, attacker, defender, seconds}: the
## regiments each side has left, and how long the battle took if that is known. A tactical battle
## and one settled on the map both hand in that much, so they end in the same state. On a win the
## attackers hold `to`, and defenders who are left fall back (_way_back). On a loss the defenders
## hold it, and attackers who are left are back where they set out, with their move for the turn
## spent. The caller must have validated the clash (e.g. via the can_move that launched the battle).
## On top of move_or_attack's, the result has {attacker_men, defender_men, fell_back_to, seconds}:
## the men each side has left, and the province the beaten side is in, or NOWHERE if it is gone.
func resolve_attack(from_id: int, to_id: int, outcome: Dictionary) -> Dictionary:
	var from: Dictionary = provinces[from_id]
	var to: Dictionary = provinces[to_id]
	var won: bool = outcome["attacker_won"]
	var attackers: Array = outcome["attacker"]
	var defenders: Array = outcome["defender"]
	var result := {
		"ok": true, "combat": true, "reinforced": false, "attacker_won": won,
		"from": from_id, "to": to_id, "attacker": army_of(from_id),
		"defender": army_of(to_id), "defender_owner": int(to["owner"]),
		"fell_back_to": NOWHERE, "seconds": float(outcome.get("seconds", 0.0)),
		"led": str(outcome.get("led", "")),
	}
	if won:
		var back: int = take(to_id, from["owner"], attackers, defenders)
		if back == NOWHERE:
			defenders = []
		from["regiments"] = []
		_mark_acted(from_id, to_id)
		result["fell_back_to"] = back
	else:
		to["regiments"] = defenders
		from["regiments"] = attackers
		if not attackers.is_empty():
			_acted[from_id] = true
			result["fell_back_to"] = from_id
	result["attacker_men"] = CampaignArmyRef.men(attackers)
	result["defender_men"] = CampaignArmyRef.men(defenders)
	sight.look(self, result["defender_owner"] if won else from["owner"], to_id)
	return result


## The province `id` passes to `faction`, whose `regiments` hold it now. `beaten` is who is left of its
## defenders: they fall back. Returns where to, or NOWHERE: shut in on every side, they are taken.
func take(id: int, faction: int, regiments: Array, beaten: Array) -> int:
	var back: int = _way_back(id) if not beaten.is_empty() else NOWHERE
	if back != NOWHERE:
		provinces[back]["regiments"] = provinces[back]["regiments"] + beaten
	provinces[id]["owner"] = faction
	provinces[id]["regiments"] = regiments
	return back


## Where an army beaten in `id` falls back to: the neighboring province of its own side with the
## most men to stand with, of equals the lowest id, or NOWHERE.
func _way_back(id: int) -> int:
	var best: int = NOWHERE
	var ids: Array = adjacency[id].duplicate()
	ids.sort()
	for n: int in ids:
		if owner_of(n) == owner_of(id) and (best == NOWHERE \
				or CampaignArmyRef.men(regiments_of(n)) > CampaignArmyRef.men(regiments_of(best))):
			best = n
	return best


func _mark_acted(from_id: int, to_id: int) -> void:
	# The mover's origin is now empty; the army that arrived in `to` has acted.
	_acted.erase(from_id)
	_acted[to_id] = true


## End the current faction's turn: rest its armies that did not move, raise new men in its
## provinces, hand play to the next
## faction and clear the acted flags so its armies can move. `turn` increments when play wraps
## to faction 0. Returns how many men joined its armies.
func end_turn() -> int:
	for id: int in movable_provinces(current_faction):
		provinces[id]["regiments"] = CampaignArmyRef.rested(regiments_of(id), rest_morale)
	var joined: int = _raise_men(current_faction)
	var n := maxi(1, faction_names.size())
	current_faction = (current_faction + 1) % n
	_acted.clear()
	if current_faction == 0:
		turn += 1
		_tick_truces()
		for _day in range(food.days_in_a_turn):
			food.day(self)
	sight.look(self)
	return joined


## In real time, what the end of a turn brings, for every faction at once. Returns how many men
## joined the armies of `faction`.
func end_round(faction: int) -> int:
	var joined := 0
	for each: int in range(faction_names.size()):
		for id: int in provinces:
			if owner_of(id) == each:
				provinces[id]["regiments"] = CampaignArmyRef.rested(regiments_of(id), rest_morale)
		var men: int = _raise_men(each)
		joined += men if each == faction else 0
	turn += 1
	_acted.clear()
	_tick_truces()
	sight.look(self)
	return joined


## Raise a turn's new men in every province of `faction` (CampaignLevy), and return how many
## joined its armies. The rest wait where they are, for whoever holds the province.
func _raise_men(faction: int) -> int:
	var joined := 0
	for id: int in provinces:
		if owner_of(id) != faction:
			continue
		var p: Dictionary = provinces[id]
		var before: int = CampaignArmyRef.men(p["regiments"])
		var after: Dictionary = CampaignLevyRef.join(p["regiments"], _waiting.get(id, 0.0) \
				+ CampaignLevyRef.raised(p["first_army"], p["first_owner"] == faction, levy_rate, levy_conquered),
				p["first_army"], _formed.get(id, 0))
		p["regiments"] = after["regiments"]
		_waiting[id] = after["waiting"]
		_formed[id] = after["formed"]
		joined += CampaignArmyRef.men(p["regiments"]) - before
	return joined


## The faction owning every province, or NO_WINNER while the war is undecided.
func winner() -> int:
	var owners := {}
	for id in provinces:
		owners[owner_of(id)] = true
	if owners.size() == 1:
		return owners.keys()[0]
	return NO_WINNER


## Province ids owned by `faction` that still hold a movable (not-yet-acted) army.
func movable_provinces(faction: int) -> Array[int]:
	var out: Array[int] = []
	for id in provinces:
		if owner_of(id) == faction and army_of(id) > 0 and not _acted.has(id):
			out.append(int(id))
	out.sort()
	return out


func has_acted(id: int) -> bool:
	return _acted.has(id)


# --- AI-initiated diplomacy -----------------------------------------------
# The AI gets agency over war/peace, not just attacks. Heuristics are deterministic
# (no RNG) so replays and tests stay reproducible.

## Ruler name for `faction`, or "" if none was set in the campaign data.
func ruler_name(faction: int) -> String:
	if faction < 0 or faction >= faction_rulers.size():
		return ""
	return str(faction_rulers[faction].get("name", ""))


## Ruler trait for `faction`: "aggressive", "defensive", or "normal".
func ruler_trait(faction: int) -> String:
	if faction < 0 or faction >= faction_rulers.size():
		return "normal"
	var t := str(faction_rulers[faction].get("trait", "normal"))
	if t == "aggressive" or t == "defensive":
		return t
	return "normal"


# AI war/peace thresholds: normal faction declares war at 3:2 (1.5x) strength advantage;
# aggressive at 5:4 (1.25x); defensive at 2:1. Peace threshold: normal at 3:5 (0.6x);
# aggressive at 1:3 (0.33x - fights longer); defensive at 4:5 (0.8x - backs off sooner).
const AI_WAR_RATIO_NUM := 3
const AI_WAR_RATIO_DEN := 2
const AI_WAR_RATIO_NUM_AGGRESSIVE := 5
const AI_WAR_RATIO_DEN_AGGRESSIVE := 4
const AI_WAR_RATIO_NUM_DEFENSIVE := 2
const AI_WAR_RATIO_DEN_DEFENSIVE := 1
const AI_PEACE_RATIO_NUM := 3
const AI_PEACE_RATIO_DEN := 5
const AI_PEACE_RATIO_NUM_AGGRESSIVE := 1
const AI_PEACE_RATIO_DEN_AGGRESSIVE := 3
const AI_PEACE_RATIO_NUM_DEFENSIVE := 4
const AI_PEACE_RATIO_DEN_DEFENSIVE := 5
# ...and only once you're fighting on at least this many bordering fronts.
const AI_OVEREXTENDED_FRONTS := 2


## What the armies of a faction weigh together, across every province it owns.
func faction_strength(faction: int) -> float:
	var total := 0.0
	for id in provinces:
		if owner_of(id) == faction:
			total += weight_of(id)
	for column: Dictionary in marches:
		if column["faction"] == faction:
			total += CampaignArmyRef.weight(column["regiments"])
	return total


## Faction ids that still own at least one province, ascending. Eliminated factions
## drop out — there's nothing left to negotiate with.
func surviving_factions() -> Array[int]:
	var seen := {}
	for id in provinces:
		seen[owner_of(id)] = true
	var out: Array[int] = []
	for f in seen:
		out.append(int(f))
	out.sort()
	return out


## Whether any province of `a` is adjacent to a province of `b` (they share a front).
func factions_border(a: int, b: int) -> bool:
	if a == b:
		return false
	for id in provinces:
		if owner_of(id) != a:
			continue
		for n in adjacency.get(id, []):
			if owner_of(n) == b:
				return true
	return false


## Let `faction` reconsider its stances (AI-initiated diplomacy). Deterministic:
## it sues for peace with its strongest enemy when overextended and outmatched, then
## declares war on the weakest bordering neutral it clearly outweighs. Respects truces
## (declare_war is gated on them). Returns human-readable messages for the UI/log —
## empty when nothing changed.
func run_ai_diplomacy(faction: int) -> Array[String]:
	var messages: Array[String] = []
	var peace_target := _ai_peace_target(faction)
	if peace_target != -1:
		# Sue for peace *with a truce* so the peace is a real commitment, not a one-turn
		# flip the AI immediately undoes.
		make_peace(faction, peace_target, DEFAULT_TRUCE_TURNS)
		messages.append("%s sues for peace with %s." % [_faction_label(faction), _faction_label(peace_target)])
	var war_target := _ai_war_target(faction)
	if war_target != -1 and declare_war(faction, war_target):
		messages.append("%s declares war on %s!" % [_faction_label(faction), _faction_label(war_target)])
	return messages


## The strongest bordering enemy `faction` should sue for peace with, or -1. Fires only
## when overextended (fighting >= AI_OVEREXTENDED_FRONTS bordering enemies) and below the
## peace ratio for this faction's trait.
func _ai_peace_target(faction: int) -> int:
	var enemies: Array[int] = []
	for o in surviving_factions():
		if o != faction and at_war(faction, o) and factions_border(faction, o):
			enemies.append(o)
	if enemies.size() < AI_OVEREXTENDED_FRONTS:
		return -1
	var strongest := -1
	var strongest_strength := -1.0
	for o in enemies:
		var s := faction_strength(o)
		if s > strongest_strength:
			strongest_strength = s
			strongest = o
	if strongest == -1:
		return -1
	if ruler_trait(faction) == "aggressive":
		if faction_strength(faction) * AI_PEACE_RATIO_DEN_AGGRESSIVE < strongest_strength * AI_PEACE_RATIO_NUM_AGGRESSIVE:
			return strongest
	elif ruler_trait(faction) == "defensive":
		if faction_strength(faction) * AI_PEACE_RATIO_DEN_DEFENSIVE < strongest_strength * AI_PEACE_RATIO_NUM_DEFENSIVE:
			return strongest
	else:
		if faction_strength(faction) * AI_PEACE_RATIO_DEN < strongest_strength * AI_PEACE_RATIO_NUM:
			return strongest
	return -1


## The weakest bordering faction `faction` is at peace with (no active truce) and
## outweighs by at least the war ratio for this faction's trait, or -1 if none qualify.
func _ai_war_target(faction: int) -> int:
	var my_strength := faction_strength(faction)
	var target := -1
	var target_strength := INF
	for o in surviving_factions():
		if o == faction or at_war(faction, o):
			continue
		if truce_remaining(faction, o) > 0 or not factions_border(faction, o):
			continue
		var s := faction_strength(o)
		if s >= target_strength:
			continue
		if ruler_trait(faction) == "aggressive":
			if my_strength * AI_WAR_RATIO_DEN_AGGRESSIVE >= s * AI_WAR_RATIO_NUM_AGGRESSIVE:
				target_strength = s
				target = o
		elif ruler_trait(faction) == "defensive":
			if my_strength * AI_WAR_RATIO_DEN_DEFENSIVE >= s * AI_WAR_RATIO_NUM_DEFENSIVE:
				target_strength = s
				target = o
		else:
			if my_strength * AI_WAR_RATIO_DEN >= s * AI_WAR_RATIO_NUM:
				target_strength = s
				target = o
	return target


func _faction_label(faction: int) -> String:
	return faction_names[faction] if faction >= 0 and faction < faction_names.size() \
			else "Faction %d" % faction


# --- serialization --------------------------------------------------
# The campaign->battle hand-off swaps scenes, which destroys this state object, so
# the dynamic fields are snapshotted into a plain Dictionary (held in CampaignBattle)
# and restored onto a freshly map-built state when control returns. Only the mutable
# fields travel — the map (adjacency, names, geometry) is reloaded from data.

## Capture the mutable state (province owners/armies, who has acted, diplomacy, whose
## turn it is) as a plain Dictionary that restore() can re-apply.
func snapshot() -> Dictionary:
	var owners := {}
	var armies := {}
	for id in provinces:
		owners[id] = owner_of(id)
		armies[id] = regiments_of(id).duplicate(true)
	return {
		"owners": owners,
		"armies": armies,
		"acted": _acted.keys(),
		"peace": _peace.keys(),
		"truce": _truce.duplicate(),
		"current_faction": current_faction,
		"turn": turn,
		"waiting": _waiting.duplicate(),
		"formed": _formed.duplicate(),
		"levy_rate": levy_rate,
		"levy_conquered": levy_conquered,
		"rest_morale": rest_morale,
		"learnt_in_a_fight": learnt_in_a_fight,
		"quick_battle_figures": quick_battle_figures,
		"sight": sight.snapshot(),
		"food": Kept.of(food, food.KEPT),
		"year": Kept.of(year, year.KEPT),
		"marches": marches.duplicate(true),
	}


## Re-apply a snapshot() onto this state. Assumes the same map (province ids) it was
## taken from; ids absent from the snapshot keep their map-built values.
func restore(snap: Dictionary) -> void:
	var owners: Dictionary = snap.get("owners", {})
	var armies: Dictionary = snap.get("armies", {})
	for id in provinces:
		if owners.has(id):
			provinces[id]["owner"] = int(owners[id])
		if armies.has(id):
			provinces[id]["regiments"] = armies[id].duplicate(true)
	_acted.clear()
	for id in snap.get("acted", []):
		_acted[int(id)] = true
	_peace.clear()
	for key in snap.get("peace", []):
		_peace[key] = true
	_truce.clear()
	var truce_snap: Dictionary = snap.get("truce", {})
	for key in truce_snap:
		_truce[key] = int(truce_snap[key])
	current_faction = int(snap.get("current_faction", current_faction))
	turn = int(snap.get("turn", turn))
	_waiting = snap.get("waiting", {}).duplicate()
	_formed = snap.get("formed", {}).duplicate()
	levy_rate = snap.get("levy_rate", levy_rate)
	levy_conquered = snap.get("levy_conquered", levy_conquered)
	rest_morale = snap.get("rest_morale", rest_morale)
	marches = snap.get("marches", []).duplicate(true)
	sight.restore(snap.get("sight", {}))
	sight.look(self)
	Kept.put_back(food, snap.get("food", {}))
	Kept.put_back(year, snap.get("year", {}))
	learnt_in_a_fight = snap.get("learnt_in_a_fight", learnt_in_a_fight)
	quick_battle_figures = snap.get("quick_battle_figures", quick_battle_figures)
