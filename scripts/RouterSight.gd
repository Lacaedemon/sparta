class_name RouterSight
extends RefCounted
## The one ManPerception the routed men and the riders riding them down see by (SoldierFlight).

const ManPerceptionRef = preload("res://scripts/ManPerception.gd")

## Made on first use rather than in a static initializer: one there runs while the class that
## holds it is still being loaded, before ManPerception's own preloads are compiled, whenever a
## test or tool loads that class first.
static var _made: RefCounted = null


## The routers' ManPerception, made on its first use.
static func perception() -> RefCounted:
	if _made == null:
		_made = ManPerceptionRef.new()
	return _made
