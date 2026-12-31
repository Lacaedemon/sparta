class_name BattleLines
extends RefCounted
## Where the regiments of a large army form up: in several lines, one behind the other, with the
## horse on the two wings. An army that fits stands in one line, as Battle._line_x_offsets has it.
##
## The model is the Republican legion of Polybius 6.21-25, which is about forty units: ten maniples
## each of hastati, principes and triarii, one line each, and ten squadrons of horse. The heavy foot
## fill the lines in the army's own order. The light foot are shared out equally among the lines, as
## Polybius has the velites shared out among the maniples.

const WorldScaleRef = preload("res://scripts/WorldScale.gd")

## The widest single line, end to end: the width of the default field.
const ONE_LINE: float = 80.0 * WorldScaleRef.WU_PER_M
## The most lines the foot form, as in the acies triplex. A larger army forms wider lines.
const FOOT_LINES := 3
## The most lines the horse form on each wing. A squadron is far deeper than a block of foot, so
## two lines of horse reach about as far back as three of foot.
const HORSE_LINES := 2
## Clear ground from the rear of one line to the front of the next. A guess: no source gives it. It
## keeps the second line out of the front line's fight, so that it is there to be sent in.
const BETWEEN_LINES: float = 25.0 * WorldScaleRef.WU_PER_M
## Clear ground from the foot to the horse on either wing. A guess as well.
const TO_WINGS: float = 5.0 * WorldScaleRef.WU_PER_M


## The places of an army's regiments. Each entry of `blocks` is {half_width, depth, horse, light}, in
## the army's order. Returns one {x, back, line} for each: its middle, from the middle of the army;
## how far its front rank stands behind the army's spawn line; and its line, 0 for the front one.
## Returns [] for an army that fits in one line `one_line` wide.
static func places(blocks: Array, one_line: float = ONE_LINE, foot_lines: int = FOOT_LINES,
		horse_lines: int = HORSE_LINES, between: float = BETWEEN_LINES, to_wings: float = TO_WINGS) -> Array:
	var all: Array = range(blocks.size())
	if width_of(all, blocks) <= one_line:
		return []
	var horse: Array = all.filter(func(i: int) -> bool: return blocks[i]["horse"])
	var foot: Array = all.filter(func(i: int) -> bool: return not blocks[i]["horse"])
	var light: Array = foot.filter(func(i: int) -> bool: return blocks[i]["light"])
	var heavy: Array = foot.filter(func(i: int) -> bool: return not blocks[i]["light"])
	var out: Array = []
	out.resize(blocks.size())
	var count: int = clampi(ceili(width_of(foot, blocks) / one_line), 1, foot_lines)
	var heavies: Array = in_lines(heavy, count)
	var lights: Array = in_lines(light, count)
	var lines: Array = range(count).map(func(l: int) -> Array: return spread_among(heavies[l], lights[l]))
	var widest: float = 0.0
	var back: float = 0.0
	for l in range(count):
		var w: float = width_of(lines[l], blocks)
		_stand(lines[l], blocks, {"from": -w * 0.5, "back": back, "line": l}, out)
		widest = maxf(widest, w)
		back += _depth_of(lines[l], blocks) + between
	back = 0.0
	count = clampi(ceili(width_of(horse, blocks) / one_line), 1, horse_lines)
	lines = in_lines(horse, count)
	for l in range(count):
		var wings: Array = in_lines(lines[l], 2)
		var at := {"from": widest * 0.5 + to_wings, "back": back, "line": l}
		_stand(wings[0], blocks, at, out)
		at["from"] = -widest * 0.5 - to_wings - width_of(wings[1], blocks)
		_stand(wings[1], blocks, at, out)
		back += _depth_of(lines[l], blocks) + between
	return out


## `members` shared out in `count` lines, in order. The front lines get any that are over.
static func in_lines(members: Array, count: int) -> Array:
	var out: Array = []
	var from: int = 0
	for l in range(count):
		var to: int = from + ceili(float(members.size() - from) / (count - l))
		out.append(members.slice(from, to))
		from = to
	return out


## `few` set at even intervals among `many`, both in their own order.
static func spread_among(many: Array, few: Array) -> Array:
	var out: Array = many.duplicate()
	for k in range(few.size()):
		out.insert(k + roundi((k + 0.5) * many.size() / few.size()), few[k])
	return out


## The ground that the blocks `members` cover side by side, a file apart, from end to end.
static func width_of(members: Array, blocks: Array) -> float:
	return members.reduce(func(w: float, i: int) -> float: return w + 2.0 * blocks[i]["half_width"],
			Unit.FORMATION_SPACING * maxi(0, members.size() - 1))


static func _depth_of(members: Array, blocks: Array) -> float:
	return members.reduce(func(d: float, i: int) -> float: return maxf(d, blocks[i]["depth"]), 0.0)


## Stands `members` side by side from `at.from` on, and writes the place of each into `out`.
static func _stand(members: Array, blocks: Array, at: Dictionary, out: Array) -> void:
	var x: float = at["from"]
	for i: int in members:
		out[i] = {"x": x + blocks[i]["half_width"], "back": at["back"], "line": at["line"]}
		x += 2.0 * blocks[i]["half_width"] + Unit.FORMATION_SPACING
