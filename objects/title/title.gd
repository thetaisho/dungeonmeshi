extends GMObject


func _ready():
	object_setup()


#--- Object functions
var darkness
var need_dark
var state
static var autostart_used: bool = false #--- testing aid below fires once per launch
static var booted: bool = false
@onready var draw_text: Node2D = $DrawText


func create():
	#--- this room is the dungeon-entrance hub: reached through the crypt door in town, with the door down into
	#--- the dungeon and the rope back up to town. The game boots here but goes straight up to town first.
	var boot_args: PackedStringArray = OS.get_cmdline_user_args()
	if !booted:
		booted = true
		if !("--autostart" in boot_args):
			darkness = 0 #--- read by the screen fade even on the frame this room hands over to town
			need_dark = false
			state = 0
			fade_out = false
			global.title_start = 2
			gml.room_goto.call_deferred("town")
			return

	global.lake = false
	global.cemetary = false

	global.keep_score = true
	darkness = 0
	need_dark = true
	state = 0
	global.scores_start = 0
	fade_out = false

	global.custom_level = false
	global.test_level = ""
	global.prev_custom_level = ""

	gml.view_xview = 320

	global.new_money = false
	global.new_kills = false
	global.new_saves = false
	global.new_time = false

	#--- wall off the old left-hand screen
	gml.instance_create(320, 96, Objects.brick, self)
	gml.instance_create(336, 96, Objects.brick, self)

	var player = gml.instance_create(320+280, 184, Objects.player1, self)
	player.facing = 18
	gml.instance_create(320+280, 188, Objects.flare, self)
	Screen.can_pause = true
	Audio.play_music(global.mus_title, true)

	#--- testing aid: "-- --autostart" (optionally "--level=N") skips the hub and drops straight into a level
	var user_args: PackedStringArray = OS.get_cmdline_user_args()
	if "--autostart" in user_args and !global.game_start and !autostart_used:
		autostart_used = true
		for arg: String in user_args:
			if arg.begins_with("--level="): global.curr_level = int(arg.trim_prefix("--level="))
		global.game_start = true
		if "--town" in user_args:
			global.game_start = false
			global.money = 9000
			gml.room_goto.call_deferred("town")
			return
		if "--cook" in user_args: #--- straight to the kitchen with a stocked pantry
			if "--cook-empty" not in user_args: #--- "--cook-empty": arrive with nothing gathered, to see that notice
				for monster in [&"bat", &"bat", &"snake", &"spider", &"frog"]: Pantry.add_from_monster(monster)
				Pantry.add(Forage.FRUIT)
			Party.members[0]["hp"] = 1
			global.curr_level += 1
			for arg in user_args: #--- "--cook-players=N" adds idle stand-in players, to see the rows for a full party
				if arg.begins_with("--cook-players="):
					for i in range(1, clampi(int(arg.trim_prefix("--cook-players=")), 1, Party.MEMBER_COUNT)):
						var stand_in: HeroInput = HeroInput.new()
						stand_in.is_ai = true
						Party.set_human(i, stand_in)
			gml.room_goto.call_deferred("cooking")
			return
		gml.room_goto.call_deferred("level2" if global.curr_level >= 9 and global.curr_level <= 12 else "level")

func step():
	if (gml.instance_exists("player1")):
		var player1 = gml.get_instance("player1") #---[FLAG] may have to change for multiplayer
		if (player1.position.x <= 320 and gml.view("xview") > 0):
		
			gml.view_xview -= 8
		
		if (player1.position.x > 320 and gml.view("xview") < 320):
		
			gml.view_xview += 8


	if (fade_out):

		if (darkness < 1): darkness += 0.1
		else:
		
			leave_by_rope()


func leave_by_rope() -> void:
	#--- the rope used to lead to the credits and then quit; now it climbs up to the town
	gml.room_goto("town")


func draw():
	if (gml.instance_exists("flare") and need_dark):
		var flare = gml.get_instance("flare")
		var dist = 160 - flare.position.y
		if (dist < 0): dist = 0
		darkness = dist / 160
		if (darkness == 0): need_dark = false

	gml.draw_set_font(global.my_font_small)
	gml.draw_set_color(gml.c_white)
	draw_text.draw_text(320+48, 148, "DUNGEON")
	draw_text.draw_text(320+224, 20, "TOWN")
	gml.draw_set_color(gml.c_yellow)
	draw_text.draw_text(320+8, 228, Party.hero_select_hint(), "hero_select_hint")


func alarm_0():
	state = 1
	alarm_1_countdown.start(100)

func alarm_1():
	state = 2
	alarm_2_countdown.start(70)

func alarm_2():
	state = 3
	gml.instance_create(320+280, -8, Objects.flare, self)
	Audio.play_sound(global.snd_ignite)
	alarm_3_countdown.start(50)

func alarm_3():
	gml.instance_create(320+280, -32, Objects.p_dummy4, self)
	Screen.can_pause = true
	Audio.play_sound(global.mus_title) #--- don't see why the "true" here is needed
