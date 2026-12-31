class_name RoomForLines
extends RefCounted
## The field that two armies drawn up in several lines (BattleLines) need. Pure functions.

const WorldScaleRef = preload("res://scripts/WorldScale.gd")

## Ground left beyond the ends of the widest line, and behind the rearmost one.
const TO_SPARE: float = 15.0 * WorldScaleRef.WU_PER_M
## The field grows in steps of this, so that the routing and fog grids keep their cells (Battle.FIELD).
const STEP: float = 320.0   # tuned in wu


## `field`, grown until both armies fit. `armies` has the BattleLines.places of each, or [], and
## `blocks` the blocks they were found for. The field grows alike to left and right, and behind each
## army only as that army needs. One with room enough comes back as it is.
static func on(field: Rect2, spawn_lines: Array, armies: Array, blocks: Array,
		to_spare: float = TO_SPARE) -> Rect2:
	var beside: float = 0.0
	var behind: Array[float] = [0.0, 0.0]
	var ground: Array[float] = [float(spawn_lines[0]) - field.position.y, field.end.y - float(spawn_lines[1])]
	for team in range(2):
		for i in range(armies[team].size()):
			var place: Dictionary = armies[team][i]
			var block: Dictionary = blocks[team][i]
			beside = maxf(beside, absf(place["x"]) + block["half_width"] + to_spare - field.size.x * 0.5)
			behind[team] = maxf(behind[team], place["back"] + block["depth"] + to_spare - ground[team])
	return field.grow_individual(_stepped(beside), _stepped(behind[0]), _stepped(beside), _stepped(behind[1]))


static func _stepped(length: float) -> float:
	return ceilf(length / STEP) * STEP
