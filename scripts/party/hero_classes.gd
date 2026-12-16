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
		"swing_reach": 16.0, "swing_damage": 1, "swing_recover": 0,
		"starts_with": "machete", #--- a machete in hand in place of the plain swing; drop it to swing bare
	},
	&"senshi": {
		"name": "SENSHI",
		"max_hp": 6,
		"tint": Color(0.95, 0.66, 0.38), #--- copper
		"walk_speed": 2.5, "run_speed": 5.0,
		"attack": "axe", #--- a wide overhead arc: hits in front and above, harder but slower
		"swing_reach": 16.0, "swing_damage": 2, "swing_recover": 12,
		"starts_with": "mattock", #--- a pickaxe in hand: attack digs; drop it to swing the axe
	},
	&"chilchuck": {
		"name": "CHILCHUCK",
		"max_hp": 2, #--- the frailest of the four, paid for by the spring shoes and the key
		"tint": Color(0.62, 0.92, 0.60), #--- green
		"walk_speed": 4.0, "run_speed": 7.5,
		"attack": "dagger", #--- shortest reach in the party, quickest to swing again
		"swing_reach": 8.0, "swing_damage": 1, "swing_recover": 0,
		"starts_with": "bow", "quiver": 12,
		"spring_shoes": true, #--- jumps higher, as if wearing spring shoes
		"carries_key": true, #--- a key on his belt each level: the first locked chest he touches opens
	},
	&"marcille": {
		"name": "MARCILLE",
		"max_hp": 3,
		"tint": Color(0.98, 0.90, 0.50), #--- gold
		"walk_speed": 3.0, "run_speed": 6.0,
		"attack": "staff", #--- a short poke; her real weapon is the party's bombs, which stick when she throws them
		"swing_reach": 8.0, "swing_damage": 1, "swing_recover": 6,
		"sticky_bombs": true,
	},
}
