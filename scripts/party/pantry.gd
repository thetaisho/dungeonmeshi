class_name Pantry
extends RefCounted
#--- What the party has gathered on the current floor. Monsters add to it when they are killed, and plants
#--- when their fruit is struck off (Forage); the cooking room empties it at the end of the floor.

#--- which monster gives which ingredient. Monsters that are not listed leave nothing worth eating.
const INGREDIENTS: Dictionary = {
	&"bat": "BAT WING",
	&"snake": "SNAKE MEAT",
	&"spider": "SPIDER LEG",
	&"spider_hang": "SPIDER LEG",
	&"giant_spider": "GIANT SPIDER LEG",
	&"giant_spider_hang": "GIANT SPIDER LEG",
	&"frog": "FROG LEG",
	&"fire_frog": "SPICY FROG LEG",
	&"man_trap": "MAN-EATING PLANT",
	&"piranha": "FISH",
	&"dead_fish": "FISH",
	&"jaws": "BIG FISH",
	&"scarab": "SCARAB",
	&"yeti": "YETI MEAT",
	&"yeti_king": "YETI MEAT",
	&"alien": "MYSTERY MEAT",
	&"monkey": "TREE NUTS",
	&"zombie": "GRAVE MOSS", #--- Senshi won't cook the zombie itself, but the moss growing on it is fair game
}

static var contents: Dictionary = {} #--- ingredient name -> how many
static var newest: String = "" #--- for the HUD pop-up


static func add_from_monster(monster_name: StringName) -> void:
	if !INGREDIENTS.has(monster_name): return
	add(INGREDIENTS[monster_name])


const PIECES_MIN: int = 5 #--- every kill or picked plant gives this many pieces...
const PIECES_MAX: int = 15 #--- ...up to this many; each piece is one note in the cooking song (see cooking.gd)


static func add(ingredient: String, pieces: int = -1) -> void: #--- monster parts and foraged plants (Forage) both land here
	if pieces < 1: pieces = gml.rand(PIECES_MIN, PIECES_MAX)
	contents[ingredient] = contents.get(ingredient, 0) + pieces
	newest = ingredient
	global.message = "GOT " + str(pieces) + " " + ingredient + "!"
	global.message2 = ""
	global.message_timer = 60


static func total() -> int:
	var count: int = 0
	for ingredient in contents: count += contents[ingredient]
	return count


static func main_ingredient() -> String:
	var best: String = ""
	var best_count: int = 0
	for ingredient in contents:
		if contents[ingredient] > best_count:
			best_count = contents[ingredient]
			best = ingredient
	return best


static func clear() -> void:
	contents.clear()
	newest = ""
