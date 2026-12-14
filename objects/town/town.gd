extends GMObject
#--- The town above the dungeon, where every run starts and ends. The whole scene is one painted backdrop: a market
#--- arcade high above the rooftops, under the city wall. The party walks along the arcade's ledge, inside the
#--- arcade: the painted pillars are copied onto a layer in front of everyone, so people pass behind them. Four of its
#--- arches and one round the corner on the shaded side hold the upgrade stalls, and the other two on that side sell
#--- ropes and bombs outright; the low dark doorway in the fifth arch is the crypt door down to the dungeon entrance.
#--- Townsfolk keep the stalls and wander the ledge.
#---
#--- Scale: the painting is laid into the world at ART_SCALE, so a 16-pixel hero stands as tall as the people the
#--- painter put in its arches. The camera then pulls back until the painting fills the screen, so everyone looks
#--- tiny. While in town the window draws at its full resolution (canvas_items stretch) so the painting keeps its
#--- detail, and the prompts sit on a screen layer at full size.
#---
#--- Stand in front of a stall to see what it sells, press UP to buy. Enter the crypt door to go down.

const FONT_THEME: Theme = preload("res://scenes/font.tres")
const BACKDROP: Texture2D = preload("res://backgrounds/town_market.png")
const ART_SCALE: float = 0.4 #--- world units per backdrop pixel
const FLOOR_ART_Y: float = 657.0 #--- the top of the arcade ledge, in backdrop pixels
const LEDGE_ART: Vector2 = Vector2(452, 1150) #--- where the ledge starts and ends, left to right
#--- the stall arches by their inner edges and crown, in backdrop pixels; the kitchen is on the shaded side face
const STALLS: Array[Dictionary] = [
	{"id": &"smithy", "left": 504.0, "right": 555.0, "top": 564.0, "shaded": false},
	{"id": &"fletcher", "left": 574.5, "right": 629.5, "top": 563.0, "shaded": false},
	{"id": &"magic", "left": 649.0, "right": 703.0, "top": 562.0, "shaded": false},
	{"id": &"outfitter", "left": 724.0, "right": 780.0, "top": 561.0, "shaded": false},
	{"id": &"kitchen", "left": 927.5, "right": 971.0, "top": 559.0, "shaded": true},
	{"id": &"ropes", "left": 997.5, "right": 1041.0, "top": 562.0, "shaded": true},
	{"id": &"bombs", "left": 1065.0, "right": 1106.0, "top": 565.0, "shaded": true},
]
const CRYPT_ART: Rect2 = Rect2(834.5, 597.5, 22.5, 55.0) #--- the low doorway in the fifth arch
const CRYPT_ARCH: Dictionary = {"left": 802.0, "right": 857.0, "top": 560.0} #--- the fifth arch itself
const FACADE_ART: Rect2i = Rect2i(440, 500, 720, 160) #--- the arcade front, from the roof line to below the ledge
const PILLAR_Z: int = 3000 #--- in front of every character
const SPAWN_ART_X: float = 792.0
const WANDERER_COUNT: int = 3
const BACKDROP_Z: int = -4095
const STALL_BACK_Z: int = -4000 #--- shelves and wall goods inside the arch
const KEEPER_Z: int = -3000 #--- stall keepers, behind their counters
const STALL_FRONT_Z: int = -2000 #--- counters and awnings; wandering townsfolk and heroes draw in front

#--- the painting's palette
const SHADOW: Color = Color(0.19, 0.25, 0.30) #--- the blue-grey inside the arches
const WOOD: Color = Color(0.55, 0.36, 0.24)
const WOOD_LIGHT: Color = Color(0.72, 0.52, 0.34)
const WOOD_DARK: Color = Color(0.35, 0.23, 0.16)
const CREAM: Color = Color(0.92, 0.87, 0.75)
const STEEL: Color = Color(0.76, 0.79, 0.82)
const STEEL_DARK: Color = Color(0.46, 0.49, 0.54)
const LEATHER: Color = Color(0.52, 0.35, 0.23)
const STALL_COLOURS: Dictionary = {&"smithy": Color(0.70, 0.34, 0.26), &"fletcher": Color(0.44, 0.56, 0.37),
	&"magic": Color(0.48, 0.37, 0.60), &"outfitter": Color(0.80, 0.61, 0.30), &"kitchen": Color(0.36, 0.52, 0.64),
	&"ropes": Color(0.30, 0.55, 0.50), &"bombs": Color(0.88, 0.48, 0.20)}
const ROPE: Color = Color(0.78, 0.66, 0.45)
const BOMB: Color = Color(0.2, 0.2, 0.24)
const HIGHLIGHT: Color = Color(1.2, 1.15, 1.05) #--- a stall someone is standing at brightens a little

