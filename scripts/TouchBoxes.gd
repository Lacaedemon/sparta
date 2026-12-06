class_name TouchBoxes
extends RefCounted
## The broad phase of the touch marks (SoldierTouch): where, for each unit, one of its men can touch
## a foe body at all.


## Per unit of `near`, the boxes round each foe unit's men grown by the two bodies' radii (the
## unit's own and `r_max`, the largest on the field), inside which alone one of its men can touch
## a foe body.
static func foe_boxes(near: Array[Unit], r_max: float) -> Array:
	var boxes: Array[Rect2] = []
	for u in near:
		var box := Rect2(u._sim_soldier_pos[0], Vector2.ZERO)
		for q in u._sim_soldier_pos:
			box = box.expand(q)
		boxes.append(box)
	var out: Array = []
	for k in range(near.size()):
		var grown: Array[Rect2] = []
		var r: float = near[k].soldier_body_radius()
		for m in range(near.size()):
			if near[m].team != near[k].team:
				grown.append(boxes[m].grow(r + r_max))
		out.append(grown)
	return out


## Whether `p` lies in any of `boxes`, edges included.
static func near_any(p: Vector2, boxes: Array[Rect2]) -> bool:
	for b in boxes:
		if p.x >= b.position.x and p.y >= b.position.y and p.x <= b.end.x and p.y <= b.end.y:
			return true
	return false
