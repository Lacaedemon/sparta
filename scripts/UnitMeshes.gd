class_name UnitMeshes
## Cosmetic soldier-mark mesh geometry, extracted from Unit.gd. Pure, cached mesh
## builders for the two render LODs: the flat geometric marks (disc / rect / diamond,
## zoomed out) and the detailed figure silhouettes (foot soldier or mounted rider,
## zoomed in). Render-time only — none of this writes back into the simulation, and
## every function is a deterministic function of its size/type arguments. Meshes are
## shared and cached across all units (keyed by shape + size), so the thousands of
## marks reuse a handful of meshes.

# The figure outline is a slightly larger copy of the body silhouette, drawn behind it.
const FIGURE_OUTLINE_SCALE: float = 1.22

# The mounted silhouette authored in _horse_figure_polys spans ~3.62 mark radii nose
# to tail (~1.8 m at the 0.5 m cavalry mark radius) -- about two-thirds of a real
# warhorse's 2.4-3.0 m. Scaling the assembled figure by this factor lifts the span to
# ~2.6 m; the per-type formation grid (1.0 m files, 3.0 m ranks) has the room for it.
const MOUNT_FIGURE_SCALE: float = 1.44

# Foot-figure render kinds — the per-type held item that keeps foot soldiers distinct
# up close (and matches each type's flat mark shape). Cavalry ignores it. `Unit._foot_kind`
# maps a unit's type flags onto one of these.
const FOOT_INFANTRY: int = 0
const FOOT_SPEAR: int = 1
const FOOT_ARCHER: int = 2

static var _mesh_cache: Dictionary = {}


## Facing-indicator mark: a left-side semicircle (rear) joined to an isosceles triangle
## (front), pointed along +X. Rotate the instance transform to face any direction.
## tip_factor controls how far the tip extends past the radius; 1.5 gives a clear point.
static func pointer_mesh(radius: float, tip_factor: float = 1.5) -> ArrayMesh:
	var key: String = "ptr%.2f_%.2f" % [radius, tip_factor]
	if _mesh_cache.has(key):
		return _mesh_cache[key]
	var segments: int = 8   # semicircle resolution
	var verts := PackedVector2Array()
	verts.push_back(Vector2.ZERO)   # fan centre
	# Semicircle from (0, +radius) going left to (0, -radius)
	for i in range(segments + 1):
		var a: float = PI * 0.5 + PI * float(i) / float(segments)
		verts.push_back(Vector2(cos(a), sin(a)) * radius)
	# Triangle tip along +X
	verts.push_back(Vector2(radius * tip_factor, 0.0))
	var n: int = verts.size()
	var idx := PackedInt32Array()
	for i in range(1, n - 1):
		idx.append(0)
		idx.append(i)
		idx.append(i + 1)
	idx.append(0)   # close: tip back to top of semicircle
	idx.append(n - 1)
	idx.append(1)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_mesh_cache[key] = mesh
	return mesh


## Disc mesh at the given radius, shared across all units. Built once and cached.
static func disc_mesh(radius: float) -> ArrayMesh:
	var key: float = snappedf(radius, 0.01)
	if _mesh_cache.has(key):
		return _mesh_cache[key]
	var segments: int = 10
	var verts := PackedVector2Array()
	verts.push_back(Vector2.ZERO)   # fan centre
	for i in range(segments + 1):
		var a: float = TAU * float(i) / float(segments)
		verts.push_back(Vector2(cos(a), sin(a)) * radius)
	var idx := PackedInt32Array()
	for i in range(segments):
		idx.append(0)
		idx.append(1 + i)
		idx.append(2 + i)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_mesh_cache[key] = mesh
	return mesh


