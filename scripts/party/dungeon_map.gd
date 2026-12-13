class_name DungeonMap
extends RefCounted
#--- Where the party is on the dungeon map shown on the pause screen, and what each stretch of the dungeon is called.
#--- The map art is by Kaio Forte (see the credits); positions are fractions of the picture, measured from the top-left.

const MAP_TEXTURE: String = "res://resources/map/dungeon_map.png"
const MARKER_TEXTURE: String = "res://resources/map/marker.png" #--- swap this file for a different "you are here" face

const TOWN: Vector2 = Vector2(0.50, 0.045) #--- the village on the surface
const ENTRANCE: Vector2 = Vector2(0.50, 0.095)

#--- one point per dungeon level, following the picture from top to bottom
const LEVEL_POINTS: Array[Vector2] = [
	Vector2(0.30, 0.135), Vector2(0.42, 0.140), Vector2(0.56, 0.145), Vector2(0.68, 0.140), #--- 1-4: the catacombs under the village
	Vector2(0.50, 0.215), Vector2(0.42, 0.250), Vector2(0.56, 0.280), Vector2(0.50, 0.320), #--- 5-8: the great tree
	Vector2(0.50, 0.400), Vector2(0.40, 0.500), Vector2(0.58, 0.560), Vector2(0.48, 0.645), #--- 9-12: the castle on the lake
	Vector2(0.20, 0.830), Vector2(0.75, 0.840), Vector2(0.38, 0.880), #--- 13-15: the lower town
	Vector2(0.50, 0.870), #--- 16: the winged creature at the bottom
]

const AREAS: Array[Dictionary] = [
	{"first": 1, "last": 4, "name": "THE CATACOMBS"},
	{"first": 5, "last": 8, "name": "THE GREAT TREE"},
	{"first": 9, "last": 12, "name": "THE CASTLE ON THE LAKE"},
	{"first": 13, "last": 15, "name": "THE LOWER TOWN"},
	{"first": 16, "last": 16, "name": "THE BOTTOM OF THE DUNGEON"},
]


static func area_name(level: int) -> String:
	for area in AREAS:
		if level >= area["first"] and level <= area["last"]: return area["name"]
	return "THE DUNGEON"


static func floor_title(level: int) -> String: #--- e.g. "THE GREAT TREE - FLOOR 2"
	for area in AREAS:
		if level >= area["first"] and level <= area["last"]:
			if area["first"] == area["last"]: return area["name"]
			return area["name"] + " - FLOOR " + str(level - area["first"] + 1)
	return "LEVEL " + str(level)


static func point_for(room_name: String, level: int, depth_in_level: float) -> Vector2:
	#--- depth_in_level: 0 at the top of the current level, 1 at the bottom
	if room_name == "town": return TOWN
	if room_name == "title": return ENTRANCE
	var index: int = clamp(level, 1, LEVEL_POINTS.size()) - 1
	var here: Vector2 = LEVEL_POINTS[index]
	if room_name == "cooking": #--- camped between the floor just cleared and the next one
		return LEVEL_POINTS[max(index - 1, 0)].lerp(here, 0.5)
	var next: Vector2 = LEVEL_POINTS[min(index + 1, LEVEL_POINTS.size() - 1)]
	return here.lerp(next, clamp(depth_in_level, 0.0, 1.0) * 0.8)
