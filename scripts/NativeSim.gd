class_name NativeSim
extends RefCounted
## The optional C++ library (native/README.md). Where it is built, the slowest passes over the men run
## in it; where it is not, the same passes run as the scripts write them. The battle is the same bit
## for bit either way, so nothing but the time it takes may hang on which one runs.

## Set this environment variable to 0 to run on the scripts alone with the library built.
const SWITCH := "SPARTA_NATIVE"
const PUSH_BACK := &"SpartaPushBack"

## Whether the library is used where it is built. A test or a benchmark may turn it off.
static var enabled: bool = OS.get_environment(SWITCH) != "0"


## Whether the library is built and loaded, in use or not.
static func is_built() -> bool:
	return ClassDB.class_exists(PUSH_BACK)


## The push-back's C++ passes (native/src/push_back.hpp), or null to run the scripts' own. Made anew
## for each pass, which costs nothing beside it: one kept in a static would outlive the library when
## the game closes.
static func push_back() -> RefCounted:
	if not enabled or not is_built():
		return null
	var passes: RefCounted = ClassDB.instantiate(PUSH_BACK)
	passes.configure(SoldierPushBack.COINCIDENT, SoldierPushBack.ROUNDOFF, SoldierBodies.REST_SPEED)
	return passes
