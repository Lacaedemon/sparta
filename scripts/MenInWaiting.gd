class_name MenInWaiting
extends Node2D
## The men of both armies as they stand in their ranks, drawn while the battle waits to begin
## (Battle._ask_for_a_plan). The battle itself first places its men on its first tick, so until then it
## has none to draw. For the eye only: nothing here touches a unit.

const COLORS := [Color(0.27, 0.52, 0.85), Color(0.85, 0.32, 0.27)]   # by team, as their marks are


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Settings.changed.connect(queue_redraw)   # the fog of war may be turned on or off meanwhile


func _draw() -> void:
	for u: Unit in get_tree().get_nodes_in_group("units"):
		if u.visible:   # a foe the fog of war hides stays hidden (Battle._tick_fog)
			var radius: float = Unit.CAV_MARK_RADIUS if u.is_cavalry else Unit.MARK_RADIUS
			for place: Vector2 in u.soldier_world_slots(u.soldiers):
				draw_circle(place, radius, COLORS[u.team % COLORS.size()])
