extends RefCounted
## How long a slow battle test runs. Under coverage every counted line slows the battle several
## times over, and playing the same lines again for another case, or on for thousands of ticks,
## covers nothing new. So a slow test names the cases and ticks it needs there; the plain run,
## which checks the behaviour, always takes them all.
## Not a GUT test (no test_ prefix), so the runner never collects it; preload it as a const.


## Whether this is a coverage run: tools/check.sh names the report for test/post_run_hook.gd.
static func under_coverage() -> bool:
	return OS.get_environment("COVERAGE_LCOV_FILE") != ""


## All of `cases`, or under coverage only those at the indices `kept`.
static func cases(all: Array, kept: Array, short: bool = under_coverage()) -> Array:
	return kept.map(func(i: int) -> Variant: return all[i]) if short else all


## `full` ticks, or under coverage `fewer`.
static func ticks(full: int, fewer: int, short: bool = under_coverage()) -> int:
	return mini(full, fewer) if short else full