var floor_y: int
var crypt_x: float
var stalls: Array[Dictionary] = [] #--- per stall: id, x (world centre), reach, layers, prompt
var crypt_prompt: Dictionary
var info_title: Label
var info_detail: Label
var gold_label: Label
var previous_scale_mode: Window.ContentScaleMode = Window.CONTENT_SCALE_MODE_VIEWPORT
var pen: Node2D #--- where the drawing helpers put their shapes
var pen_shade: float = 0.0 #--- how far the drawing helpers pull colours into the arch shadow


func _ready():
	object_setup()


func create():
	global.message = ""
	global.message2 = ""
	global.message_timer = 0
	Screen.can_pause = true
	MiscScripts.scr_clear_globals() #--- town is always between runs: fresh supplies, back to level 1, everyone rested
	global.title_start = 2
	previous_scale_mode = get_tree().root.content_scale_mode
	get_tree().root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	floor_y = roundi(FLOOR_ART_Y * ART_SCALE)
	crypt_x = CRYPT_ART.get_center().x * ART_SCALE
	build_ledge()
	build_backdrop()
	build_panel()
	for stall in STALLS: build_stall(stall)
	build_pillars()
	crypt_prompt = make_prompt(Vector2(crypt_x, (CRYPT_ART.position.y - 40) * ART_SCALE))

	var door: GMObject = gml.instance_create(roundi(crypt_x) - 8, floor_y - 16, Objects.x_title, self) #--- walks the party to the entrance hub
	door.visible = false #--- the painted doorway is the door; the object only marks where to press up
	var ledge_left: float = LEDGE_ART.x * ART_SCALE + 10
	var ledge_right: float = LEDGE_ART.y * ART_SCALE - 20
	for i in WANDERER_COUNT:
		var villager: GMObject = gml.instance_create(randf_range(ledge_left, ledge_right), floor_y - 8, Objects.villager, self)
		villager.min_x = ledge_left
		villager.max_x = ledge_right
	var player: GMObject = gml.instance_create(SPAWN_ART_X * ART_SCALE, floor_y - 8, Objects.player1, self)
	player.facing = 19
	if Party.last_run_fee >= 0:
		global.message = "THE PARTY WAS CARRIED BACK UP."
		global.message2 = "REVIVAL FEE: " + str(Party.last_run_fee) + " GOLD"
		global.message_timer = 200
		Party.last_run_fee = -1
	View.border = Vector2(150, 96)
	View.object_following = player
	frame_camera.call_deferred() #--- after the room has set up its usual view
	Audio.play_music(global.mus_title, true)


func _exit_tree() -> void:
	get_tree().root.content_scale_mode = previous_scale_mode
	View.room_zoom = 1.0


func frame_camera() -> void:
	#--- pull back until the painting covers the screen, whatever the window's shape
	var art_size: Vector2 = BACKDROP.get_size() * ART_SCALE
	var seen: Vector2 = get_viewport().get_visible_rect().size
	View.level_boundaries = art_size
	View.room_zoom = max(seen.x / art_size.x, seen.y / art_size.y)
	if View.zoom != View.room_zoom:
		View.zoom = View.room_zoom
		View.target_zoom = View.room_zoom
		View.apply_updated_view()


#--- the ledge: invisible solid ground along the painted one, with walls at both ends -----------------------------
func build_ledge() -> void:
	var left: int = roundi(LEDGE_ART.x * ART_SCALE)
	var count: int = int((LEDGE_ART.y - LEDGE_ART.x) * ART_SCALE / 16)
	var right: int = left + count * 16
	for i in count:
		hidden_brick(left + i * 16, floor_y)
		hidden_brick(left + i * 16, floor_y + 16)
	for y in range(floor_y - 16 * 12, floor_y, 16):
		hidden_brick(left - 16, y)
		hidden_brick(right, y)


func hidden_brick(x: int, y: int) -> void:
	var brick: GMObject = gml.instance_create(x, y, Objects.brick, self)
	brick.sprite_index = "brick" #--- no gold seams
	brick.invincible = true
	brick.visible = false


func build_backdrop() -> void:
	var art: Sprite2D = Sprite2D.new()
	art.texture = BACKDROP
	art.centered = false
	art.scale = Vector2(ART_SCALE, ART_SCALE)
	art.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	art.z_index = BACKDROP_Z
	art.z_as_relative = false
	add_child(art)


func build_pillars() -> void:
	#--- the arcade front again, with every arch opening cut out, drawn over the people walking along the ledge
	var painting: Image = BACKDROP.get_image()
	if painting.is_compressed(): painting.decompress()
	var facade: Image = painting.get_region(FACADE_ART)
	facade.clear_mipmaps()
	facade.convert(Image.FORMAT_RGBA8)
	var openings: Array[Dictionary] = [CRYPT_ARCH]
	openings.append_array(STALLS)
	for arch in openings: cut_arch(facade, arch)
	facade.generate_mipmaps()
	var pillars: Sprite2D = Sprite2D.new()
	pillars.texture = ImageTexture.create_from_image(facade)
	pillars.centered = false
	pillars.position = Vector2(FACADE_ART.position) * ART_SCALE
	pillars.scale = Vector2(ART_SCALE, ART_SCALE)
	pillars.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	pillars.z_index = PILLAR_Z
	pillars.z_as_relative = false
	add_child(pillars)


