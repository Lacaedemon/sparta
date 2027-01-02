extends GutTest
## WhoLed: who led the player's army in a battle, as the campaign's news says it.


## The story of a battle in which the general led so many of four units, at so many seconds.
func _story(course: Array) -> String:
	var who := WhoLed.new()
	for at: Array in course:
		who.note(at[1], 4, at[0])
	return who.story()


func test_one_who_led_all_along() -> void:
	assert_eq(_story([]), "", "no battle, no story")
	assert_eq(_story([[1.0, 0], [90.0, 0]]), "led by you")
	assert_eq(_story([[1.0, 4], [90.0, 4]]), "led by your general")
	assert_eq(_story([[1.0, 2], [90.0, 4]]), "led by you and your general")


func test_the_first_change_counts() -> void:
	assert_eq(_story([[1.0, 4], [170.0, 3], [200.0, 0]]), "led by your general until you stepped in after 3 min")
	assert_eq(_story([[1.0, 0], [42.0, 4], [80.0, 0]]), "led by you until your general stepped in after 42 s")


func test_a_choice_made_as_the_battle_opens_is_no_change() -> void:
	assert_eq(_story([[0.1, 0], [3.0, 4], [90.0, 4]]), "led by your general")


func test_an_army_that_is_gone_changes_nothing() -> void:
	var who := WhoLed.new()
	who.note(4, 4, 1.0)
	who.note(0, 0, 90.0)
	assert_eq(who.story(), "led by your general")