## Directional dart (spearmen mark): a compact triangle pointed along +X with a flat rear,
## distinct from the round-backed infantry pointer. Kept short along the facing axis (front
## reach ~ the pointer's) so a rotated rank never merges into a bar — the failure of the old
## elongated rect, which striped whichever way the rank faced.
static func dart_mesh(radius: float) -> ArrayMesh:
	var key: String = "dart%.2f" % [radius]
	if _mesh_cache.has(key):
		return _mesh_cache[key]
	var verts := PackedVector2Array([
		Vector2(radius * 1.5, 0.0),     # front tip (+X)
		Vector2(-radius * 0.7, radius * 0.9),    # top rear corner
		Vector2(-radius * 0.7, -radius * 0.9),   # bottom rear corner
	])
	var idx := PackedInt32Array([0, 1, 2])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_mesh_cache[key] = mesh
	return mesh


## Directional kite (archer mark): a four-point shape pointed along +X with the front
## vertex extended well past the rear, so rotating it by facing reads as an arrow rather
## than the old symmetric diamond — which, laid flat across a rank, merged into stripes.
## The cross-axis stays compact (< the front reach) so a rotated rank can't flatten.
static func kite_mesh(radius: float) -> ArrayMesh:
	var key: String = "k%.2f" % [radius]
	if _mesh_cache.has(key):
		return _mesh_cache[key]
	var verts := PackedVector2Array([
		Vector2(radius * 1.6, 0.0),    # front tip (+X)
		Vector2(0.0, radius * 0.9),    # top
		Vector2(-radius * 0.7, 0.0),   # rear
		Vector2(0.0, -radius * 0.9),   # bottom
	])
	var idx := PackedInt32Array([0, 1, 2, 0, 2, 3])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_mesh_cache[key] = mesh
	return mesh


## A detailed figure silhouette (zoomed-in LOD), shared/cached across units. `is_cav`
## picks a mounted rider over a standing soldier; for foot, `foot_kind` selects the
## per-type held item (FOOT_INFANTRY / FOOT_SPEAR / FOOT_ARCHER). `outline` returns the
## scaled-up rim copy; `flip` mirrors it left-right so the figure faces the unit's march
## direction (MultiMesh 2D can't store a reflected instance transform, so we bake two
## meshes and swap). Built by fan-triangulating the figure's convex polygon parts.
##
## `weapon_hold_angle`/`shield_hold_angle` (docs/soldier-loadout-design.md phase 3, radians)
## orient the held-item glyph the unit's actual equipped Weapon/Shield type carries --
## resolved by the caller (Unit._build_figure_meshes) via LoadoutRegistry, never invented
## here. Both default to 0.0, which reproduces the originally-authored orientation
## bit-for-bit (see _rotate_polys_about), so a caller that omits them (every pre-phase-3
## call site, and the bow/cavalry figures below, which have no matching registry type to
## read a hold angle from) is unaffected. Included in the cache key like every other
## shape parameter, so distinct hold angles bake distinct meshes rather than colliding.
##
## `edge` above zero makes the `outline` an even band that wide round every part of the
## figure, in place of the scaled-up copy, which stands off further the further a part is
## from the figure's centre.
static func figure_mesh(is_cav: bool, foot_kind: int, mark_r: float, outline: bool, flip: bool,
		weapon_hold_angle: float = 0.0, shield_hold_angle: float = 0.0,
		edge: float = 0.0) -> ArrayMesh:
	var who: String = "cav" if is_cav else "foot%d" % foot_kind
	var key: String = "fig_%s_%s%s_%.2f_%.4f_%.4f_%.2f" % [who, "o" if outline else "b", "f" if flip else "",
			mark_r, weapon_hold_angle, shield_hold_angle, edge]
	if _mesh_cache.has(key):
		return _mesh_cache[key]
	var polys: Array = _horse_figure_polys(mark_r) if is_cav \
			else _foot_figure_polys(foot_kind, mark_r, weapon_hold_angle, shield_hold_angle)
	var shades: Array = []
	if not outline:
		# BODY meshes carry per-part vertex-colour shading (values around white, so the
		# per-instance team tint still multiplies through and team colour stays the
		# dominant read) plus a soft contact-shadow ellipse as the FIRST part -- parts
		# render in index order, so the same figure's body always overdraws its own
		# shadow. The outline stays a flat rim: no shadow (a scaled shadow would ring
		# the figure) and no shading.
		shades = _horse_figure_shades() if is_cav else _foot_figure_shades(foot_kind)
		# The cavalry shadow tracks the figure's MOUNT_FIGURE_SCALE lift so it stays
		# under the hooves; the foot figure is unscaled, so its shadow is too.
		var cav_shadow_r: float = mark_r * MOUNT_FIGURE_SCALE
		var shadow_centre := Vector2(0.0, 1.3 * cav_shadow_r) if is_cav else Vector2(0.0, 1.62 * mark_r)
		var shadow_radii := Vector2(1.6, 0.5) * cav_shadow_r if is_cav else Vector2(1.05, 0.42) * mark_r
		# Cavalry shadows overlap their neighbours at the current formation spacing (the
		# horse body is wider than the slot pitch), so theirs run much lighter -- stacked
		# pairs stay a subtle contact shade instead of multiplying into a dark band.
		var shadow_alpha: float = 0.12 if is_cav else 0.30
		polys.insert(0, _ellipse_poly(shadow_centre, shadow_radii))
		shades.insert(0, Color(0, 0, 0, shadow_alpha))
	if outline:
		polys = _grow_polys(polys, edge) if edge > 0.0 else _scale_polys(polys, FIGURE_OUTLINE_SCALE)
	if flip:
		polys = _mirror_polys_x(polys)
	var mesh := _mesh_from_polys(polys, shades)
	_mesh_cache[key] = mesh
	return mesh


