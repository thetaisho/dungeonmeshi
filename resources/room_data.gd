class_name RoomData
extends RefCounted
#--- Room lookups go through here. Most rooms come from the big converted database (resources/rooms.gd); rooms
#--- added since are described below as "an existing room's shell with a different list of objects", so that
#--- generated file never needs editing by hand.

#--- new room -> the database room it borrows its size, view and background from, and its own objects
const EXTRA_ROOMS: Dictionary = {
	"cooking": {"shell": "transition1", "objects": [["cooking", 0, 0]]},
	"town": {"shell": "title", "objects": [["town", 0, 0]], "background": ""},
}

static var built: Dictionary = {}


static func has_room(room_name: String) -> bool:
	return EXTRA_ROOMS.has(room_name) or Rooms.room_database.has(room_name)


static func get_room(room_name: String) -> Dictionary:
	if !EXTRA_ROOMS.has(room_name): return Rooms.room_database[room_name]
	if built.has(room_name): return built[room_name]
	var extra: Dictionary = EXTRA_ROOMS[room_name]
	var room: Dictionary = Rooms.room_database[extra["shell"]].duplicate(true)
	var instances: Array = []
	for entry in extra["objects"]:
		instances.append({"creation_code": null, "locked": "false", "object": entry[0],
			"position": {"x": str(entry[1]), "y": str(entry[2])}})
	room["room"]["instances"]["instance"] = instances
	if extra.has("background"):
		room["room"]["backgrounds"]["background_def"][0]["background_image"] = extra["background"]
	room["room"]["tiles"] = extra.get("tiles", null) #--- the shell's decoration tiles are not wanted
	built[room_name] = room
	return room
