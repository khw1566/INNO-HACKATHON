extends "res://scripts/main.gd"


func _ready() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--a3-scenario="):
			GameConfig.scenario_id = argument.trim_prefix("--a3-scenario=")
	super._ready()
