extends GutTest
## The slow battle tests' shorter length under coverage (test/helpers/coverage_length.gd).

const CoverageLength = preload("res://test/helpers/coverage_length.gd")


func test_the_plain_run_takes_every_case_and_tick() -> void:
	assert_eq(CoverageLength.cases(["a", "b", "c"], [1], false), ["a", "b", "c"])
	assert_eq(CoverageLength.ticks(9600, 600, false), 9600)


func test_a_coverage_run_takes_the_cases_and_ticks_named() -> void:
	assert_eq(CoverageLength.cases(["a", "b", "c"], [2, 0], true), ["c", "a"])
	assert_eq(CoverageLength.ticks(9600, 600, true), 600)
	assert_eq(CoverageLength.ticks(300, 600, true), 300, "never longer than the plain run")


func test_a_coverage_run_is_one_that_names_a_report() -> void:
	var named: String = OS.get_environment("COVERAGE_LCOV_FILE")
	OS.set_environment("COVERAGE_LCOV_FILE", "")
	var plain: bool = CoverageLength.under_coverage()
	OS.set_environment("COVERAGE_LCOV_FILE", "res://coverage/lcov.info")
	var covered: bool = CoverageLength.under_coverage()
	OS.set_environment("COVERAGE_LCOV_FILE", named)
	assert_false(plain, "no report named: the plain run")
	assert_true(covered, "a report named: a coverage run")
