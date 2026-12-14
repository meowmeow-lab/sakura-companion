extends Node2D


func _ready() -> void:
	call_deferred("_enter_main")


func _enter_main() -> void:
	get_tree().change_scene_to_file("res://scenes/newmain.tscn")
