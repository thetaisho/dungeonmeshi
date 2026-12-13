extends Node2D

var frame_counter = 0
var paused: bool = false

#--- Perf logging: run the game with "-- --perf-log" to print tick cost and object counts every 5 seconds.
const CustomCollision = preload("res://collision/custom_collision.gd")
var perf_log: bool = "--perf-log" in OS.get_cmdline_user_args()
var perf_usec_total: int = 0
var perf_usec_worst: int = 0
var perf_ticks: int = 0
var perf_sections: Dictionary = {}
var perf_last_mark: int = 0


func perf_mark(section: String) -> void:
	var now: int = Time.get_ticks_usec()
	perf_sections[section] = perf_sections.get(section, 0) + now - perf_last_mark
	perf_last_mark = now


#--- Testing aid: "-- --shot=TICK,PATH" saves a screenshot at that tick (repeatable); "--quit-at=TICK" exits.
var shots: Dictionary = {}
var quit_at: int = -1


func _ready() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--shot="):
			var parts: PackedStringArray = arg.trim_prefix("--shot=").split(",", true, 1)
			if parts.size() == 2: shots[int(parts[0])] = parts[1]
		elif arg.begins_with("--quit-at="):
			quit_at = int(arg.trim_prefix("--quit-at="))


func _physics_process(delta: float) -> void:
	frame_counter += 1
	if shots.has(frame_counter):
		get_viewport().get_texture().get_image().save_png(shots[frame_counter])
	if frame_counter == quit_at:
		get_tree().quit()
	if !perf_log:
		gm_loop()
		return

	var started: int = Time.get_ticks_usec()
	perf_last_mark = started
	gm_loop()
	var spent: int = Time.get_ticks_usec() - started
	perf_usec_total += spent
	perf_usec_worst = max(perf_usec_worst, spent)
	perf_ticks += 1
	if perf_ticks == 150:
		print("[perf] room=%s tick avg=%.2fms worst=%.2fms queries/tick=%d objects=%d nodes=%d orphans=%d" % [
			global.current_room, perf_usec_total / 150.0 / 1000.0, perf_usec_worst / 1000.0,
			CustomCollision.query_count / 150, get_tree().get_node_count_in_group("gm_object"),
			Performance.get_monitor(Performance.OBJECT_NODE_COUNT), Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)])
		var parts: String = ""
		for section in perf_sections: parts += " %s=%.2f" % [section, perf_sections[section] / 150.0 / 1000.0]
		print("[perf]   ms per tick:" + parts)
		print("[perf]   fps=%d max_fps=%d process=%.2fms static=%.1fMB" % [Performance.get_monitor(Performance.TIME_FPS),
			Engine.max_fps, Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
			Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0])
		perf_sections.clear()
		perf_usec_total = 0
		perf_usec_worst = 0
		perf_ticks = 0
		CustomCollision.query_count = 0


func gm_loop(): #---[FLAG] consider running every event in the same order as step
	if !paused:
		get_tree().call_group("draw_sprite", "hide_draw_object")
		get_tree().call_group("draw_text", "hide_labels")
		run_alarms()
		if perf_log: perf_mark("alarms")
		if GameSettings.smooth_motion: View.smooth_scroll_camera_vertically = false
		if gml.changed_scene == false:
			#get_tree().call_group("screen", "begin_step") #--- screen is the only object with this event
			gml.in_step_event = true
			autoloads_step_event()
			all_objects_step_event()
			Party.current = null
			gml.in_step_event = false
		if perf_log: perf_mark("step")
		#get_tree().call_group("gm_object", "force_update_transform")
		get_tree().call_group("collision_with_object", "run_collision_with")
		Party.current = null
		if perf_log: perf_mark("collide")
		#get_tree().call_group("active_gm_object", "run_draw_event")
		get_tree().call_group("animation_end_object", "run_animation_end")
		Party.current = null
		get_tree().call_group("enemy_sight", "run_speed_position_update")
		if not GameSettings.smooth_motion: get_tree().call_group("view", "update_camera_pos")
		get_tree().call_group("screen", "begin_step") #--- moving this here as all code in the script is relating to drawing.
													  #---not doing so can cause issues like global.message passed into draw_text being outdated (since it's updated in run_collision_with)
		if perf_log: perf_mark("misc")
		get_tree().call_group("draw_object", "run_draw_event") #--- putting draw event after updating camera position fixes text jitter issues
		Party.current = null
		if perf_log: perf_mark("draw")
		get_tree().call_group("smooth_motion", "update_sprite_during_tick")
		if perf_log: perf_mark("smooth")
		for object in gml.animation_history_dirty: #--- see sprite_index in gm_object
			if is_instance_valid(object): object.animation_to_frame_per_tick.clear()
		gml.animation_history_dirty.clear()
		var resets: Array = gml.interpolation_resets.duplicate()
		gml.interpolation_resets.clear()
		for object in resets:
			if is_instance_valid(object): object.reset_interpolation()
		#update_collision()


func run_alarms() -> void:
	#--- count down every running alarm, then let each owner fire its finished alarms (in alarm number order)
	if Alarm.running.is_empty(): return
	var owners: Array = []
	for alarm: Alarm in Alarm.running.values():
		alarm.count_down()
		if alarm.ready_to_emit:
			if !owners.has(alarm.parent): owners.append(alarm.parent)
		elif alarm.frames_to_count_down == -1:
			Alarm.running.erase(alarm.get_instance_id())
	for alarm_owner in owners:
		if is_instance_valid(alarm_owner): alarm_owner.run_alarm_events()
	Party.current = null


func all_objects_step_event():
	var members = gml.instances_by_group.get(&"step_object")
	if members == null: return
	var step_objects: Array = members.values()
	for object in step_objects:
		if gml.changed_scene == false:
			Party.current = object
			object.step()
			object.custom_collision.update_object_collision(object)

	#--- have to check if objects were added during the step events of other objects, and then run step events for those objects
	#--- (the registry keeps creation order, so anything new sits at the end)
	var step_objects_count: int = step_objects.size()
	if members.size() > step_objects_count:
		var updated_step_objects: Array = members.values()
		for i: int in range(step_objects_count, updated_step_objects.size()):
			var object: GMObject = updated_step_objects[i]
			Party.current = object
			object.step()
			object.custom_collision.update_object_collision(object)


func autoloads_step_event():
	if gml.changed_scene == false:
		get_tree().call_group("gamepad", "step")
		Party.step()
		get_tree().call_group("globals", "step")
		get_tree().call_group("screen", "step")
		get_tree().call_group("music", "step")


func reset_surfaces():
	gml.surfaces_to_draw["screen"] = false
	gml.surfaces_to_draw["p_surf"] = false
	gml.surfaces_to_draw["dark_surf"] = false


func update_collision() -> void:
	var objects = get_tree().get_nodes_in_group("gm_object")
	for object: GMObject in objects:
		object.custom_collision.update_object_collision(object)
