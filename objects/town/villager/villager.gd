extends DrawnSprite
#--- A townsperson strolling up and down the street, or keeping a stall (keeper: stands still behind the counter).
#--- Pure scenery: no collisions, no health, nothing to pick up.
#--- Placeholder look: the old game's townsfolk sprites in a random colour, until real villager art exists.

const LOOKS: Array[Dictionary] = [
	{"stand": "stand_left", "walk": "run_left"},
	{"stand": "damsel_left", "walk": "damsel_run_l"},
]
const COLOURS: Array[Color] = [Color(0.95, 0.8, 0.7), Color(0.75, 0.85, 1.0), Color(0.85, 1.0, 0.8),
	Color(1.0, 0.85, 0.95), Color(0.9, 0.9, 0.75), Color(0.8, 0.75, 0.95)]

var look: Dictionary
var walk_speed: float = 0.7
var min_x: float = 24.0
var max_x: float = 600.0
var pause_ticks: int = 0
var heading: int = 1 #--- -1 left, 1 right
var keeper: bool = false


func _ready():
	object_setup()


func create():
	super()
	look = LOOKS[randi() % LOOKS.size()]
	walk_speed = randf_range(0.45, 0.9)
	heading = -1 if randi() % 2 == 0 else 1
	animated_sprite_node.self_modulate = COLOURS[randi() % COLOURS.size()]
	pause_ticks = randi_range(0, 60)
	set_standing()


func set_standing() -> void:
	sprite_index = look["stand"]
	image_speed = 0


func step():
	if keeper: return
	if pause_ticks > 0:
		pause_ticks -= 1
		if pause_ticks == 0:
			if randi() % 3 == 0: heading = -heading #--- sometimes turn round after a rest
		return

	if sprite_index != look["walk"]:
		sprite_index = look["walk"]
	image_speed = walk_speed * 0.5
	position.x += heading * walk_speed
	if position.x <= min_x:
		position.x = min_x
		heading = 1
	elif position.x >= max_x:
		position.x = max_x
		heading = -1
	animated_sprite_node.flip_h = heading > 0 #--- the sprites face left

	if randi() % 240 == 0: #--- stop now and then to look at the shops
		pause_ticks = randi_range(40, 140)
		set_standing()
