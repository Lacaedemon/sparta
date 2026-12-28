class_name PlanningScreen
extends CanvasLayer
## Shown while the battle waits for the enemy general's plan (ModelGeneral), with a way to go on without.

signal skipped

const ABOVE_THE_HUD := 100


func _init() -> void:
	layer = ABOVE_THE_HUD
	process_mode = Node.PROCESS_MODE_ALWAYS
	var middle := CenterContainer.new()
	middle.set_anchors_preset(Control.PRESET_FULL_RECT)
	middle.mouse_filter = Control.MOUSE_FILTER_IGNORE   # the field can be looked over meanwhile
	add_child(middle)
	var panel := PanelContainer.new()
	middle.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)
	var label := Label.new()
	label.text = "The enemy's general is making his plan..."
	label.add_theme_font_size_override("font_size", 20)
	box.add_child(label)
	var button := Button.new()
	button.text = "Begin without it"
	button.pressed.connect(func() -> void: skipped.emit())
	box.add_child(button)
