extends CanvasLayer
## Campaign-map UI, built in code (same convention as the battle HUD): a turn /
## faction banner, a standings line, an End Turn button, a diplomacy panel, a
## selection/help line, a transient action message, and a victory/defeat overlay.
## Talks to CampaignMap via signals (button presses) and plain update methods
## (state pushes).

signal end_turn_pressed
signal restart_pressed
signal menu_pressed
## Emitted when the player toggles their stance toward a faction; CampaignMap
## decides whether that means declare war or sue for peace from the current stance.
signal diplomacy_toggled(faction_id: int)
## Emitted when the player flips the battle-resolution mode: true = auto-resolve
## clashes on the map ("quick resolve"), false = fight them out in the tactical battle.
signal auto_resolve_toggled(on: bool)
## Emitted when the player pauses or resumes campaign time.
signal pause_pressed
## Emitted when the player steps the campaign clock to the next speed.
signal speed_pressed
## Emitted when the player turns the fog of war on or off (Settings.fog_of_war).
signal fog_toggled
## Emitted when the player changes between turns and real time (CampaignBattle.real_time).
signal real_time_toggled
## Emitted when the player turns the armies' need of food on or off (CampaignBattle.armies_eat).
signal food_toggled

const CampaignBattle = preload("res://scripts/campaign/CampaignBattle.gd")

var _turn_label: Label
var _clock_label: Label
var _pause_button: Button
var _speed_button: Button
var _standings_label: Label
var _selection_label: Label
var _flash_label: Label
var _end_turn_button: Button
var _menu_button: Button
var _real_time_toggle: CheckButton
var _diplomacy_box: VBoxContainer
var _overlay: ColorRect
var _overlay_label: Label

var _flash_timer := 0.0