func cut_arch(facade: Image, arch: Dictionary) -> void:
	#--- a round-headed opening: straight sides up to a half circle whose crown is the arch's top. Only the alpha is
	#--- cleared, so linear filtering at the edges blends with the painting's own colours rather than black.
	var left: float = arch["left"]
	var right: float = arch["right"]
	var radius: float = (right - left) / 2
	var centre: Vector2 = Vector2(left + radius, arch["top"] + radius)
	for y in range(int(arch["top"]), FACADE_ART.end.y):
		for x in range(floori(left), ceili(right)):
			var at: Vector2 = Vector2(x + 0.5, y + 0.5)
			if at.x < left or at.x > right: continue
			if at.y < centre.y and at.distance_to(centre) > radius: continue
			var pixel: Vector2i = Vector2i(x, y) - FACADE_ART.position
			var colour: Color = facade.get_pixelv(pixel)
			colour.a = 0.0
			facade.set_pixelv(pixel, colour)


#--- stalls -------------------------------------------------------------------------------------------------------
#--- Each stall is drawn in backdrop pixels, from the floor of its arch (y up is negative): an awning across the
#--- arch, a counter with a cloth in the stall's colour, its wares, and a keeper standing behind the counter.
#--- Flat shapes and soft shade, like the painting; everything inside the arch is pulled into its shadow.

func build_stall(stall: Dictionary) -> void:
	var id: StringName = stall["id"]
	var width: float = stall["right"] - stall["left"]
	var colour: Color = STALL_COLOURS[id]
	var side_shade: float = 0.3 if stall["shaded"] else 0.0
	var origin: Vector2 = Vector2(stall["left"], FLOOR_ART_Y) * ART_SCALE

	var back: Node2D = stall_layer(origin, STALL_BACK_Z)
	pen = back
	pen_shade = 0.45 + side_shade * 0.5
	match id:
		&"smithy": smithy_wall(width, colour)
		&"fletcher": fletcher_wall(width)
		&"magic": magic_wall(width)
		&"outfitter": outfitter_wall(width)
		&"kitchen": kitchen_wall(width)
		&"ropes": ropes_wall(width)
		&"bombs": bombs_wall(width)

	var front: Node2D = stall_layer(origin, STALL_FRONT_Z)
	pen = front
	pen_shade = 0.12 + side_shade
	stall_counter(width, colour)
	match id:
		&"smithy": smithy_wares(width)
		&"fletcher": fletcher_wares(width, colour)
		&"magic": magic_wares(width)
		&"outfitter": outfitter_wares(width, colour)
		&"kitchen": kitchen_wares(width)
		&"ropes": ropes_wares(width)
		&"bombs": bombs_wares(width)
	awning(width, colour)

	var centre_x: float = (stall["left"] + stall["right"]) / 2 * ART_SCALE
	var keeper: GMObject = gml.instance_create(centre_x + randf_range(-2, 2), floor_y - 8, Objects.villager, self)
	keeper.keeper = true
	keeper.z_index = KEEPER_Z
	keeper.z_as_relative = false
	keeper.animated_sprite_node.flip_h = randi() % 2 == 0

	stalls.append({"id": id, "x": centre_x, "reach": width / 2 * ART_SCALE - 1, "layers": [back, front],
		"prompt": make_prompt(Vector2(centre_x, (stall["top"] - 6) * ART_SCALE))})


func stall_layer(origin: Vector2, z: int) -> Node2D:
	var layer: Node2D = Node2D.new()
	layer.position = origin
	layer.scale = Vector2(ART_SCALE, ART_SCALE)
	layer.z_index = z
	layer.z_as_relative = false
	add_child(layer)
	return layer


func awning(w: float, colour: Color) -> void:
	#--- a striped valance hung from a pole across the arch, one scallop per stripe
	var top: float = -62.0
	var hem: float = -53.0
	var left: float = -1.5
	var right: float = w + 1.5
	var stripes: int = maxi(5, roundi((right - left) / 7.0))
	var stripe_w: float = (right - left) / stripes
	shape(rect_points(left, hem, right - left, 5), Color(0, 0, 0, 0.18)) #--- its shadow on the arch
	for i in stripes:
		var a: float = left + i * stripe_w
		var points: PackedVector2Array = [Vector2(a, top), Vector2(a + stripe_w, top)]
		for k in range(6, -1, -1):
			var u: float = k / 6.0
			points.append(Vector2(a + u * stripe_w, hem + 2.4 * sin(u * PI)))
		shape(points, colour if i % 2 == 0 else CREAM)
	box(left, top, right - left, 1.8, colour.darkened(0.45)) #--- the fold under the pole
	box(left - 1, top - 2.2, right - left + 2, 2.4, WOOD_DARK) #--- the pole


