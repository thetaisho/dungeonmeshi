extends Ladder


func _ready():
	object_setup()


#--- Object functions


func create():
	super()
	Forage.sprout(self, Forage.BERRIES, Forage.BERRY_CHANCE) #--- some stretches of vine carry berries