func _ready() -> void:
	# Title / turn banner (top-left).
	_turn_label = Label.new()
	_turn_label.position = Vector2(16, 12)
	_turn_label.add_theme_font_size_override("font_size", 22)
	add_child(_turn_label)

	# Province standings (top-left, under the banner).
	_standings_label = Label.new()
	_standings_label.position = Vector2(16, 44)
	_standings_label.add_theme_font_size_override("font_size", 15)
	_standings_label.add_theme_color_override("font_color", Color(1, 1, 1, 0.85))
	add_child(_standings_label)

	# Campaign clock (top-centre): the date the world is at, plus its own controls, so
	# time reads as a first-class part of the campaign rather than a status footnote.
	_clock_label = Label.new()
	_clock_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_clock_label.position = Vector2(-120, 12)
	_clock_label.custom_minimum_size = Vector2(240, 0)
	_clock_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_clock_label.add_theme_font_size_override("font_size", 18)
	add_child(_clock_label)

	_pause_button = Button.new()
	_pause_button.text = "Resume"
	_pause_button.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_pause_button.position = Vector2(-96, 40)
	_pause_button.custom_minimum_size = Vector2(88, 28)
	_pause_button.pressed.connect(func(): pause_pressed.emit())
	add_child(_pause_button)

	_speed_button = Button.new()
	_speed_button.text = "Speed 1x"
	_speed_button.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_speed_button.position = Vector2(8, 40)
	_speed_button.custom_minimum_size = Vector2(88, 28)
	_speed_button.pressed.connect(func(): speed_pressed.emit())
	add_child(_speed_button)

	# Battle-resolution toggle (top-left, under standings): off = fight clashes out in
	# the tactical battle; on = auto-resolve them on the map for a quick game.
	var resolve_toggle := CheckButton.new()
	resolve_toggle.text = "Auto-resolve battles"
	resolve_toggle.position = Vector2(12, 66)
	resolve_toggle.add_theme_font_size_override("font_size", 13)
	resolve_toggle.toggled.connect(func(on: bool): auto_resolve_toggled.emit(on))
	add_child(resolve_toggle)

	# And who commands in those that are fought out: the player, or his own general, from
	# whom he can take any unit back.
	var general_toggle := CheckButton.new()
	general_toggle.name = "GeneralLeads"
	general_toggle.text = "My general leads my battles"
	general_toggle.position = Vector2(12, 92)
	general_toggle.add_theme_font_size_override("font_size", 13)
	general_toggle.button_pressed = CampaignBattle.general_leads
	general_toggle.toggled.connect(func(on: bool): CampaignBattle.general_leads = on)
	add_child(general_toggle)

	# The fog of war is one setting for battles and for the map.
	var fog_toggle := CheckButton.new()
	fog_toggle.name = "FogOfWar"
	fog_toggle.text = "Fog of war"
	fog_toggle.tooltip_text = "See only your own provinces and those beside your armies, here and in battle."
	fog_toggle.position = Vector2(12, 118)
	fog_toggle.add_theme_font_size_override("font_size", 13)
	fog_toggle.button_pressed = Settings.fog_of_war
	fog_toggle.toggled.connect(_on_fog_toggled)
	add_child(fog_toggle)

	# Turns, or armies that march while the campaign clock runs.
	_real_time_toggle = CheckButton.new()
	_real_time_toggle.name = "RealTime"
	_real_time_toggle.text = "Armies march in real time"
	_real_time_toggle.tooltip_text = "Armies take days to reach the next province while the clock runs, and all factions move at once. It can be changed while no army is on the march."
	_real_time_toggle.position = Vector2(12, 144)
	_real_time_toggle.add_theme_font_size_override("font_size", 13)
	_real_time_toggle.button_pressed = CampaignBattle.real_time
	_real_time_toggle.toggled.connect(_on_real_time_toggled)
	add_child(_real_time_toggle)

	var food_toggle := CheckButton.new()
	food_toggle.name = "ArmiesEat"
	food_toggle.text = "Armies need food"
	food_toggle.tooltip_text = "Each province feeds only so many men. A larger army eats it bare, then lives for some days off its packs, and then loses men."
	food_toggle.position = Vector2(12, 170)
	food_toggle.add_theme_font_size_override("font_size", 13)
	food_toggle.button_pressed = CampaignBattle.armies_eat
	food_toggle.toggled.connect(_on_food_toggled)
	add_child(food_toggle)

	# End Turn (top-right).
	_end_turn_button = Button.new()
	_end_turn_button.text = "End Turn"
	_end_turn_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_end_turn_button.position = Vector2(-128, 12)
	_end_turn_button.custom_minimum_size = Vector2(112, 34)
	_end_turn_button.pressed.connect(func(): end_turn_pressed.emit())
	add_child(_end_turn_button)

	# Menu (top-right, under End Turn).
	_menu_button = Button.new()
	_menu_button.text = "Main Menu"
	_menu_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_menu_button.position = Vector2(-128, 52)
	_menu_button.custom_minimum_size = Vector2(112, 30)
	_menu_button.pressed.connect(func(): menu_pressed.emit())
	add_child(_menu_button)

	# Diplomacy panel (top-right, under the buttons): one row per other faction with
	# its current stance and a toggle (declare war / sue for peace). Rows are rebuilt
	# by update_diplomacy() from the live state.
	_diplomacy_box = VBoxContainer.new()
	_diplomacy_box.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_diplomacy_box.position = Vector2(-208, 92)
	_diplomacy_box.custom_minimum_size = Vector2(192, 0)
	_diplomacy_box.add_theme_constant_override("separation", 4)
	add_child(_diplomacy_box)

	# Selection / help line (bottom-left).
	_selection_label = Label.new()
	_selection_label.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_selection_label.position = Vector2(16, -54)
	_selection_label.add_theme_font_size_override("font_size", 15)
	_selection_label.add_theme_color_override("font_color", Color(1, 1, 1, 0.9))
	add_child(_selection_label)

	# Transient action message (along the bottom, above the help line). A long one takes a second line, upward.
	_flash_label = Label.new()
	_flash_label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_flash_label.offset_left = 16
	_flash_label.offset_right = -16
	_flash_label.offset_top = -59
	_flash_label.offset_bottom = -59
	_flash_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_flash_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_flash_label.add_theme_font_size_override("font_size", 16)
	_flash_label.add_theme_color_override("font_color", Color(1.0, 0.92, 0.5))
	add_child(_flash_label)

	# Victory / defeat overlay (hidden until the war is decided).
	_overlay = ColorRect.new()
	_overlay.color = Color(0, 0, 0, 0.7)
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.visible = false
	add_child(_overlay)

	_overlay_label = Label.new()
	_overlay_label.set_anchors_preset(Control.PRESET_CENTER)
	_overlay_label.position = Vector2(-240, -60)
	_overlay_label.custom_minimum_size = Vector2(480, 0)
	_overlay_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_overlay_label.add_theme_font_size_override("font_size", 26)
	_overlay.add_child(_overlay_label)

	var again := Button.new()
	again.text = "New Campaign"
	again.set_anchors_preset(Control.PRESET_CENTER)
	again.position = Vector2(-150, 10)
	again.custom_minimum_size = Vector2(140, 36)
	# reset_for_new_campaign() (via restart_pressed -> CampaignMap) hides the overlay.
	again.pressed.connect(func(): restart_pressed.emit())
	_overlay.add_child(again)

	var menu := Button.new()
	menu.text = "Main Menu"
	menu.set_anchors_preset(Control.PRESET_CENTER)
	menu.position = Vector2(10, 10)
	menu.custom_minimum_size = Vector2(140, 36)
	menu.pressed.connect(func(): menu_pressed.emit())
	_overlay.add_child(menu)


