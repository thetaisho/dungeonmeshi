class_name HeroClasses
extends RefCounted
#--- The four party members. Everything that makes one hero play differently from another lives in this table.
#--- "tint" colours the shared placeholder sprite set; to give a hero real art, add an "anims" table here that
#--- maps the standard animation names (stand_left, run_left, attack_left...) to that hero's own sprites.

const ORDER: Array[StringName] = [&"laios", &"senshi", &"chilchuck", &"marcille"]

const CLASSES: Dictionary = {
	&"laios": {
		"name": "LAIOS",
		"max_hp": 4,
		"tint": Color(0.80, 0.84, 0.95), #--- steel
		"walk_speed": 3.0, "run_speed": 6.0,
		"attack": "sword",
	},
	&"senshi": {
		"name": "SENSHI",
		"max_hp": 6,
		"tint": Color(0.95, 0.66, 0.38), #--- copper
		"walk_speed": 2.5, "run_speed": 5.0,
		"attack": "axe",
	},
	&"chilchuck": {
		"name": "CHILCHUCK",
		"max_hp": 3,
		"tint": Color(0.62, 0.92, 0.60), #--- green
		"walk_speed": 4.0, "run_speed": 7.5,
		"attack": "dagger",
	},
	&"marcille": {
		"name": "MARCILLE",
		"max_hp": 3,
		"tint": Color(0.98, 0.90, 0.50), #--- gold
		"walk_speed": 3.0, "run_speed": 6.0,
		"attack": "fireball",
	},
}
