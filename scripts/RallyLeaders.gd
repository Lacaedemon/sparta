class_name RallyLeaders
extends RefCounted
## Whom the men of a routed unit rally on: a leader of their own, or their standard. Each man knows
## who led him as the unit broke, and a leader cut down in the flight is not replaced, since the man
## behind him steps up only while the ranks stand. A unit rallies once enough of its men are near
## one of them (leader), and re-forms on him (Unit._reform_on); with none left it does not rally.
##
## Sources. At the Sambre a cohort that had lost all its centurions, its standard-bearer and its
## standard was giving way, and Caesar steadied the men by calling on the centurions by name (Gallic
## War 2.25). Landing in Britain, men out of their ranks joined whatever standard they met (4.26).
## The centuries had their own standards and their centurions marked helmets, so that no man should
## stray from his own (Vegetius, Epitoma rei militaris 2.13). Scattered troopers rally on the
## troop's leader (US Cavalry Drill Regulations 1916, par. 565). None says how near a man had to be,
## nor how many it took: those are the sim's inference.

## Whom a unit rallies on (Unit.rally_on). LEADERS: its commander, its standard or a file leader,
## whichever has most of its men near him. COMMANDER, STANDARD: that man alone. ANYWHERE: nobody; it re-forms where its men stand.
enum On { LEADERS, COMMANDER, STANDARD, ANYWHERE }
## The posts a man can hold (Unit._sim_rally_post), the junior first.
enum Post { NONE, FILE_LEADER, STANDARD, COMMANDER }

## No leader to rally on.
const NOBODY: int = -1


## Note who holds which post among `unit`'s men as it breaks, if not noted yet: the first man of
## each file, the commander in the middle of the front rank as the ilarch rides
## (SoldierTakeUp.front_middle), and the standard-bearer the next man of that rank to the middle.
## That foot officers stood so is the sim's reading.
static func note_posts(unit: Unit) -> void:
	var n: int = unit._sim_soldier_pos.size()
	if n == 0 or not unit._sim_rally_post.is_empty():
		return
	unit._sim_rally_post.resize(n)
	var cells: Array[PackedInt32Array] = SoldierTakeUp.files_and_ranks(unit, n)
	if cells.is_empty():
		return
	var first: Dictionary = {}
	for i in range(n):
		var file: int = cells[0][i]
		if not first.has(file) or cells[1][i] < cells[1][first[file]]:
			first[file] = i
	for file in first:
		unit._sim_rally_post[first[file]] = Post.FILE_LEADER
	var commander: int = SoldierTakeUp.front_middle(cells[0], cells[1])
	unit._sim_rally_post[commander] = Post.COMMANDER
	var bearer: int = SoldierTakeUp.front_middle(cells[0], cells[1], commander)
	if bearer != SoldierTakeUp.NO_ILARCH:
		unit._sim_rally_post[bearer] = Post.STANDARD


## The man `unit`'s men rally on now, or NOBODY: of those its rally_on allows who are on their feet,
## the one most of its men are near, himself counted, if they are `enough`; of two alike, the senior.
## One who has run off the field, or will before he can pull up (Unit.rally_stops), rallies nobody.
static func leader(unit: Unit, enough: int) -> int:
	note_posts(unit)
	var rock: Array[Rect2] = GrownRock.bare_rock()
	var stops: PackedVector2Array = unit.rally_stops()
	var best: int = NOBODY
	var most: int = maxi(enough, 1)
	for i in range(mini(unit._sim_rally_post.size(), unit._sim_soldier_pos.size())):
		var post: int = unit._sim_rally_post[i]
		if not _allows(unit.rally_on, post) or (i < unit._sim_prone.size() and unit._sim_prone[i] > 0.0):
			continue
		if not unit.field_bounds.has_point(stops[i] if i < stops.size() else unit._sim_soldier_pos[i]):
			continue
		var near: int = _men_near(unit, i, rock)
		if near > most or (near == most and (best == NOBODY or post > unit._sim_rally_post[best])):
			best = i
			most = near
	return best


static func _allows(on: int, post: int) -> bool:
	match on:
		On.COMMANDER:
			return post == Post.COMMANDER
		On.STANDARD:
			return post == Post.STANDARD
	return post != Post.NONE


## How many of `unit`'s men, `i` himself counted, stand within rally_radius of him with no rock
## between, so that they see him.
static func _men_near(unit: Unit, i: int, rock: Array[Rect2]) -> int:
	var at: Vector2 = unit._sim_soldier_pos[i]
	var near: int = 0
	for p in unit._sim_soldier_pos:
		if at.distance_squared_to(p) <= unit.rally_radius * unit.rally_radius \
				and not GrownRock.rock_between(at, p, rock):
			near += 1
	return near
