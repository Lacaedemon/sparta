extends Node
## Keeps one block's ground from its friends' file leaders. They keep off the ground they see a friend stand
## on (GroundTaken), so a test that needs men to walk up against a friend's hides it from them on every tick.
## A child of the battle, and freed with it.

var friend: Unit = null


static func hide_in(battle: Node, unit: Unit) -> void:
	var hider: Node = new()
	hider.friend = unit
	battle.add_child(hider)


# Connected after the battle's own soldier tick, which reads where each block stands (FriendsGround.take).
func _ready() -> void:
	get_tree().physics_frame.connect(_hide)


func _hide() -> void:
	if is_instance_valid(friend):
		friend._ground_box = Rect2()