## Per-part shading for _foot_figure_polys, ORDER-MATCHED to its output (torso, left
## leg, right leg, head, then the kind's held-item parts). _mesh_from_polys asserts
## the counts agree, so a part added to one side without the other fails loudly.
static func _foot_figure_shades(kind: int) -> Array:
	var shades: Array = [_shade(1.0), _shade(0.78), _shade(0.78), _shade(1.18)]
	match kind:
		FOOT_SPEAR:
			shades.append_array([_shade(0.88), _shade(1.18)])   # shaft, spearhead
		FOOT_ARCHER:
			for i in range(6):
				shades.append(_shade(0.9))                       # bow limb arc quads
			shades.append(_shade(1.05))                          # bowstring
		_:
			shades.append(_shade(1.08))                          # shield face
	return shades


## Per-part shading for _horse_figure_polys, ORDER-MATCHED to its output (mount body,
## neck, head, tail, four legs, rider torso, rider head).
static func _horse_figure_shades() -> Array:
	var shades: Array = [_shade(1.0), _shade(1.06), _shade(1.12), _shade(0.9)]
	for i in range(4):
		shades.append(_shade(0.76))
	shades.append_array([_shade(1.06), _shade(1.16)])
	return shades


static func _shade(v: float) -> Color:
	return Color(v, v, v, 1.0)


## A flattened ellipse polygon -- the figure contact shadow.
static func _ellipse_poly(centre: Vector2, radii: Vector2, segments: int = 12) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in range(segments):
		var a: float = TAU * float(i) / float(segments)
		out.push_back(centre + Vector2(cos(a) * radii.x, sin(a) * radii.y))
	return out


