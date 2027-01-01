class_name DemoLeavers
extends RefCounted
## The units that ran off the map for good while a state dump is armed. A unit that got away and one
## that was cut down both simply leave play, so without this a snapshot cannot tell them apart.
## Shared by both dump paths, DemoInputRecorder and DemoStateSink.

## One entry per unit that got away, in the order they went: its uid and team, the men it had left,
## and the tick it was gone.
var records: Array = []
var _watched: Dictionary = {}   # instance id -> true


## Listen to every unit in play that is not listened to yet. Call it each tick, so units that come
## on during the battle are heard too.
func watch(battle: Node) -> void:
	for group in DemoState.COMBAT_GROUPS:
		for u in battle.get_tree().get_nodes_in_group(group):
			if _watched.has(u.get_instance_id()):
				continue
			_watched[u.get_instance_id()] = true
			u.escaped.connect(_on_escaped.bind(u, battle))


## Add the units gone so far to `snapshot`. Without any, the snapshot stays as it is.
func add_to(snapshot: Dictionary) -> void:
	if not records.is_empty():
		snapshot["escaped"] = records.duplicate(true)


func _on_escaped(u: Node, battle: Node) -> void:
	records.append({"uid": u.uid, "team": u.team, "men": u.soldiers, "tick": battle.current_tick()})
