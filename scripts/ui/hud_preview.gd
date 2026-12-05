extends "res://scripts/main.gd"

const MockVehicle = preload("res://scripts/ui/mock_vehicle.gd")


func _ready() -> void:
	super._ready()
	var preview := MockVehicle.new()
	preview.hide()
	add_child(preview)
	$Hud.set_vehicle(preview)


func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	var index: int = event.physical_keycode - KEY_1
	if index >= 0 and index < GameConfig.DIFFICULTIES.size():
		GameConfig.set_difficulty(GameConfig.DIFFICULTIES[index])
		get_viewport().set_input_as_handled()
