extends RefCounted
#--- Spatial-hash collision. One instance lives on every GMObject (holding that object's last rect and occupied
#--- cells) and the grid itself is shared through the static cell_to_objects.
#--- This is the hottest code in the game: keep it free of per-call allocations.

static var cell_to_objects: Dictionary
static var cell_size: int = 32 # double the size of most common object size
static var query_count: int = 0 #--- read and reset by the debug overlay
var prior_occupied_cells: PackedVector2Array
var rect: Rect2
var last_position: Vector2 = Vector2.INF
var last_animation: StringName
var last_frame: int = -1

const RECT_EXCEPTIONS: Dictionary = {&"arrow_trap_test": true, &"lake": true, &"arrow": true, &"spears_left": true, &"spikes": true}


func get_hash(position: Vector2) -> Vector2:
	return Vector2(floor(float(position.x)/float(cell_size)), floor(float(position.y)/float(cell_size)))


func get_object_grid_cells(object: GMObject) -> PackedVector2Array:
	return get_grid_cells_from_rect(get_object_rect(object))


func get_grid_cells_from_rect(rect: Rect2) -> PackedVector2Array:
	var grid_cells: PackedVector2Array
	var min_x: int = floori(rect.position.x / cell_size)
	var min_y: int = floori(rect.position.y / cell_size)
	var max_x: int = floori(rect.end.x / cell_size)
	var max_y: int = floori(rect.end.y / cell_size)
	for i in range(min_x, max_x+1):
		for j in range(min_y, max_y+1):
			grid_cells.append(Vector2(i, j))
	return grid_cells


func get_object_rect(object: GMObject, get_base_rect: bool = false) -> Rect2:
	var sprite_node = object.animated_sprite_node
	var default_animation: StringName = sprite_node.animation
	if default_animation == &"":
		default_animation = sprite_node.default_animation
	if Sprites.sprite_database.has(default_animation):
		var sprite_info: SpriteInfo = object.get_sprite_info_resource(default_animation)
		var origin = sprite_info.origin
		var pos: Vector2 = object.position - origin #--- was using collision_shape's global position, but can't rely on this for things that spawn in instantly (like explosion)
		var returned_rect: Rect2 = sprite_info.containing_boxes[sprite_node.frame]
		returned_rect.position += pos
		if RECT_EXCEPTIONS.has(object.object_name):
			returned_rect = get_object_rect_exception(object, returned_rect)
		rect = returned_rect
		if get_base_rect: returned_rect.position = -origin
		return returned_rect
	return Rect2(0, 0, 0, 0)


func get_object_rect_exception(object: GMObject, object_rect: Rect2) -> Rect2:
	var object_name = object.object_name
	if object_name == "arrow_trap_test": #--- making an exception for arrow_trap_test due to how its image_xscale value affects its collision size
		var alt_pos = object.position
		var alt_size = Vector2(16 * object.image_xscale, 16)
		object_rect = Rect2(alt_pos, alt_size)
	elif object_name == "lake":
		var alt_size = object.size
		object_rect = Rect2(object.position, alt_size)
	elif object_name == "arrow": #--- quick fix until collision system is updated
		var alt_pos = object.position + Vector2(0, 3)
		var alt_size = Vector2(8, 5)
		object_rect = Rect2(alt_pos, alt_size)
	elif object_name == "spears_left": #--- quick fix until collision system is updated
		var alt_pos = object.position + Vector2(7, 0)
		var alt_size = Vector2(9, 15)
		object_rect = Rect2(alt_pos, alt_size)
	elif object_name == "spikes": #--- quick fix until collision system is updated
		var alt_pos = object.position + Vector2(0, 3)
		var alt_size = Vector2(16, 13)
		object_rect = Rect2(alt_pos, alt_size)
	return object_rect


#--- only used by the debug grid drawer now; queries walk the cells directly
func find_objects_in_grid_cells(cells: PackedVector2Array) -> Array[GMObject]:
	var all_objects: Array[GMObject]
	for cell: Vector2 in cells:
		if cell_to_objects.has(cell):
			var cell_objects: Dictionary = cell_to_objects[cell]
			for key in cell_objects:
				var object: GMObject = cell_objects[key]
				if is_instance_valid(object) and not all_objects.has(object):
					all_objects.append(object)
	return all_objects


func check_rect_collision(checking_rect: Rect2, checked_rect: Rect2) -> bool:
	return checking_rect.intersects(checked_rect)


func update_object_collision(object: GMObject, first_time: bool = false) -> void:
	if object.is_queued_for_deletion():
		return
	#--- nothing to do for an object that has not moved or changed frame since the last update
	var sprite_node = object.animated_sprite_node
	if !first_time and object.position == last_position and sprite_node.frame == last_frame and sprite_node.animation == last_animation \
			and !RECT_EXCEPTIONS.has(object.object_name):
		return
	last_position = object.position
	last_frame = sprite_node.frame
	last_animation = sprite_node.animation
	var cells: PackedVector2Array = get_object_grid_cells(object)
	if cells != prior_occupied_cells:
		if !first_time: remove_object_from_cells(object, prior_occupied_cells)
		set_object_to_cells(object, cells)
		prior_occupied_cells = cells


func set_object_to_cells(object: GMObject, cells: PackedVector2Array) -> void:
	var key: int = object.get_instance_id()
	for cell: Vector2 in cells:
		if !cell_to_objects.has(cell):
			cell_to_objects[cell] = {}
		cell_to_objects[cell][key] = object


func remove_object_from_cells(object: GMObject, cells: PackedVector2Array) -> void:
	var key: int = object.get_instance_id()
	for cell: Vector2 in cells:
		if cell_to_objects.has(cell):
			cell_to_objects[cell].erase(key)


func group_collision_query(checking_rect: Rect2, group: StringName, calling_object: GMObject = null, notme: bool = false, all_candidates: bool = false):
	query_count += 1
	var matched_objects: Array[GMObject]
	var min_x: int = floori(checking_rect.position.x / cell_size)
	var min_y: int = floori(checking_rect.position.y / cell_size)
	var max_x: int = floori(checking_rect.end.x / cell_size)
	var max_y: int = floori(checking_rect.end.y / cell_size)
	if notme and calling_object == null:
		push_error("notme was called but no comparison object was passed in")
	for i in range(min_x, max_x+1):
		for j in range(min_y, max_y+1):
			var cell_objects = cell_to_objects.get(Vector2(i, j))
			if cell_objects == null: continue
			for key in cell_objects:
				var object: GMObject = cell_objects[key]
				if !is_instance_valid(object): continue
				if !object.is_in_group(group): continue
				if !checking_rect.intersects(object.custom_collision.rect): continue
				if notme and calling_object == object: continue
				if !all_candidates: return object
				if !matched_objects.has(object): matched_objects.append(object)
	if all_candidates: return matched_objects
	return null


func check_notme(calling_object: GMObject, comparison_object: GMObject, notme: bool) -> bool:
	if notme == false:
		return false
	if calling_object == comparison_object:
		return true
	
	if notme and calling_object == null:
		push_error("notme was called but no comparison object was passed in")
		
	return false