func stall_counter(w: float, colour: Color) -> void:
	box(2, -17, w - 4, 17, WOOD)
	box(2 + (w - 4) * 0.33, -17, 0.8, 14, WOOD_DARK) #--- plank seams
	box(2 + (w - 4) * 0.66, -17, 0.8, 14, WOOD_DARK)
	box(2, -3, w - 4, 3, WOOD_DARK)
	box(0.5, -19.5, w - 1, 2.8, WOOD_LIGHT) #--- the top board and its shadow line
	box(0.5, -16.7, w - 1, 0.9, WOOD_DARK)
	var l: float = w * 0.3
	var r: float = w * 0.7
	shape(PackedVector2Array([Vector2(l, -16.7), Vector2(r, -16.7), Vector2(r, -7.5), Vector2((l + r) / 2, -4.5),
		Vector2(l, -7.5)]), colour) #--- a pennant cloth over the front in the stall's colour
	box(l, -16.7, r - l, 1.4, colour.darkened(0.3))


func smithy_wall(w: float, colour: Color) -> void:
	disc(Vector2(8.5, -36), Vector2(5.5, 6.5), colour) #--- a round shield
	disc(Vector2(8.5, -36), Vector2(1.8, 1.8), STEEL)
	for i in 2: #--- two swords hanging point down
		var x: float = w - 12 + i * 4.5
		box(x - 0.6, -56, 1.2, 5, WOOD_DARK)
		box(x - 2.6, -51.5, 5.2, 1.3, STEEL_DARK)
		shape(PackedVector2Array([Vector2(x - 0.9, -50.2), Vector2(x + 0.9, -50.2), Vector2(x + 0.9, -29),
			Vector2(x, -26.5), Vector2(x - 0.9, -29)]), STEEL)


func smithy_wares(w: float) -> void:
	var cx: float = w * 0.2
	disc(Vector2(cx, -19.5), Vector2(5, 5.5), STEEL, PI, TAU) #--- a helmet
	box(cx - 0.6, -24.5, 1.2, 5, STEEL_DARK)
	box(cx - 6, -20.6, 12, 1.3, STEEL_DARK)
	disc(Vector2(cx - 2, -22.5), Vector2(1.1, 1.1), Color(1, 1, 1, 0.6))
	cx = w * 0.8 #--- a hammer lying on the counter
	stroke(PackedVector2Array([Vector2(cx - 5, -20.6), Vector2(cx + 3, -21.4)]), 1.3, WOOD_DARK)
	box(cx + 2.5, -24.2, 2.6, 4.4, STEEL_DARK)


func fletcher_wall(w: float) -> void:
	var bow: PackedVector2Array = []
	for i in 9:
		var t: float = i / 8.0
		bow.append(Vector2(5.5 + 4.0 * sin(t * PI), -57 + t * 30))
	stroke(PackedVector2Array([bow[0], bow[8]]), 0.45, CREAM) #--- string
	stroke(bow, 1.5, WOOD)
	var qx: float = w - 9 #--- a quiver of arrows on a peg
	for i in 3:
		var tip: Vector2 = Vector2(qx - 2 + i * 1.8, -55 + i * 1.5)
		stroke(PackedVector2Array([Vector2(qx - 1 + i, -47), tip]), 0.6, WOOD_LIGHT)
		shape(PackedVector2Array([tip, tip + Vector2(-1.2, 2.6), tip + Vector2(1.2, 2.6)]), CREAM)
	shape(PackedVector2Array([Vector2(qx - 3, -47.5), Vector2(qx + 2.5, -47), Vector2(qx + 2, -29), Vector2(qx - 2.5, -29.5)]), LEATHER)
	box(qx - 3, -44, 5.5, 1.1, LEATHER.darkened(0.35))


func fletcher_wares(w: float, colour: Color) -> void:
	for i in 4: #--- a bundle of shafts
		var y: float = -20.4 - i * 1.0
		stroke(PackedVector2Array([Vector2(3, y), Vector2(w * 0.42, y - 0.4)]), 0.7, WOOD_LIGHT)
		shape(PackedVector2Array([Vector2(3, y), Vector2(6, y - 0.4), Vector2(3.5, y - 1.6)]), colour if i % 2 == 0 else CREAM)
	var cx: float = w * 0.78 #--- a basket of arrows
	for i in 4:
		var tip: Vector2 = Vector2(cx - 3.5 + i * 2.3, -38 + absf(i - 1.5) * 1.6)
		stroke(PackedVector2Array([Vector2(cx - 2 + i * 1.3, -26), tip]), 0.6, WOOD_LIGHT)
		shape(PackedVector2Array([tip + Vector2(0, 0.5), tip + Vector2(-1.1, 3), tip + Vector2(1.1, 3)]), colour if i % 2 else CREAM)
	shape(PackedVector2Array([Vector2(cx - 5, -27.5), Vector2(cx + 5, -27.5), Vector2(cx + 4, -19.5), Vector2(cx - 4, -19.5)]),
		Color(0.72, 0.56, 0.33))
	box(cx - 5, -27.5, 10, 1.2, Color(0.55, 0.41, 0.24))


