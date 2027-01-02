class_name NativeSim
extends RefCounted
## The optional C++ library (native/README.md). Where it is built, the slowest passes over the men run
## in it; where it is not, the same passes run as the scripts write them. The battle is the same bit
## for bit either way, so nothing but the time it takes may hang on which one runs.

## Set this environment variable to 0 to run on the scripts alone with the library built.
const SWITCH := "SPARTA_NATIVE"
const PUSH_BACK := &"SpartaPushBack"
const BODIES := &"SpartaBodies"
const STEERING := &"SpartaSteering"
const KEEPING := &"SpartaKeeping"

## Whether the library is used where it is built. A test or a benchmark may turn it off.
static var enabled: bool = OS.get_environment(SWITCH) != "0"
static var _current: Variant = null   # is_current's answer, once read


## Whether the library is built and loaded, in use or not.
static func is_built() -> bool:
	return ClassDB.class_exists(PUSH_BACK)


## Whether the library is built, and from the sources as they now are. An old one would fight by old
## rules, so it is not used. Read once: neither can change while the game runs.
static func is_current() -> bool:
	if _current == null:
		_current = is_built() and _use(NativeSources.match_the_build())
	return _current


## Say whether the library that is built is used: it is where it `matches` its sources.
static func _use(matches: bool) -> bool:
	if matches:
		print("[native] the C++ library is loaded")
	else:
		push_warning("[native] the C++ library is out of date, so the game runs on the scripts. "
				+ "Run tools/native/build.sh to build it again.")
	return matches


## The push-back's C++ passes (native/src/push_back.hpp), or null to run the scripts' own. Made anew
## for each pass, which costs nothing beside it: one kept in a static would outlive the library when
## the game closes.
static func push_back() -> RefCounted:
	if not enabled or not is_current():
		return null
	var passes: RefCounted = ClassDB.instantiate(PUSH_BACK)
	passes.configure(SoldierPushBack.COINCIDENT, SoldierPushBack.ROUNDOFF, SoldierBodies.REST_SPEED)
	passes.configure_blows(SoldierCombat.STATIC_FRICTION_VELOCITY_GATE, SoldierCombat.STATIC_FRICTION_THRESHOLD,
			SoldierCombat.FRICTION_BRACING_MULTIPLIER, SoldierCombat.KNOCKBACK_SPEED_MAX,
			GaitLimits.FLEE_SPEED_MULTIPLIER)
	return passes


## The men's own step's C++ passes (native/src/bodies.hpp), or null to run the script's own.
static func bodies() -> RefCounted:
	return ClassDB.instantiate(BODIES) if enabled and is_current() else null


## The C++ pass by which men steer apart (native/src/steering.hpp), or null to run the script's own.
static func steering() -> RefCounted:
	return ClassDB.instantiate(STEERING) if enabled and is_current() else null


## The C++ passes by which each man reads his place on the men he keeps on (native/src/keeping.hpp), or
## null to run the scripts' own.
static func keeping() -> RefCounted:
	return ClassDB.instantiate(KEEPING) if enabled and is_current() else null
