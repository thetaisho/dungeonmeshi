class_name Forage
extends RefCounted
#--- Food that grows in the dungeon. Some living tree leaves carry fruit and some vines carry berries; a hero's
#--- swing (any class: the whip hitbox, the machete slash, Senshi's pickaxe) knocks it loose and it goes straight
#--- into the Pantry. A plant that has been picked shows nothing more. Dead (cemetery) leaves never fruit.

const FRUIT: String = "TREE FRUIT"
const BERRIES: String = "VINE BERRIES"
const FRUIT_COLOUR: Color = Color(0.93, 0.36, 0.24)
const BERRY_COLOUR: Color = Color(0.58, 0.3, 0.72)
const FRUIT_CHANCE: int = 2 #--- 1 in this many living leaves
const BERRY_CHANCE: int = 6 #--- 1 in this many vine tiles
const PLANT_GROUPS: Array[StringName] = [&"leaves", &"vine"]
const REACH: float = 6.0 #--- the swing's hitbox is grown by this much, so fruit just above or below it still counts

const META: StringName = &"forage" #--- set on a plant that still carries food: the ingredient's name


#--- called from the plant's create(): maybe give it something to pick
static func sprout(plant: GMObject, ingredient: String, chance: int) -> void:
	if gml.rand(1, chance) != 1: return
	plant.set_meta(META, ingredient)
	var marker: Marker = Marker.new()
	marker.name = "ForageMarker"
	marker.colour = FRUIT_COLOUR if ingredient == FRUIT else BERRY_COLOUR
	marker.berries = ingredient == BERRIES
	plant.add_child(marker)


#--- called from a swing's step(): pick everything it touches
static func harvest_in(swing: GMObject) -> void:
	if !InLevel.is_level(): return
	var rect: Rect2 = swing.custom_collision.get_object_rect(swing)
	if rect.size == Vector2.ZERO: return
	rect = rect.grow(REACH)
	for group in PLANT_GROUPS:
		for plant in gml.custom_collision.group_collision_query(rect, group, null, false, true):
			if is_instance_valid(plant) and plant.has_meta(META): pick(plant)


static func pick(plant: GMObject) -> void:
	var ingredient: String = plant.get_meta(META)
	plant.remove_meta(META)
	var marker: Node = plant.get_node_or_null("ForageMarker")
	if marker != null: marker.queue_free()
	gml.instance_create(plant.position.x + 8, plant.position.y + 10, Objects.leaf, plant) #--- a leaf flutters down where it hung
	Audio.play_sound(global.snd_pickup)
	Pantry.add(ingredient)


#--- a few pixels of fruit (two hanging from the bottom of the leaves) or berries (a cluster on the vine)
class Marker extends Node2D:
	var colour: Color = FRUIT_COLOUR
	var berries: bool = false

	func _ready() -> void:
		z_index = 1

	func _draw() -> void:
		var spots: Array = [Vector2(6, 10), Vector2(11, 11), Vector2(8, 13)] if berries else [Vector2(3, 11), Vector2(10, 12)]
		var size: float = 3.0 if berries else 4.0
		for spot in spots:
			draw_rect(Rect2(spot - Vector2(0.5, 0.5), Vector2(size + 1, size + 1)), colour.darkened(0.55))
			draw_rect(Rect2(spot, Vector2(size, size)), colour)
			draw_rect(Rect2(spot + Vector2(0.5, 0.5), Vector2(1, 1)), colour.lightened(0.5))
		if !berries:
			for spot in spots: draw_line(spot + Vector2(size / 2, 0), spot + Vector2(size / 2, -3), Color(0.3, 0.45, 0.18)) #--- stalks
