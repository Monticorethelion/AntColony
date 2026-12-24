class_name Ant
extends Node2D
## Baseline ant. Owns position + path following only; brains (jobs) drive it via go_to().
## The ants piece upgrades visuals/locomotion but MUST keep this API.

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
## stats are the ant's own (caste + traits). What only holds for a while goes in these factors instead.
var pace := 1.0                 ## speed factor of what it is doing (its brain: fleeing, charging, swimming)
var slow_speed := 1.0           ## speed and dig factors of the threats that have hold of it (ThreatDirector)
var slow_dig := 1.0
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

func _process(delta: float) -> void:
	if not moving:
		return
	if path.is_empty():
		moving = false
		arrived.emit()
		return
	var target := WorldData.cell_to_pos(path[0])
	var to := target - position
	var step: float = speed * stats.speed * pace * slow_speed * delta
	if to.length() <= step:
		position = target
		cell = path[0]
		path.remove_at(0)
	else:
		heading = to.normalized()
		position += heading * step
	queue_redraw()

func _draw() -> void:
	var col := Color("1a1210")
	draw_set_transform(Vector2.ZERO, heading.angle())
	draw_circle(Vector2(-3, 0), 2.2, col)
	draw_circle(Vector2(0.5, 0), 1.4, col)
	draw_circle(Vector2(3, 0), 1.8, col)
	if carrying != "":
		draw_circle(Vector2(5.5, 0), 1.6, Color("e8e2c8"))

## The cell this walk ends on (only while there is one).
func path_end() -> Vector2i:
	return cell if path.is_empty() else path.back()
