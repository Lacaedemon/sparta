extends Node2D
## Draws a scarlet pennant at each unit that waits for its general's signal, and a faint line to where it
## is to go or whom it is to attack. Reads, never writes.

const WorldScaleRef = preload("res://scripts/WorldScale.gd")

const POLE := 3.0 * WorldScaleRef.WU_PER_M
const PENNANT := 1.6 * WorldScaleRef.WU_PER_M
const SCARLET := Color(0.93, 0.12, 0.08)

var orders: SignalOrders = null
var by_uid: Callable
var shows: Callable   # whether the player is shown what a unit waits for
var _marks: Array = []


func _ready() -> void:
	z_index = 5   # with the messengers
	process_mode = Node.PROCESS_MODE_ALWAYS   # an order given while the battle is paused shows at once


func _process(_delta: float) -> void:
	var had: bool = not _marks.is_empty()
	_marks = _read()
	if had or not _marks.is_empty():
		queue_redraw()


func marks() -> Array:
	return _marks


func _read() -> Array:
	var out: Array = []
	for uid: int in orders.held:
		var u: Unit = by_uid.call(uid)
		if u == null or not shows.call(u):
			continue
		var cmd: Dictionary = orders.held[uid]
		var mark: Unit = by_uid.call(int(cmd["target"])) if int(cmd["target"]) >= 0 else null
		out.append({"at": u.position, "to": mark.position if mark != null else Vector2(cmd["x"], cmd["y"])})
	return out


func _draw() -> void:
	for mark in _marks:
		var foot: Vector2 = mark["at"]
		var top: Vector2 = foot + Vector2(0.0, -POLE)
		draw_dashed_line(foot, mark["to"], Color(SCARLET, 0.45), 1.5, 10.0)
		draw_line(foot, top, Color(0.1, 0.1, 0.1), 5.0)
		draw_line(foot, top, Color(0.9, 0.85, 0.7), 2.5)
		draw_colored_polygon(PackedVector2Array([top, top + Vector2(PENNANT, PENNANT * 0.35),
				top + Vector2(0.0, PENNANT * 0.7)]), SCARLET)
