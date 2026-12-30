extends GutTest
## The faces of a rock (RockFaces.of): the outer boundary of the union of its rects, each face its
## axis (0 for x, 1 for y), where on that axis it lies, the span it runs along the other, and the
## way out of the rock across it, written out here by hand for each layout.


## The faces as sorted text, so two lists of faces compare whatever order they come in.
func _faces(rects: Array[Rect2]) -> Array:
	var f: PackedFloat32Array = RockFaces.of(rects)
	var out: Array = []
	for e in range(0, f.size(), 5):
		out.append("%d %.1f %.1f %.1f %d" % [f[e], f[e + 1], f[e + 2], f[e + 3], f[e + 4]])
	out.sort()
	return out


func _expected(faces: Array) -> Array:
	var out: Array = []
	for g: Array in faces:
		out.append("%d %.1f %.1f %.1f %d" % g)
	out.sort()
	return out


## Two rects on one face of a third, the farther listed first: that face is two faces, from 10 to
## 20 and from 30 to 40, between and beyond them, not one from 0 to 20.
func test_a_face_with_two_rects_against_it_is_the_ground_between_and_beyond_them() -> void:
	var rects: Array[Rect2] = [Rect2(0, 0, 40, 10), Rect2(20, 10, 10, 10), Rect2(0, 10, 10, 10)]
	assert_eq(_faces(rects), _expected([
		[0, 0, 0, 10, -1], [0, 40, 0, 10, 1], [1, 0, 0, 40, -1],
		[1, 10, 10, 20, 1], [1, 10, 30, 40, 1],
		[0, 20, 10, 20, -1], [0, 30, 10, 20, 1], [1, 20, 20, 30, 1],
		[0, 0, 10, 20, -1], [0, 10, 10, 20, 1], [1, 20, 0, 10, 1],
	]))


## Four rects round a courtyard, the east listed before the west: the rock has its outer faces
## and the four faces of the courtyard, whose way out is into it.
func test_a_ring_of_rects_has_the_faces_of_its_courtyard_too() -> void:
	var rects: Array[Rect2] = [Rect2(0, 0, 30, 10), Rect2(20, 10, 10, 10), Rect2(0, 10, 10, 10),
			Rect2(0, 20, 30, 10)]
	assert_eq(_faces(rects), _expected([
		[0, 0, 0, 10, -1], [0, 30, 0, 10, 1], [1, 0, 0, 30, -1], [1, 10, 10, 20, 1],
		[0, 20, 10, 20, -1], [0, 30, 10, 20, 1],
		[0, 0, 10, 20, -1], [0, 10, 10, 20, 1],
		[0, 0, 20, 30, -1], [0, 30, 20, 30, 1], [1, 20, 10, 20, -1], [1, 30, 0, 30, 1],
	]))


## A rect lying wholly inside another adds no face, and where both lie against a third the face
## of the third is only the ground beyond the outer one.
func test_a_rect_inside_another_adds_no_face() -> void:
	var rects: Array[Rect2] = [Rect2(0, 0, 40, 10), Rect2(0, 10, 30, 10), Rect2(10, 10, 10, 5)]
	assert_eq(_faces(rects), _expected([
		[0, 0, 0, 10, -1], [0, 40, 0, 10, 1], [1, 0, 0, 40, -1], [1, 10, 30, 40, 1],
		[0, 0, 10, 20, -1], [0, 30, 10, 20, 1], [1, 20, 0, 30, 1],
	]))
