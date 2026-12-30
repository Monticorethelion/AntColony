class_name Ant
extends Node2D
## Base of ColonyAnt: the state and orders other pieces use. Brains (jobs) drive it via go_to();
## ColonyAnt does the walking and AntRenderer the drawing.

signal arrived
signal path_failed

var cell := Vector2i.ZERO
var path: Array[Vector2i] = []
var speed := 40.0               ## px / sec
var job := "idle"               ## "idle", "dig", "haul", "build", "guard" (jobs piece owns meaning)
var caste := "worker"           ## evolution piece owns meaning
var carrying := ""              ## resource id being carried, "" if none
var carry_amount := 0
var stats := {"dig": 1.0, "speed": 1.0, "carry": 1, "swim": 0.0, "fight": 1.0}
var heading := Vector2.RIGHT
var moving := false

func place(c: Vector2i) -> void:
	cell = c
	position = WorldData.cell_to_pos(c)

func go_to(target: Vector2i, nav: ColonyNav) -> bool:
	var p := nav.find_path(cell, target)
	if p.is_empty():
		path_failed.emit()
		return false
	path = p
	if not path.is_empty() and path[0] == cell:
		path.remove_at(0)
	moving = true
	if path.is_empty():
		moving = false
		arrived.emit()
	return true

func stop() -> void:
	path.clear()
	moving = false
