class_name EconToast
extends Node
## The economy's messages ("Needs Mandibles II", "Mandibles I unlocked!"), spoken on the game's one
## message line (MsgLine).

## kind: "lock", "check", "up", "info", or a resource id (draws its icon).
func show_toast(text: String, kind := "info", col := Color("f2c544"), hold := 2.0, urgent := false) -> void:
	MsgLine.say(text, MsgLine.HIGH if urgent else MsgLine.NORMAL, hold, col, kind)

## Drop queued/visible messages that start with `prefix` (e.g. stale "Needs Mandibles I").
func dismiss_prefix(prefix: String) -> void:
	MsgLine.clear(prefix)
