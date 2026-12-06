extends Node
## 인게임 트레일러만 단독 재생한다(점검·녹화용).
##   재생:      Godot --path . res://scenes/trailer_cinematic.tscn
##   영상 녹화: Godot --path . --write-movie trailer.avi --fixed-fps 30 res://scenes/trailer_cinematic.tscn -- --trailer-quit
## 발표 시연(Start_INNO_Demo.cmd)에서는 live_demo.gd가 같은 연출을 재생한다.

const Director := preload("res://scripts/cinematic/trailer_director.gd")


func _ready() -> void:
	var director := Director.new()
	director.name = "TrailerDirector"
	director.standalone = true
	SceneFlow.add_child(director)
	director.start(SceneFlow)
