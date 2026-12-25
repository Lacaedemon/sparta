extends Node2D
## Draws the orders and the news on their way: a rider, or the word going along the line, with a thread to the unit
## it is for, and a ring round a unit whose officers are passing it down. Reads, never writes.

const RIDER_RADIUS := 0.6 * WorldScale.WU_PER_M
const RING_RADIUS := 1.5 * WorldScale.WU_PER_M
const TEAM_COLORS := [Color(0.65, 0.85, 1.0), Color(1.0, 0.75, 0.6)]

var _marks: Array = []


func _ready() -> void:
	z_index = 5   # above the men, below the selection box and the HUD


## Show `carried` (OrderDispatch.carried), and the riders bringing word (`news`, WordToGeneral.riders) to
## the generals at `posts`; `only_team` leaves out the other side's, or -1 shows both.
func show_orders(carried: Array, by_uid: Callable, only_team: int, news: Array = [],
		posts: Dictionary = {}) -> void:
	_marks.clear()
	for order: Dictionary in carried:
		if only_team >= 0 and int(order["team"]) != only_team:
			continue
		for bearer: Dictionary in order["bearers"]:
			var unit: Unit = by_uid.call(int(bearer["uid"]))
			if unit != null:
				_marks.append({"at": bearer["at"], "to": unit.position, "team": int(order["team"]),
						"there": float(bearer["wait"]) >= 0.0})
	for rider: Dictionary in news:
		if only_team < 0 or int(rider["team"]) == only_team:
			_marks.append({"at": rider["at"], "to": posts[int(rider["team"])], "team": int(rider["team"]),
					"there": false})
	queue_redraw()


func marks() -> Array:
	return _marks


func _draw() -> void:
	for mark in _marks:
		var color: Color = TEAM_COLORS[clampi(int(mark["team"]), 0, 1)]
		if mark["there"]:
			draw_arc(mark["to"], RING_RADIUS, 0.0, TAU, 32, color, 3.0)
			continue
		draw_dashed_line(mark["at"], mark["to"], Color(color, 0.5), 1.5, 8.0)
		draw_circle(mark["at"], RIDER_RADIUS + 2.0, Color(0.1, 0.1, 0.1))
		draw_circle(mark["at"], RIDER_RADIUS, color)
