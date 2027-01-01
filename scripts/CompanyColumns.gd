class_name CompanyColumns
extends RefCounted
## Units drawn up in company columns (orthioi lochoi): each deep and narrow, side by side,
## with open ground between them.
##
## Xenophon had the Ten Thousand climb at the Colchians this way (Anabasis 4.8.10-13). A solid
## line would be pulled apart by the hill, he said, so let each company go up in column, its
## captain leading it wherever the going was good, and let the companies stand so far apart
## that the outermost reached past the wings of the enemy.
##
## So the two outermost columns stand at the ends of the dragged line, and the others share
## out the ground between. Once given their places they are units like any others: each finds
## its own way there.

## How many times as deep as wide, in men, a column stands. The sources do not say how deep
## Xenophon's companies were: at three, a hundred men stand six abreast.
const DEPTH_TO_WIDTH := 3.0


## Men abreast in a column of `men`, `depth_to_width` times as deep as it is wide.
static func files_for(men: int, depth_to_width: float = DEPTH_TO_WIDTH) -> int:
	return maxi(1, roundi(sqrt(float(maxi(men, 1)) / maxf(depth_to_width, 1.0))))


## One {unit, center, files} for each of `units`, left to right along `a` -> `b`.
## `min_gap` (wu) is the least ground left between neighbours. Columns too wide for the line
## are made narrower, and if even single files do not fit, they stand that far apart and run
## past both ends of it alike.
static func slices(units: Array, a: Vector2, b: Vector2, min_gap: float,
		depth_to_width: float = DEPTH_TO_WIDTH) -> Array:
	var seams: int = units.size() - 1
	var line: float = a.distance_to(b)
	var share: float = maxf(line - min_gap * float(seams), 0.0) / float(units.size())
	var files: Array[int] = []
	var width := 0.0
	for u in units:
		var fits: int = 1 + int(share / u.file_pitch_wu())
		files.append(mini(files_for(u.soldiers if u.soldiers > 0 else u.max_soldiers,
				depth_to_width), fits))
		width += float(files.back() - 1) * u.file_pitch_wu()
	var gap: float = maxf((line - width) / float(maxi(seams, 1)), min_gap)
	var along: Vector2 = a.direction_to(b)
	var at: float = (line - width - gap * float(seams)) * 0.5
	var out: Array = []
	for i in units.size():
		var wide: float = float(files[i] - 1) * units[i].file_pitch_wu()
		out.append({"unit": units[i], "center": a + along * (at + wide * 0.5), "files": files[i]})
		at += wide + gap
	return out