func magic_wall(w: float) -> void:
	var bottles: Array[Color] = [Color(0.35, 0.75, 0.7), Color(0.85, 0.42, 0.55), Color(0.92, 0.75, 0.35)]
	var shelf_w: float = w * 0.28
	for side in 2:
		var x0: float = 3.0 if side == 0 else w - 3 - shelf_w
		box(x0, -44, shelf_w, 1.6, WOOD_DARK)
		for i in 3:
			var cx: float = x0 + 2.5 + i * (shelf_w - 5) / 2
			disc(Vector2(cx, -46.3), Vector2(1.7, 2.0), bottles[(i + side) % 3])
			box(cx - 0.5, -50, 1.0, 2.2, bottles[(i + side) % 3].darkened(0.2))


func magic_wares(w: float) -> void:
	var cx: float = w * 0.25 #--- a crystal ball on its stand, glowing faintly
	glow(Vector2(cx, -26.5), 10, Color(0.5, 0.85, 1.0, 0.22))
	shape(PackedVector2Array([Vector2(cx - 3.2, -19.5), Vector2(cx + 3.2, -19.5), Vector2(cx + 2, -22.5), Vector2(cx - 2, -22.5)]), WOOD_DARK)
	disc(Vector2(cx, -26.5), Vector2(4.3, 4.3), Color(0.62, 0.86, 0.95))
	disc(Vector2(cx - 1.4, -28), Vector2(1.2, 1.2), Color(1, 1, 1, 0.8))
	var colours: Array[Color] = [Color(0.85, 0.35, 0.42), Color(0.35, 0.75, 0.55), Color(0.92, 0.72, 0.3)]
	for i in 3: #--- potions
		var px: float = w * (0.66 + i * 0.1)
		var tall: float = 1.0 if i == 1 else 0.0
		disc(Vector2(px, -22 - tall), Vector2(2.2, 2.5 + tall), colours[i])
		box(px - 0.7, -27.5 - tall * 2, 1.4, 3.2, colours[i].darkened(0.25))
		box(px - 0.8, -28.6 - tall * 2, 1.6, 1.2, WOOD_LIGHT)


func outfitter_wall(w: float) -> void:
	var coil: Vector2 = Vector2(8.5, -37) #--- a coil of rope on a peg
	for radius in [4.6, 3.2]:
		var ring: PackedVector2Array = []
		for i in 21: ring.append(coil + Vector2(cos(i * TAU / 20), sin(i * TAU / 20)) * radius)
		stroke(ring, 1.4, Color(0.78, 0.66, 0.45))
	var lx: float = w - 9 #--- a hanging lantern
	stroke(PackedVector2Array([Vector2(lx, -55), Vector2(lx, -47)]), 0.5, WOOD_DARK)
	glow(Vector2(lx, -44), 8, Color(1.0, 0.8, 0.4, 0.28))
	box(lx - 2.2, -47.5, 4.4, 6, Color(0.98, 0.82, 0.45))
	box(lx - 2.6, -48.2, 5.2, 1.2, WOOD_DARK)
	box(lx - 2.6, -41.8, 5.2, 1.0, WOOD_DARK)


func outfitter_wares(w: float, colour: Color) -> void:
	var cloths: Array[Color] = [Color(0.42, 0.52, 0.68), CREAM, colour] #--- folded cloth, stacked
	for i in 3:
		var y: float = -22.6 - i * 3
		box(3 + (i % 2) * 0.8, y, 13 - (i % 2), 3, cloths[i])
		box(3 + (i % 2) * 0.8, y + 2.3, 13 - (i % 2), 0.7, cloths[i].darkened(0.3))
	var cx: float = w * 0.78 #--- a pack with a bedroll on top
	box(cx - 5, -30, 10, 10.5, LEATHER)
	box(cx - 5.5, -31, 11, 4.5, LEATHER.darkened(0.2))
	box(cx - 0.8, -27.6, 1.6, 1.6, STEEL)
	disc(Vector2(cx, -32.5), Vector2(6, 1.9), Color(0.6, 0.62, 0.45))