func _on_real_time_toggled(on: bool) -> void:
	CampaignBattle.real_time = on
	real_time_toggled.emit()


func _on_food_toggled(on: bool) -> void:
	CampaignBattle.armies_eat = on
	food_toggled.emit()


## Show what goes with turns or with real time. `may_change` is whether the player can change now.
func update_real_time(may_change: bool) -> void:
	_real_time_toggle.disabled = not may_change
	_end_turn_button.visible = not CampaignBattle.real_time


func _on_fog_toggled(on: bool) -> void:
	Settings.fog_of_war = on
	fog_toggled.emit()


func _process(delta: float) -> void:
	if _flash_timer > 0.0:
		_flash_timer -= delta
		if _flash_timer <= 0.0:
			_flash_label.text = ""


## `date` is the time of year, or "" where it does not matter.
func update_turn(turn: int, faction_name: String, color: Color, ruler: String = "", date: String = "") -> void:
	var label_text := "Turn %d — %s" % [turn, faction_name]
	if CampaignBattle.real_time:
		label_text = faction_name
	if ruler != "":
		label_text += " (%s)" % ruler
	if date != "":
		label_text += ", %s" % date
	_turn_label.text = label_text
	_turn_label.add_theme_color_override("font_color", color)


## Push the campaign clock readout: the date, whether time is running, and the speed
## it runs at. Paused shows the date greyed with a "(paused)" tag so a stopped clock
## is never mistaken for a stalled game.
func update_clock(date_text: String, paused: bool, speed: float) -> void:
	if _clock_label == null:
		return
	_clock_label.text = "%s%s" % [date_text, "  (paused)" if paused else ""]
	_clock_label.add_theme_color_override(
			"font_color", Color(1, 1, 1, 0.6) if paused else Color(1, 1, 1, 1))
	_pause_button.text = "Resume" if paused else "Pause"
	_speed_button.text = "Speed %sx" % String.num(speed, 0)


func update_standings(text: String) -> void:
	_standings_label.text = text


## Rebuild the diplomacy panel from `entries`, each {id, name, color, at_war, truce}.
## One row per other surviving faction: a stance label and a button that toggles
## war/peace (emitting diplomacy_toggled with the faction id). While a truce is active
## (truce > 0) the row shows the turns left and the Declare War button is disabled.
## An empty list clears the panel (e.g. when only the player remains).
func update_diplomacy(entries: Array) -> void:
	for child in _diplomacy_box.get_children():
		child.queue_free()
	for e in entries:
		var fid: int = int(e["id"])
		var at_war: bool = bool(e["at_war"])
		var color: Color = e.get("color", Color.WHITE)
		var truce: int = int(e.get("truce", 0))

		var label := Label.new()
		if at_war:
			label.text = "%s ⚔ War" % e["name"]
		elif truce > 0:
			label.text = "%s ☮ Truce (%d)" % [e["name"], truce]
		else:
			label.text = "%s ☮ Peace" % e["name"]
		label.add_theme_font_size_override("font_size", 13)
		label.add_theme_color_override("font_color", color)
		_diplomacy_box.add_child(label)

		var button := Button.new()
		button.text = "Sue for Peace" if at_war else "Declare War"
		button.add_theme_font_size_override("font_size", 13)
		button.custom_minimum_size = Vector2(192, 26)
		# A truce blocks declaring war until it expires: grey the toggle out and
		# spell out why, so the player isn't left wondering why the button does nothing.
		if not at_war and truce > 0:
			button.disabled = true
			button.tooltip_text = "Truce: %d turn(s) left" % truce
		button.pressed.connect(func(): diplomacy_toggled.emit(fid))
		_diplomacy_box.add_child(button)


func update_selection(text: String) -> void:
	_selection_label.text = text


## Show a message for `seconds`, or for as long as it takes to read at `letters` a second if that is longer.
func flash(text: String, seconds: float = 3.0, letters: float = 20.0) -> void:
	_flash_label.text = text
	_flash_timer = maxf(seconds, text.length() / letters)


func show_victory(text: String) -> void:
	_overlay_label.text = text
	_overlay.visible = true
	_end_turn_button.disabled = true


## Restore the HUD for a fresh campaign: hide the end overlay and re-enable End Turn
## (show_victory disables it). Called by CampaignMap when (re)starting a campaign.
func reset_for_new_campaign() -> void:
	_overlay.visible = false
	_end_turn_button.disabled = false
	_flash_label.text = ""
	_flash_timer = 0.0
