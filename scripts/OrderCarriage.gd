class_name OrderCarriage
extends RefCounted
## How a general's order gets to the men who carry it out. Ancient armies used several means, often
## together (Caesar at the Sabis had the flag and the trumpet to see to at once, Gallic War 2.20). Each
## can be chosen on its own here, per battle (Battle.order_carriage):
##
## RIDER: a mounted man takes it, and the officers pass it down to the men. Horsemen crossed the field
##   at Gaugamela with Parmenio's plea to Alexander (Plutarch, Alexander 33): that an order went out
##   the way that plea came in is our inference. The officers are the Spartan chain (Thucydides 5.66),
##   the quickest known, given here to every army.
## TRUMPET: a call every man in earshot hears at once. It says little (go in, come away). At Gergovia
##   only the legion near Caesar heard the recall, a valley lying before the others (Gallic War 7.47).
##   That it speaks to the whole army or not at all is a simplification, and that a hill stops it our
##   inference. Any other order, and any man it does not reach, gets a rider.
## TRUMPET_TO_ALL: the call as Caesar's was: every unit that hears it obeys, whoever it was meant for, and
##   each unit's trumpeter sounds it on (CallToAll). A unit picked out that hears no trumpet gets a rider.
## FLAG: a flag raised for some of the men, as Antigonus raised one for the Illyrians and another for
##   the horse at Sellasia (Polybius 2.66). There it meant "begin", settled beforehand; "come away" by
##   flag is our extension. It has to be seen: high ground and trees hide it.
## WORD_ALONG_LINE: an officer shouts it to the next along the line, as the watchword went along the
##   ranks at Cunaxa (Xenophon, Anabasis 1.8.16), but from officer to officer, since the men need only
##   their own officer's word. Each unit that has it tells every neighbour in earshot, so it comes by the
##   quickest way (WordSpreads). Past a gap wider than a shout a man runs it over.
## ALL_MEANS: the general uses all of these together, each for what it can say and whom it reaches. The
##   trumpet calls the whole army on or away, the flag speaks to some of it or tells men to begin what
##   was settled beforehand, he tells an officer within a shout himself, and a rider takes the rest.
##   Caesar put out the flag, had the trumpet sounded and sent men to call others back, all in one
##   breath (Gallic War 2.20); Asclepiodotus lists a herald, a signalman and a trumpeter side by side
##   (Tactics 6.3). Which of them a general reaches for first is our choice.
## AT_ONCE: the order is with the unit as it is given, and only the unit's own reaction delay
##   (Unit.order_response_delay) stands between it and the men.

enum Reading { AT_ONCE = 0, RIDER = 1, TRUMPET = 2, FLAG = 3, WORD_ALONG_LINE = 4, ALL_MEANS = 5,
		TRUMPET_TO_ALL = 6 }

## The names a map's `orders` block gives the readings.
const KEYS := {
	"at_once": Reading.AT_ONCE,
	"rider": Reading.RIDER,
	"trumpet": Reading.TRUMPET,
	"trumpet_to_all": Reading.TRUMPET_TO_ALL,
	"flag": Reading.FLAG,
	"word_along_line": Reading.WORD_ALONG_LINE,
	"all_means": Reading.ALL_MEANS,
}
## The names a player sees.
const LABELS := {
	Reading.AT_ONCE: "Orders arrive at once",
	Reading.RIDER: "Orders by rider",
	Reading.TRUMPET: "Orders by trumpet",
	Reading.TRUMPET_TO_ALL: "Orders by trumpet, to all in earshot",
	Reading.FLAG: "Orders by raised flag",
	Reading.WORD_ALONG_LINE: "Orders by word along the line",
	Reading.ALL_MEANS: "Orders by whichever of these suits",
}

## What a battle may set beside the reading, each with its default. Metres and seconds.
## rider_speed_mps is the low end of a horse's gallop, 40 km/h (docs/SPEED_VERIFICATION.md): a man alone
## keeps no line, so he outpaces a squadron's charge. The speed of sound is physical. The rest are
## estimates: no source gives a figure for any of them.
const DEFAULTS := {
	"rider_speed_mps": 11.1,
	"runner_speed_mps": 4.0,   # estimate: a man with shield laid by, running over broken ranks and turf
	"pass_down_s": 6.0,        # estimate: three officers in turn, telling_s each
	"earshot_m": 300.0,        # estimate: a trumpet over the noise of a battle
	"quiet_times": 2.0,        # estimate: how many times as far it carries before any fighting starts
	"shout_m": 20.0,           # estimate: a shout understood over the same noise
	"telling_s": 2.0,          # estimate: an officer, or a trumpeter, hears it and passes it on
	"general_back_m": 10.0,    # estimate: how far behind his rearmost men the general stands
	"fall_shakes": 25.0,       # estimate: morale a unit loses on hearing its general fell, twice what a friend breaking costs
	"changed_mind_m": 5.0,     # estimate: a mark moved less than this is not worth a second rider
}
const SOUND_SPEED := 343.0 * WorldScale.WU_PER_M


## Parse a map's `orders` block: {"carried_by": name, "general_stands": a name or one for each side, and
## any of DEFAULTS}. Returns the block with every setting filled in, "reading" (Reading), and each length
## and speed again in world units under its name without the unit ("shout_m" as "shout"), or
## {"error": String}.
static func parse(block) -> Dictionary:
	if not (block is Dictionary) or not KEYS.has(block.get("carried_by")):
		return {"error": "map.orders needs a carried_by: one of %s" % ", ".join(KEYS.keys())}
	var out: Dictionary = DEFAULTS.duplicate()
	for key in block:
		if key == "carried_by":
			continue
		var value = block[key]
		if key == "general_stands":
			if GeneralInRanks.of_map(value).is_empty():
				return {"error": "map.orders.general_stands is one of %s, or a list of two of them, one for each side"
						% ", ".join(GeneralInRanks.KEYS.keys())}
			continue
		if not DEFAULTS.has(key) or not (value is float or value is int) \
				or not is_finite(float(value)) or float(value) < 0.0:
			return {"error": "map.orders.%s is not a setting, or not a number of 0 or more" % key}
		out[key] = float(value)
	for key in ["rider_speed_mps", "runner_speed_mps", "telling_s", "shout_m"]:
		if out[key] <= 0.0:
			return {"error": "map.orders.%s must be above 0" % key}
	for key: String in DEFAULTS:
		if key.ends_with("_m") or key.ends_with("_mps"):
			out[key.trim_suffix("_mps").trim_suffix("_m")] = WorldScale.m_to_wu(out[key])
	out["carried_by"] = str(block["carried_by"])
	out["reading"] = KEYS[block["carried_by"]]
	out["general_stands"] = GeneralInRanks.of_map(block.get("general_stands", "behind"))
	return out


## The `orders` block of `reading`, and of where each side's general stands (GeneralInRanks.Stands, team
## 0's first), with every other setting at its default.
static func block_of(reading: int, stands: Array = [0, 0]) -> Dictionary:
	var out: Dictionary = {"carried_by": str(KEYS.find_key(reading))}
	if stands != [0, 0]:
		out["general_stands"] = GeneralInRanks.to_map(stands)
	return out


## The `orders` block parsed settings came from: block_of's, and each other setting not at its default.
static func serialize(rules: Dictionary) -> Dictionary:
	var out: Dictionary = block_of(rules["reading"], rules["general_stands"])
	for key in DEFAULTS:
		if rules[key] != DEFAULTS[key]:
			out[key] = rules[key]
	return out