func kitchen_wall(w: float) -> void:
	box(3, -51, w - 6, 1.2, WOOD_DARK) #--- a rail with a pan and a ladle
	stroke(PackedVector2Array([Vector2(8, -50), Vector2(8, -44)]), 1.0, Color(0.3, 0.3, 0.32))
	disc(Vector2(8, -39.5), Vector2(4.5, 4.5), Color(0.27, 0.27, 0.3))
	disc(Vector2(8, -39.5), Vector2(3.2, 3.2), Color(0.36, 0.36, 0.4))
	stroke(PackedVector2Array([Vector2(w - 8, -50), Vector2(w - 8, -37)]), 0.8, STEEL)
	disc(Vector2(w - 8, -36), Vector2(1.9, 1.6), STEEL, 0, PI)


func kitchen_wares(w: float) -> void:
	var cx: float = w * 0.26 #--- a steaming pot
	for i in 2:
		var x: float = cx - 1.5 + i * 3
		stroke(PackedVector2Array([Vector2(x, -30), Vector2(x - 1.5, -33.5), Vector2(x + 0.5, -37), Vector2(x - 1, -41)]), 1.0,
			Color(1, 1, 1, 0.35), false)
	shape(PackedVector2Array([Vector2(cx - 6, -27.5), Vector2(cx + 6, -27.5), Vector2(cx + 5, -19.5), Vector2(cx - 5, -19.5)]),
		Color(0.24, 0.24, 0.27))
	box(cx - 6.6, -28.6, 13.2, 1.6, Color(0.38, 0.38, 0.42))
	var bx: float = w * 0.74 #--- two loaves
	for loaf in [Vector2(bx - 2.2, -21.8), Vector2(bx + 2.6, -21.4)]:
		disc(loaf, Vector2(3.4, 2.2), Color(0.82, 0.58, 0.32))
		stroke(PackedVector2Array([loaf + Vector2(-1.2, -1), loaf + Vector2(0.2, -1.6)]), 0.5, Color(0.95, 0.78, 0.5))


func ropes_wall(w: float) -> void:
	for x in [8.0, w - 8.0]: #--- two coils hung on pegs
		box(x - 0.8, -52, 1.6, 2.5, WOOD_DARK)
		rope_coil(Vector2(x, -42), Vector2(4.6, 6.5), 3)


func ropes_wares(w: float) -> void:
	for i in 3: #--- a pile of coils, the top one smaller
		rope_coil(Vector2(w * 0.3 + (i % 2) * 1.2, -21.6 - i * 2.4), Vector2(6.5 - i * 0.9, 1.9), 2)
	var cx: float = w * 0.76 #--- a spool lying on its side
	box(cx - 4, -27, 8, 7.5, ROPE)
	for i in 4: box(cx - 4, -26 + i * 1.8, 8, 0.5, ROPE.darkened(0.3))
	box(cx - 5.2, -28, 1.4, 9.5, WOOD_DARK)
	box(cx + 3.8, -28, 1.4, 9.5, WOOD_DARK)


func rope_coil(centre: Vector2, radius: Vector2, rings: int) -> void:
	for r in rings:
		var shrink: float = 1.0 - r * 0.22
		var ring: PackedVector2Array = []
		for i in 21: ring.append(centre + Vector2(cos(i * TAU / 20) * radius.x, sin(i * TAU / 20) * radius.y) * shrink)
		stroke(ring, 1.2, ROPE if r % 2 == 0 else ROPE.darkened(0.15))


func bombs_wall(w: float) -> void:
	box(3, -44, w - 6, 1.6, WOOD_DARK) #--- a shelf of bombs
	for i in 3: bomb(Vector2(8 + i * (w - 16) / 2, -46.8), 2.6)
	var sx: float = w / 2 #--- a warning sign: a bomb on a cream board
	box(sx - 5, -40, 10, 8, CREAM)
	box(sx - 5, -40, 10, 0.8, WOOD_DARK)
	bomb(Vector2(sx, -35.2), 2.2)


func bombs_wares(w: float) -> void:
	var cx: float = w * 0.3 #--- a stack: three on the counter, two on top
	for i in 3: bomb(Vector2(cx - 5.4 + i * 5.4, -22.2), 2.7)
	for i in 2: bomb(Vector2(cx - 2.7 + i * 5.4, -27), 2.7)
	cx = w * 0.76 #--- a crate of fuse cord, one end lit
	box(cx - 5, -28, 10, 8.5, WOOD)
	box(cx - 5, -28, 10, 1.2, WOOD_DARK)
	box(cx - 5, -23.6, 10, 0.7, WOOD_DARK)
	stroke(PackedVector2Array([Vector2(cx - 2, -28), Vector2(cx - 1, -31), Vector2(cx + 1.5, -32)]), 0.6, CREAM)
	glow(Vector2(cx + 1.8, -32.2), 3, Color(1.0, 0.7, 0.3, 0.5))


