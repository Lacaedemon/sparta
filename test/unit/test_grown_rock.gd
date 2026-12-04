extends GutTest
## GrownRock: where a braking run against grown rock ends.

const ROCK := Rect2(3.3, 7.7, 1500.1, 1234.567)


## Runs from below the rock's bottom face, each meeting it obliquely: each ends on the face itself,
## not inside the rock (where the slide would read as entering it and be dropped), and slid along it
## past where it met it.
func test_a_run_meeting_a_face_obliquely_slides_along_it() -> void:
	var grown: Array[Rect2] = [ROCK]
	var face: float = ROCK.end.y
	var stuck: int = 0
	var off_face: int = 0
	for k in range(1, 2000):
		var pos := Vector2(100.0 + k * 0.137, face + 0.5 + k * 0.0731)
		var run := Vector2(20.0 + k * 0.071, -(pos.y - face) * (1.5 + k * 0.0037))
		var contact: Vector2 = pos + run * GrownRock.open_entry(pos, pos + run, ROCK)
		var stop: Vector2 = GrownRock.run_stop(pos, run, grown)
		if stop.x <= contact.x + 1.0:
			stuck += 1
		if stop.y != face:
			off_face += 1
	assert_eq(stuck, 0, "every run slides on along the face past where it met it")
	assert_eq(off_face, 0, "and ends on the face itself")