## Combine a list of convex polygons (each a PackedVector2Array) into one ArrayMesh
## surface, fan-triangulating each from its first vertex. When `shades` is non-empty
## it must parallel `polys` one Color per part; every vertex of that part carries it
## as a vertex colour (multiplying with the instance/modulate tint at draw time).
static func _mesh_from_polys(polys: Array, shades: Array = []) -> ArrayMesh:
	assert(shades.is_empty() or shades.size() == polys.size(),
			"shades must parallel polys part for part")
	var verts := PackedVector2Array()
	var colors := PackedColorArray()
	var idx := PackedInt32Array()
	for p in range(polys.size()):
		var poly: PackedVector2Array = polys[p]
		var base: int = verts.size()
		for v in poly:
			verts.push_back(v)
			if not shades.is_empty():
				colors.push_back(shades[p])
		for i in range(1, poly.size() - 1):
			idx.push_back(base)
			idx.push_back(base + i)
			idx.push_back(base + i + 1)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	if not shades.is_empty():
		arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Scale every vertex of every polygon about the origin (the figure's centre) to
## produce the slightly larger outline silhouette.
static func _scale_polys(polys: Array, s: float) -> Array:
	var out: Array = []
	for poly in polys:
		var scaled := PackedVector2Array()
		for v in poly:
			scaled.push_back(v * s)
		out.push_back(scaled)
	return out


## Push every side of every convex polygon outward by `width`.
static func _grow_polys(polys: Array, width: float) -> Array:
	var out: Array = []
	for poly in polys:
		out.append_array(Geometry2D.offset_polygon(poly, width, Geometry2D.JOIN_MITER))
	return out


## Rotate every vertex of every polygon about `pivot` by `angle` radians -- used to
## orient a held item (spear, shield) to its weapon/shield type's hold angle without
## re-authoring the polygon's own shape. An angle of exactly 0.0 is a no-op (returns
## the input `polys` unchanged, not a rotated copy), so a type left at
## LoadoutRegistry's neutral default renders identically to the pre-phase-3 baked
## orientation.
static func _rotate_polys_about(polys: Array, pivot: Vector2, angle: float) -> Array:
	if is_zero_approx(angle):
		return polys
	var out: Array = []
	for poly in polys:
		var rotated := PackedVector2Array()
		for v in poly:
			rotated.push_back(pivot + (v - pivot).rotated(angle))
		out.push_back(rotated)
	return out


## Mirror every vertex left-right about the figure's centre (negate x), producing the
## opposite-facing figure. Reverses polygon winding, but 2D canvas meshes aren't
## backface-culled, so the silhouette renders the same.
static func _mirror_polys_x(polys: Array) -> Array:
	var out: Array = []
	for poly in polys:
		var mirrored := PackedVector2Array()
		for v in poly:
			mirrored.push_back(Vector2(-v.x, v.y))
		out.push_back(mirrored)
	return out


## A convex polygon approximating a circle of `radius` centred at `c`, for figure
## heads (a coarse disc — these are a few px across on screen).
static func _disc_poly(c: Vector2, radius: float, segments: int = 8) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(segments):
		var a: float = TAU * float(i) / float(segments)
		pts.push_back(c + Vector2(cos(a), sin(a)) * radius)
	return pts


## Convex-polygon parts of a standing foot soldier, centred on the origin
## (screen-up = -y): a head, a tapering torso and two legs, plus a per-type held
## item (`kind`) on one flank so spearmen / archers / infantry stay distinct up
## close. Sizes scale with the mark radius so the figure tracks the mark it replaces.
## `weapon_hold_angle`/`shield_hold_angle` orient the held item -- see figure_mesh's
## own doc comment for where they come from and why the bow ignores its param.
static func _foot_figure_polys(kind: int, r: float, weapon_hold_angle: float = 0.0,
		shield_hold_angle: float = 0.0) -> Array:
	var parts: Array = _foot_body_polys(r)
	match kind:
		FOOT_SPEAR:
			parts.append_array(_spear_polys(r, weapon_hold_angle))
		FOOT_ARCHER:
			parts.append_array(_bow_polys(r))
		_:
			parts.append_array(_shield_polys(r, shield_hold_angle))
	return parts


## The bare standing-soldier silhouette (head, torso, two legs), shared by every
## foot type before its held item is added.
static func _foot_body_polys(r: float) -> Array:
	var head := _disc_poly(Vector2(0.0, -1.35 * r), 0.5 * r)
	var torso := PackedVector2Array([
		Vector2(-0.85 * r, -0.85 * r), Vector2(0.85 * r, -0.85 * r),
		Vector2(0.5 * r, 0.45 * r), Vector2(-0.5 * r, 0.45 * r),
	])
	var leg_l := PackedVector2Array([
		Vector2(-0.5 * r, 0.45 * r), Vector2(-0.1 * r, 0.45 * r),
		Vector2(-0.1 * r, 1.75 * r), Vector2(-0.5 * r, 1.75 * r),
	])
	var leg_r := PackedVector2Array([
		Vector2(0.1 * r, 0.45 * r), Vector2(0.5 * r, 0.45 * r),
		Vector2(0.5 * r, 1.75 * r), Vector2(0.1 * r, 1.75 * r),
	])
	return [torso, leg_l, leg_r, head]


## A spear held upright on the figure's right: a thin shaft rising above the head
## with a small triangular head, protruding past the body silhouette. `hold_angle`
## (radians, docs/soldier-loadout-design.md phase 3 -- Weapon.default_hold_angle)
## rotates the whole spear about a pivot near the gripping hand (hip height); 0.0
## reproduces the originally-authored dead-vertical orientation bit-for-bit.
static func _spear_polys(r: float, hold_angle: float = 0.0) -> Array:
	var shaft := PackedVector2Array([
		Vector2(0.78 * r, -2.0 * r), Vector2(1.0 * r, -2.0 * r),
		Vector2(1.0 * r, 1.55 * r), Vector2(0.78 * r, 1.55 * r),
	])
	var head := PackedVector2Array([
		Vector2(0.89 * r, -2.6 * r), Vector2(1.22 * r, -1.9 * r),
		Vector2(0.56 * r, -1.9 * r),
	])
	var grip := Vector2(0.9 * r, 0.45 * r)
	return _rotate_polys_about([shaft, head], grip, hold_angle)


## A bow held on the figure's right: a curved limb (an arc strip) with a straight
## bowstring across its tips, reaching past the body silhouette.
static func _bow_polys(r: float) -> Array:
	var c := Vector2(0.25 * r, -0.2 * r)
	var rad: float = 1.15 * r
	var a0: float = -0.95
	var a1: float = 0.95
	var parts: Array = _arc_strip(c, rad, a0, a1, 0.2 * r)
	var tip0: Vector2 = c + Vector2(cos(a0), sin(a0)) * rad
	var tip1: Vector2 = c + Vector2(cos(a1), sin(a1)) * rad
	parts.push_back(_line_quad(tip0, tip1, 0.07 * r))
	return parts


## A heater shield held on the figure's left: a convex pentagon protruding past
## the torso so the silhouette reads as a shield-bearer. `hold_angle` (radians,
## docs/soldier-loadout-design.md phase 3 -- Shield.default_hold_angle) rotates the
## shield about a pivot near the shield arm's grip (the inner edge, chest height);
## 0.0 reproduces the originally-authored orientation bit-for-bit.
static func _shield_polys(r: float, hold_angle: float = 0.0) -> Array:
	var shield := PackedVector2Array([
		Vector2(-1.3 * r, -0.7 * r), Vector2(-0.5 * r, -0.7 * r),
		Vector2(-0.5 * r, 0.25 * r), Vector2(-0.9 * r, 0.7 * r),
		Vector2(-1.3 * r, 0.25 * r),
	])
	var grip := Vector2(-0.5 * r, -0.2 * r)
	return _rotate_polys_about([shield], grip, hold_angle)


## A curved strip — an arc of `radius` about `c` from angle `a0` to `a1`, `thickness`
## wide — as a list of convex trapezoid quads (each fan-triangulable). Used for the
## archer's bow limb, which a single convex polygon can't represent.
static func _arc_strip(c: Vector2, radius: float, a0: float, a1: float,
		thickness: float, segments: int = 6) -> Array:
	var quads: Array = []
	var inner: float = radius - thickness * 0.5
	var outer: float = radius + thickness * 0.5
	for i in range(segments):
		var t0: float = a0 + (a1 - a0) * float(i) / float(segments)
		var t1: float = a0 + (a1 - a0) * float(i + 1) / float(segments)
		var d0 := Vector2(cos(t0), sin(t0))
		var d1 := Vector2(cos(t1), sin(t1))
		quads.push_back(PackedVector2Array([
			c + d0 * inner, c + d0 * outer, c + d1 * outer, c + d1 * inner,
		]))
	return quads


## A thin rectangle (a line of half-width `hw`) from `a` to `b`, as one convex quad.
static func _line_quad(a: Vector2, b: Vector2, hw: float) -> PackedVector2Array:
	var dir: Vector2 = b - a
	dir = dir.normalized() if dir.length_squared() > 0.00000001 else Vector2.RIGHT
	var n := Vector2(-dir.y, dir.x) * hw
	return PackedVector2Array([a + n, b + n, b - n, a - n])


## Convex-polygon parts of a mounted rider, centred on the origin, facing screen-right
## (+x) by default: a mount body with a neck and head reaching forward, a tail at the
## rear, four legs, and an upright rider. The render flips it horizontally from the
## unit's facing.x so the regiment's horses face its march/charge direction.
static func _horse_figure_polys(r: float) -> Array:
	var body := PackedVector2Array([
		Vector2(-1.25 * r, 0.18 * r), Vector2(-0.9 * r, -0.15 * r),
		Vector2(0.85 * r, -0.15 * r), Vector2(1.2 * r, 0.12 * r),
		Vector2(0.85 * r, 0.6 * r), Vector2(-0.9 * r, 0.6 * r),
	])
	var parts: Array = [body]
	# Neck rising forward from the chest, with a muzzle reaching ahead (+x).
	var neck := PackedVector2Array([
		Vector2(0.95 * r, -0.05 * r), Vector2(1.55 * r, -0.95 * r),
		Vector2(1.8 * r, -0.7 * r), Vector2(1.25 * r, 0.12 * r),
	])
	parts.push_back(neck)
	var head := PackedVector2Array([
		Vector2(1.55 * r, -1.05 * r), Vector2(2.0 * r, -0.92 * r),
		Vector2(1.88 * r, -0.58 * r), Vector2(1.5 * r, -0.68 * r),
	])
	parts.push_back(head)
	# Tail trailing down off the hindquarters (-x).
	var tail := PackedVector2Array([
		Vector2(-1.2 * r, -0.05 * r), Vector2(-1.0 * r, 0.05 * r),
		Vector2(-1.4 * r, 0.95 * r), Vector2(-1.62 * r, 0.8 * r),
	])
	parts.push_back(tail)
	for cx in [-0.95 * r, -0.4 * r, 0.4 * r, 0.85 * r]:
		parts.push_back(PackedVector2Array([
			Vector2(cx - 0.11 * r, 0.6 * r), Vector2(cx + 0.11 * r, 0.6 * r),
			Vector2(cx + 0.11 * r, 1.55 * r), Vector2(cx - 0.11 * r, 1.55 * r),
		]))
	# Rider seated just behind the mount's centre.
	var rider_torso := PackedVector2Array([
		Vector2(-0.5 * r, -0.9 * r), Vector2(0.45 * r, -0.9 * r),
		Vector2(0.3 * r, -0.15 * r), Vector2(-0.4 * r, -0.15 * r),
	])
	parts.push_back(rider_torso)
	parts.push_back(_disc_poly(Vector2(-0.05 * r, -1.3 * r), 0.42 * r))
	# Lift the whole assembled figure to real warhorse dimensions in one place, so
	# the authored part vertices above keep their readable mark-radius proportions.
	return _scale_polys(parts, MOUNT_FIGURE_SCALE)