func bomb(at: Vector2, radius: float) -> void:
	stroke(PackedVector2Array([at + Vector2(0, -radius - 0.8), at + Vector2(0.9, -radius - 2.4)]), 0.5, CREAM) #--- fuse
	box(at.x - 0.8, at.y - radius - 1.1, 1.6, 1.3, STEEL_DARK) #--- cap
	disc(at, Vector2(radius, radius), BOMB)
	disc(at + Vector2(-radius, -radius) * 0.35, Vector2(radius, radius) * 0.3, Color(1, 1, 1, 0.3)) #--- shine


#--- drawing helpers, in backdrop pixels on the current pen ---------------------------------------------------------
func shaded(colour: Color) -> Color:
	var result: Color = colour.lerp(SHADOW, pen_shade)
	result.a = colour.a
	return result


func shape(points: PackedVector2Array, colour: Color) -> Polygon2D:
	var polygon: Polygon2D = Polygon2D.new()
	polygon.polygon = points
	polygon.color = shaded(colour)
	polygon.antialiased = true
	pen.add_child(polygon)
	return polygon


func rect_points(x: float, y: float, w: float, h: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(x, y), Vector2(x + w, y), Vector2(x + w, y + h), Vector2(x, y + h)])


func box(x: float, y: float, w: float, h: float, colour: Color) -> void:
	shape(rect_points(x, y, w, h), colour)


func disc(centre: Vector2, radius: Vector2, colour: Color, from: float = 0.0, to: float = TAU) -> Polygon2D:
	var whole: bool = to - from >= TAU - 0.001
	var steps: int = 20
	var points: PackedVector2Array = []
	for i in (steps if whole else steps + 1):
		var angle: float = lerpf(from, to, float(i) / steps)
		points.append(centre + Vector2(cos(angle) * radius.x, sin(angle) * radius.y))
	return shape(points, colour)


func glow(centre: Vector2, radius: float, colour: Color) -> void:
	var additive: CanvasItemMaterial = CanvasItemMaterial.new()
	additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	for i in 3: #--- three soft rings fake a falloff
		var ring: Polygon2D = disc(centre, Vector2.ONE * radius * (1.0 - i * 0.3), colour)
		ring.color = colour
		ring.material = additive


func stroke(points: PackedVector2Array, width: float, colour: Color, shade: bool = true) -> void:
	var line: Line2D = Line2D.new()
	line.points = points
	line.width = width
	line.default_color = shaded(colour) if shade else colour
	line.antialiased = true
	line.begin_cap_mode = Line2D.LINE_CAP_ROUND
	line.end_cap_mode = Line2D.LINE_CAP_ROUND
	line.joint_mode = Line2D.LINE_JOINT_ROUND
	pen.add_child(line)


#--- text ---------------------------------------------------------------------------------------------------------
func make_label(text: String, at: Vector2, parent: Node, colour: Color = Color.WHITE, small: bool = true) -> Label:
	var label: Label = Label.new()
	label.theme = FONT_THEME
	label.theme_type_variation = &"LabelSmall" if small else &"LabelMain"
	label.text = text
	label.position = at
	label.modulate = colour
	parent.add_child(label)
	return label


func build_panel() -> void:
	var layer: CanvasLayer = CanvasLayer.new()
	add_child(layer)
	var panel: Control = Control.new()
	panel.position.x = (get_viewport().get_visible_rect().size.x - 320) / 2
	layer.add_child(panel)
	var shade: StyleBoxFlat = StyleBoxFlat.new() #--- a dark band so the text reads over the rooftops
	shade.bg_color = Color(0.08, 0.1, 0.13, 0.6)
	shade.set_corner_radius_all(3)
	var band: Panel = Panel.new()
	band.add_theme_stylebox_override(&"panel", shade)
	band.position = Vector2(4, 209)
	band.size = Vector2(312, 26)
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(band)
	make_label("TOWN", Vector2(8, 28), panel, Color(1, 0.9, 0.5), false)
	gold_label = make_label("", Vector2(200, 30), panel, Color(1, 0.9, 0.5))
	info_title = make_label("", Vector2(8, 212), panel)
	info_detail = make_label("", Vector2(8, 224), panel, Color(1, 0.9, 0.5))


func make_prompt(anchor: Vector2) -> Dictionary:
	#--- a big name tag that floats over a stall (or the crypt door) while someone stands there
	var layer: CanvasLayer = CanvasLayer.new()
	add_child(layer)
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.1, 0.13, 0.78)
	style.set_corner_radius_all(3)
	style.set_content_margin_all(3)
	var box_node: PanelContainer = PanelContainer.new()
	box_node.add_theme_stylebox_override(&"panel", style)
	box_node.theme = FONT_THEME
	box_node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box_node.visible = false
	layer.add_child(box_node)
	var lines: VBoxContainer = VBoxContainer.new()
	lines.add_theme_constant_override(&"separation", 1)
	box_node.add_child(lines)
	var title: Label = Label.new()
	title.theme_type_variation = &"LabelMain"
	title.modulate = Color(1, 0.9, 0.5)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lines.add_child(title)
	var detail: Label = Label.new()
	detail.theme_type_variation = &"LabelSmall"
	detail.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lines.add_child(detail)
	return {"box": box_node, "title": title, "detail": detail, "anchor": anchor}


