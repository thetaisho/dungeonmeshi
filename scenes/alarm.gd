class_name Alarm
extends Node

var frames_to_count_down = -1
var started = false
signal timeout
var ready_to_emit
@onready var parent = get_parent()


#--- alarms that are currently counting, in the order they were started. gm_loop only visits these.
static var running: Dictionary = {}


func count_down() -> void:
	if frames_to_count_down != -1:
		frames_to_count_down -= 1
	
	if frames_to_count_down == 0:
		ready_to_emit = true


func start(frames: int) -> void:
	frames_to_count_down = frames
	started = true
	running[get_instance_id()] = self


func _exit_tree() -> void:
	running.erase(get_instance_id())


func is_stopped() -> bool:
	if frames_to_count_down == -1:
		return true
	else:
		return false
