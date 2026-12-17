extends DrawnSprite
class_name Whip


func _ready():
	object_setup()


#--- Object functions
var reach: float = 16.0 #--- how far from the hero this hitbox sits (set per class)
var lift: float = 0.0 #--- vertical offset, used for the axe's overhead arc


func create():
	super()
	type = "whip"
	damage = 1
	puncture = false

func step():
	var player1 = gml.get_instance("player1") #---[FLAG] may need to change this for multiplayer
	
	if (not gml.instance_exists("player1")):

			gml.instance_destroy(self)
			
	elif (sprite_index == "whip_right"):

		position.x = player1.position.x+reach
		position.y = player1.position.y + lift

	elif (sprite_index == "whip_left"):

		position.x = player1.position.x-reach
		position.y = player1.position.y + lift

	if !is_queued_for_deletion(): Forage.harvest_in(self) #--- knock loose any fruit or berries it touches
