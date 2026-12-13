extends GMObject
#--- The town above the dungeon. The party walks along one street; each building sells a permanent upgrade
#--- paid for with the gold brought back from runs. The stairwell at the far end leads back down to the
#--- dungeon entrance.
#---
#--- Stand in front of a door to see what it sells, press UP to buy.

const FONT_THEME: Theme = preload("res://scenes/font.tres")
const STREET_Y: int = 192 #--- top of the ground
const ROOM_WIDTH: int = 640
const SHOP_ORDER: Array[StringName] = [&"smithy", &"fletcher", &"magic", &"outfitter", &"kitchen"]
const SHOP_COLOURS: Array[Color] = [Color(0.62, 0.35, 0.3), Color(0.42, 0.55, 0.34), Color(0.45, 0.4, 0.66),
	Color(0.66, 0.52, 0.3), Color(0.35, 0.52, 0.6)]
const FIRST_SHOP_X: int = 96
const SHOP_SPACING: int = 88
const SHOP_WIDTH: int = 56
const EXIT_X: int = 568 #--- left edge of the stairwell down to the dungeon

var doors: Array = [] #--- {x: door centre, id: upgrade id or &"exit"}
var info_title: Label
var info_detail: Label
var gold_label: Label


func _ready():
	object_setup()


func create():
	global.message = ""
	global.message2 = ""
	global.message_timer = 0
	Screen.can_pause = true
	Party.reset_run() #--- everyone is rested in town
	build_street()
	build_scenery()
	build_panel()
	var player: GMObject = gml.instance_create(40, STREET_Y - 8, Objects.player1, self)
	player.facing = 19
	Audio.play_music(global.mus_title, true)


func build_street() -> void:
	for x in range(0, ROOM_WIDTH, 16):
		for y in range(STREET_Y, 240, 16):
			plain_brick(x, y)
	for y in range(-32, STREET_Y, 16): #--- the ends of the street
		plain_brick(0, y)
		plain_brick(ROOM_WIDTH - 16, y)


func plain_brick(x: int, y: int) -> void:
	var brick: GMObject = gml.instance_create(x, y, Objects.brick, self)
	brick.sprite_index = "brick" #--- no gold seams under the town
	brick.invincible = true


func make_rect(at: Vector2, size: Vector2, colour: Color, parent: Node) -> ColorRect:
	var rect: ColorRect = ColorRect.new()
	rect.position = at
	rect.size = size
	rect.color = colour
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(rect)
	return rect


func make_label(text: String, at: Vector2, parent: Node, colour: Color = Color.WHITE, small: bool = true) -> Label:
	var label: Label = Label.new()
	label.theme = FONT_THEME
	label.theme_type_variation = &"LabelSmall" if small else &"LabelMain"
	label.text = text
	label.position = at
	label.modulate = colour
	parent.add_child(label)
	return label


func build_scenery() -> void:
	#--- everything here is drawn behind the heroes, in room coordinates
	var scenery: Node2D = Node2D.new()
	scenery.z_index = -50
	add_child(scenery)
	make_rect(Vector2(-200, -200), Vector2(ROOM_WIDTH + 400, 200 + STREET_Y), Color(0.45, 0.66, 0.86), scenery) #--- sky
	make_rect(Vector2(-200, STREET_Y - 40), Vector2(ROOM_WIDTH + 400, 40), Color(0.5, 0.7, 0.5), scenery) #--- far hills
	for i in 4: make_rect(Vector2(60 + i * 170, 30 + (i % 2) * 18), Vector2(44, 10), Color(1, 1, 1, 0.8), scenery) #--- clouds

	for i in SHOP_ORDER.size():
		var id: StringName = SHOP_ORDER[i]
		var left: float = FIRST_SHOP_X + i * SHOP_SPACING
		var wall: Color = SHOP_COLOURS[i]
		make_rect(Vector2(left, STREET_Y - 56), Vector2(SHOP_WIDTH, 56), wall, scenery)
		make_rect(Vector2(left - 4, STREET_Y - 66), Vector2(SHOP_WIDTH + 8, 12), wall.darkened(0.4), scenery) #--- roof
		make_rect(Vector2(left + 8, STREET_Y - 46), Vector2(12, 12), Color(0.95, 0.9, 0.6), scenery) #--- window
		make_rect(Vector2(left + SHOP_WIDTH - 22, STREET_Y - 24), Vector2(14, 24), wall.darkened(0.6), scenery) #--- door
		make_label(Party.UPGRADES[id]["sign"], Vector2(left + 8, STREET_Y - 78), scenery)
		doors.append({"x": left + SHOP_WIDTH - 15, "id": id})

	#--- the stairwell down to the dungeon
	make_rect(Vector2(EXIT_X - 6, STREET_Y - 40), Vector2(44, 40), Color(0.4, 0.38, 0.36), scenery)
	make_rect(Vector2(EXIT_X, STREET_Y - 32), Vector2(32, 32), Color(0.08, 0.06, 0.08), scenery)
	make_label("DUNGEON", Vector2(EXIT_X - 12, STREET_Y - 52), scenery, Color(1, 0.9, 0.5))
	doors.append({"x": EXIT_X + 16, "id": &"exit"})


func build_panel() -> void:
	var layer: CanvasLayer = CanvasLayer.new()
	add_child(layer)
	var panel: Control = Control.new()
	panel.position.x = (get_viewport().get_visible_rect().size.x - 320) / 2
	layer.add_child(panel)
	make_label("TOWN", Vector2(8, 28), panel, Color(1, 0.9, 0.5), false)
	gold_label = make_label("", Vector2(200, 30), panel, Color(1, 0.9, 0.5))
	info_title = make_label("", Vector2(8, 212), panel)
	info_detail = make_label("", Vector2(8, 224), panel, Color(1, 0.9, 0.5))


func door_near(hero: GMObject) -> Dictionary:
	for door in doors:
		if abs(hero.position.x - door["x"]) <= 10: return door
	return {}


func step():
	gold_label.text = "GOLD " + str(global.money)
	info_title.text = "WALK TO A DOOR. THE DUNGEON IS TO THE RIGHT."
	info_detail.text = Party.hero_select_hint()
	for member in Party.members:
		if !member["human"]: continue
		var hero = Party.heroes[member["index"]]
		if !is_instance_valid(hero): continue
		var door: Dictionary = door_near(hero)
		if door.is_empty(): continue
		var pressed: bool = member["input"].check_up_pressed()
		if door["id"] == &"exit":
			info_title.text = "THE WAY DOWN TO THE DUNGEON"
			info_detail.text = "PRESS UP TO GO"
			if pressed:
				global.title_start = 2
				gml.room_goto("title")
				return
			continue
		show_shop(door["id"])
		if pressed:
			if Party.buy_upgrade(door["id"]): Audio.play_sound(global.snd_coin)
			else: Audio.play_sound(global.snd_thud)
			show_shop(door["id"])


func show_shop(id: StringName) -> void:
	var shop: Dictionary = Party.UPGRADES[id]
	var level: int = Party.upgrades[id]
	info_title.text = shop["name"] + ": " + shop["effect"] + "  (" + str(level) + "/" + str(shop["max_level"]) + ")"
	if level >= shop["max_level"]: info_detail.text = "NOTHING MORE TO BUY HERE"
	elif global.money < Party.upgrade_price(id): info_detail.text = "COSTS " + str(Party.upgrade_price(id)) + " GOLD - NOT ENOUGH"
	else: info_detail.text = "PRESS UP TO BUY FOR " + str(Party.upgrade_price(id)) + " GOLD"