func show_prompt(prompt: Dictionary, title: String, detail: String) -> void:
	var box_node: PanelContainer = prompt["box"]
	if prompt["title"].text != title or prompt["detail"].text != detail or !box_node.visible:
		prompt["title"].text = title
		prompt["detail"].text = detail
		box_node.visible = true
		box_node.reset_size()
	var screen: Vector2 = View.world_to_screen(prompt["anchor"])
	var width: float = get_viewport().get_visible_rect().size.x
	box_node.position = Vector2(clamp(screen.x - box_node.size.x / 2, 2, width - box_node.size.x - 2), screen.y - box_node.size.y)


#--- each tick ----------------------------------------------------------------------------------------------------
func stall_near(hero: GMObject) -> int:
	for i in stalls.size():
		if abs(hero.position.x - stalls[i]["x"]) <= stalls[i]["reach"]: return i
	return -1


func step():
	frame_camera()
	gold_label.text = "GOLD " + str(global.money)
	info_title.text = "THE LOW DOOR LEADS DOWN TO THE CRYPT."
	info_detail.text = Party.hero_select_hint()
	var visited: Dictionary = {}
	var at_crypt: bool = false
	for member in Party.members:
		if !member["human"]: continue
		var hero = Party.heroes[member["index"]]
		if !is_instance_valid(hero): continue
		if abs(hero.position.x - crypt_x) <= 8: at_crypt = true
		var index: int = stall_near(hero)
		if index < 0: continue
		visited[index] = true
		var id: StringName = stalls[index]["id"]
		var pressed: bool = member["input"].check_up_pressed()
		if pressed:
			var bought: bool = Party.buy_supply(id) if Party.SUPPLIES.has(id) else Party.buy_upgrade(id)
			Audio.play_sound(global.snd_coin if bought else global.snd_thud)
		show_shop(id)

	for i in stalls.size():
		var stall: Dictionary = stalls[i]
		for layer in stall["layers"]: layer.modulate = HIGHLIGHT if visited.has(i) else Color.WHITE
		if visited.has(i): show_prompt(stall["prompt"], stall_name(stall["id"]), price_text(stall["id"]))
		else: stall["prompt"]["box"].visible = false
	if at_crypt:
		show_prompt(crypt_prompt, "THE CRYPT", "PRESS UP TO GO DOWN")
		info_title.text = "DOWN THROUGH THE CRYPT TO THE DUNGEON."
	else: crypt_prompt["box"].visible = false


func stall_name(id: StringName) -> String:
	return Party.SUPPLIES[id]["name"] if Party.SUPPLIES.has(id) else Party.UPGRADES[id]["name"]


func price_text(id: StringName) -> String:
	if Party.SUPPLIES.has(id):
		var supply: Dictionary = Party.SUPPLIES[id]
		if Party.supply_count(id) + supply["amount"] > Party.SUPPLY_CAP: return "YOUR PACKS ARE FULL"
		return "UP: " + str(supply["amount"]) + " " + supply["item"] + " FOR " + str(supply["price"]) + " GOLD"
	if Party.upgrades[id] >= Party.UPGRADES[id]["max_level"]: return "SOLD OUT"
	return "UP: BUY FOR " + str(Party.upgrade_price(id)) + " GOLD"


func show_shop(id: StringName) -> void:
	if Party.SUPPLIES.has(id):
		var supply: Dictionary = Party.SUPPLIES[id]
		info_title.text = supply["name"] + ": " + str(supply["amount"]) + " MORE " + supply["item"] + "  (HAVE " + str(Party.supply_count(id)) + ")"
		if Party.supply_count(id) + supply["amount"] > Party.SUPPLY_CAP: info_detail.text = "YOU CAN'T CARRY ANY MORE"
		elif global.money < supply["price"]: info_detail.text = "COSTS " + str(supply["price"]) + " GOLD - NOT ENOUGH"
		else: info_detail.text = "PRESS UP TO BUY FOR " + str(supply["price"]) + " GOLD"
		return
	var shop: Dictionary = Party.UPGRADES[id]
	var level: int = Party.upgrades[id]
	info_title.text = shop["name"] + ": " + shop["effect"] + "  (" + str(level) + "/" + str(shop["max_level"]) + ")"
	if level >= shop["max_level"]: info_detail.text = "NOTHING MORE TO BUY HERE"
	elif global.money < Party.upgrade_price(id): info_detail.text = "COSTS " + str(Party.upgrade_price(id)) + " GOLD - NOT ENOUGH"
	else: info_detail.text = "PRESS UP TO BUY FOR " + str(Party.upgrade_price(id)) + " GOLD"
