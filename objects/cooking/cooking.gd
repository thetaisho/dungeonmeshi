extends GMObject
#--- The meal between floors. The party cooks whatever it gathered on the floor it just finished with a short
#--- rhythm game, eats, recovers, and then the next floor starts.
#---
#--- Rules: every human player has two rows, one for X (attack) and one for A (jump). Ingredients leave the
#--- pantry on the right and slide left along the rows toward the knife above the pot. Press the row's button
#--- as an ingredient reaches the knife: it is chopped and drops into the pot. Too early and it is knocked off
#--- to the right of the pot; too late and it slides past and falls off to the left. The better the timing
#--- across all players, the better the dish and the more it heals. Every note is something the party gathered
#--- in the dungeon (one per ingredient, up to MAX_NOTES), so a bigger haul makes a longer song and a bigger meal.
#--- With nothing gathered there is nothing to cook: a short notice, and on to the next floor.
#---
#--- Timing is judged in real time from the moment each press really happened (HeroInput.press_usec), not
#--- rounded to the 30-per-second game tick.

const FONT_THEME: Theme = preload("res://scenes/font.tres")

#--- timing, in seconds
const BEAT: float = 0.5
const LEAD_IN: float = 2.5 #--- song time of the first ingredient
const PERFECT_WINDOW: float = 0.07
const GOOD_WINDOW: float = 0.14
const EARLY_WINDOW: float = 0.32 #--- a press this early knocks the ingredient off instead of doing nothing
const INPUT_OFFSET: float = 0.0 #--- added to the song time of every press, if hardware latency ever needs it
const SPEED: float = 80.0 #--- pixels per second
const MAX_NOTES: int = 48 #--- a bigger haul than this still makes a bigger meal, the song just stops growing
#--- healing: a flat helping plus a little per piece of food (each kill or plant gives 5-15 pieces, see Pantry)
const HEAL_PER_PIECE: float = 1.0 / 30.0
const HEAL_PIECE_CAP: int = 90 #--- pieces beyond this add no more healing

#--- layout, in the 320x240 interface
const RING_X: float = 100.0 #--- the knife, right above the pot
const ROW_LEFT: float = 56.0
const ROW_RIGHT: float = 208.0 #--- where ingredients come out of the pantry
const ROW_GAP: float = 14.0
const ROW_BOTTOM: float = 158.0 #--- the lowest row's centre; rows stack upward from here
const POT_X: float = 72.0
const POT_W: float = 56.0
const POT_TOP: float = 182.0
const FLOOR_Y: float = 228.0
const PANEL_X: float = 212.0
const GRAVITY: float = 0.3 #--- pixels per tick per tick, for falling food

const BUTTON_ACTIONS: Array[StringName] = [&"attack", &"jump"] #--- X, A
const INGREDIENT_COLOURS: Dictionary = {
	"BAT WING": Color(0.48, 0.36, 0.55), "SNAKE MEAT": Color(0.8, 0.46, 0.4), "SPIDER LEG": Color(0.45, 0.32, 0.26),
	"GIANT SPIDER LEG": Color(0.55, 0.3, 0.2), "FROG LEG": Color(0.5, 0.78, 0.36), "SPICY FROG LEG": Color(0.96, 0.42, 0.2),
	"MAN-EATING PLANT": Color(0.3, 0.7, 0.32), "FISH": Color(0.56, 0.72, 0.88), "BIG FISH": Color(0.4, 0.56, 0.82),
	"SCARAB": Color(0.26, 0.58, 0.58), "YETI MEAT": Color(0.92, 0.88, 0.82), "MYSTERY MEAT": Color(0.72, 0.42, 0.82),
	"TREE NUTS": Color(0.68, 0.47, 0.26), "GRAVE MOSS": Color(0.4, 0.52, 0.3),
	"TREE FRUIT": Forage.FRUIT_COLOUR, "VINE BERRIES": Forage.BERRY_COLOUR,
}
const STEW_COLOUR: Color = Color(0.84, 0.58, 0.24)

enum {INTRO, PLAYING, RESULT, LEAVING}
var phase: int = INTRO
var tick: int = 0
var song_start_usec: int = 0
var last_beat: int = -99
var notes: Array = [] #--- {time, button, ingredient}
var lanes: Array = [] #--- one per human player
var points: int = 0
var counts: Dictionary = {"perfect": 0, "good": 0, "miss": 0}
var ingredient_count: int = 0
var heal_amount: int = 0

var ui: Control
var play_layer: Control #--- rows, knives and food; hidden for the results
var note_layer: Control
var fx_layer: Control
var status_label: Label
var detail_label: Label
var pantry_panel: Control
var pantry_rows: Dictionary = {} #--- ingredient -> {label, count_label, left, flash}
var pot_stew: ColorRect
var stew_colour: Color = STEW_COLOUR
var stew_flash: int = 0
var steam: Array = []
var particles: Array = [] #--- {node, vel, spin, into_pot, landed, life, colour}
var floaters: Array = [] #--- rising verdict labels: {label, life}
var note_released: Array = [] #--- per note: has it left the pantry yet


func _ready():
	object_setup()


func create():
	Audio.stop_all_music()
	global.message = ""
	global.message2 = ""
	global.message_timer = 0
	ingredient_count = Pantry.total()
	build_ui()
	if ingredient_count == 0:
		nothing_to_cook()
		return
	build_song()
	for member in Party.members:
		if member["human"]: lanes.append({"member": member})
	if lanes.is_empty(): lanes.append({"member": Party.members[0]})
	build_rows()
	build_pantry()


func nothing_to_cook() -> void:
	#--- an empty pantry: no song and no meal. Wait for a press, then go deeper as usual.
	phase = RESULT
	pot_stew.visible = false
	for rect in steam: rect.visible = false
	steam.clear()
	status_label.text = "NOTHING TO COOK..."
	var lines: Array[String] = ["THE PARTY GATHERED NO FOOD", "ON THIS FLOOR.", "",
		"HUNT MONSTERS AND PICK FRUIT", "TO HAVE SOMETHING FOR THE POT.", ""]
	for member in Party.members:
		var hero_class: Dictionary = HeroClasses.CLASSES[member["class_id"]]
		if member["hp"] > 0: lines.append(hero_class["name"] + "  " + str(member["hp"]) + "/" + str(member["max_hp"]))
		else: lines.append(hero_class["name"] + "  DOWN")
	lines.append("")
	lines.append("PRESS ANY BUTTON TO GO DEEPER")
	detail_label.text = "\n".join(lines)
	SavingLoading.save_game() #--- the gold banked so far is kept even if the game is closed here


func build_song() -> void:
	#--- mostly on the beat, with a rest and a quick pair every so often so it is a rhythm rather than a metronome.
	#--- The quick pairs always use both buttons, and every other bar swaps X and A.
	const PATTERN: Array = [[0, 1.0], [0, 1.0], [1, 1.0], [0, 2.0], [1, 1.0], [0, 0.5], [1, 0.5], [0, 1.0]]
	var count: int = min(ingredient_count, MAX_NOTES)
	var foods: Array[String] = pick_ingredients(count)
	var at: float = LEAD_IN
	for i in count:
		var step_of_bar: Array = PATTERN[i % PATTERN.size()]
		var button: int = step_of_bar[0]
		if (i / PATTERN.size()) % 2 == 1: button = 1 - button
		notes.append({"time": at, "button": button, "ingredient": foods[i]})
		note_released.append(false)
		at += BEAT * step_of_bar[1]


func pick_ingredients(count: int) -> Array[String]:
	#--- the gathered food, one note each, taken round-robin so the kinds mix
	var foods: Array[String] = []
	var left: Dictionary = Pantry.contents.duplicate()
	while foods.size() < count:
		for ingredient in left:
			if left[ingredient] > 0 and foods.size() < count:
				foods.append(ingredient)
				left[ingredient] -= 1
	return foods


func colour_of(ingredient: String) -> Color:
	return INGREDIENT_COLOURS.get(ingredient, Color.from_hsv(float(ingredient.hash() % 360) / 360.0, 0.5, 0.8))


func row_y(lane_index: int, button: int) -> float:
	var total: int = lanes.size() * 2
	var row: int = lane_index * 2 + button
	return ROW_BOTTOM - (total - 1 - row) * ROW_GAP


#--- interface ------------------------------------------------------------------------------------
func make_label(text: String, at: Vector2, small: bool = true, colour: Color = Color.WHITE, parent: Node = null) -> Label:
	var label: Label = Label.new()
	label.theme = FONT_THEME
	label.theme_type_variation = &"LabelSmall" if small else &"LabelMain"
	label.text = text
	label.position = at
	label.modulate = colour
	(parent if parent != null else ui).add_child(label)
	return label


func make_rect(at: Vector2, size: Vector2, colour: Color, parent: Node = null) -> ColorRect:
	var rect: ColorRect = ColorRect.new()
	rect.position = at
	rect.size = size
	rect.color = colour
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	(parent if parent != null else ui).add_child(rect)
	return rect


func make_box(at: Vector2, size: Vector2, fill: Color, border: Color, parent: Node) -> Panel:
	var box: Panel = Panel.new()
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(1)
	box.add_theme_stylebox_override(&"panel", style)
	box.position = at
	box.size = size
	box.pivot_offset = size / 2
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(box)
	return box


#--- a chunky block of food: dark outline, two-tone body (the halves it is cut into), a highlight
func make_food(colour: Color, width: float, parent: Node) -> Control:
	var food: Control = Control.new()
	food.size = Vector2(width, 10)
	food.pivot_offset = food.size / 2
	food.mouse_filter = Control.MOUSE_FILTER_IGNORE
	make_rect(Vector2.ZERO, food.size, colour.darkened(0.6), food)
	if width >= 10:
		make_rect(Vector2(1, 1), Vector2(4, 8), colour, food)
		make_rect(Vector2(5, 1), Vector2(4, 8), colour.darkened(0.15), food)
	else:
		make_rect(Vector2(1, 1), Vector2(width - 2, 8), colour, food)
	make_rect(Vector2(2, 2), Vector2(2, 2), colour.lightened(0.45), food)
	parent.add_child(food)
	return food


func build_ui() -> void:
	var layer: CanvasLayer = CanvasLayer.new()
	add_child(layer)
	var backdrop: ColorRect = ColorRect.new()
	backdrop.color = Color(0.09, 0.07, 0.08)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(backdrop)
	ui = Control.new()
	ui.size = Vector2(320, 240)
	ui.position.x = (get_viewport().get_visible_rect().size.x - 320) / 2 #--- keep the 320-wide layout centred on wide screens
	layer.add_child(ui)

	make_label("LEVEL " + str(global.curr_level - 1) + " CLEARED", Vector2(16, 8), true, Color(1, 0.9, 0.5))
	status_label = make_label("TIME TO COOK!", Vector2(16, 20), false)
	detail_label = make_label("GET READY...", Vector2(16, 38))

	#--- the floor, the campfire and the pot under the knives
	make_rect(Vector2(-200, FLOOR_Y), Vector2(720, 12), Color(0.16, 0.13, 0.14))
	make_rect(Vector2(POT_X - 4, FLOOR_Y - 4), Vector2(POT_W + 8, 4), Color(0.35, 0.22, 0.14)) #--- logs
	make_rect(Vector2(POT_X + 8, FLOOR_Y - 12), Vector2(10, 9), Color(0.9, 0.36, 0.19)) #--- flames
	make_rect(Vector2(POT_X + 23, FLOOR_Y - 16), Vector2(10, 13), Color(0.98, 0.62, 0.2))
	make_rect(Vector2(POT_X + 38, FLOOR_Y - 12), Vector2(10, 9), Color(0.9, 0.36, 0.19))
	make_rect(Vector2(POT_X, POT_TOP + 4), Vector2(POT_W, 28), Color(0.27, 0.29, 0.34)) #--- pot
	make_rect(Vector2(POT_X - 4, POT_TOP), Vector2(POT_W + 8, 5), Color(0.47, 0.49, 0.55)) #--- rim
	pot_stew = make_rect(Vector2(POT_X + 3, POT_TOP + 5), Vector2(POT_W - 6, 4), STEW_COLOUR)
	for i in 3:
		steam.append(make_rect(Vector2(POT_X + 10 + i * 16, POT_TOP - 12), Vector2(4, 8), Color(0.87, 0.84, 0.89, 0.8)))

	play_layer = Control.new()
	ui.add_child(play_layer)
	note_layer = Control.new()
	ui.add_child(note_layer)
	fx_layer = Control.new()
	ui.add_child(fx_layer)


func build_rows() -> void:
	for i in lanes.size():
		var lane: Dictionary = lanes[i]
		var member: Dictionary = lane["member"]
		var hero_class: Dictionary = HeroClasses.CLASSES[member["class_id"]]
		var tint: Color = hero_class["tint"]
		var input: HeroInput = member["input"]
		var glyphs: Array[String] = ["X", "Z" if input.use_keyboard and input.pads.is_empty() else "A"]
		var top: float = row_y(i, 0)
		var bottom: float = row_y(i, 1)
		#--- who the pair of rows belongs to
		make_rect(Vector2(4, top - 6), Vector2(2, bottom - top + 12), tint, play_layer)
		make_label(hero_class["name"].left(1), Vector2(9, (top + bottom) / 2 - 4), true, tint, play_layer)
		lane["rings"] = []
		lane["knives"] = []
		lane["pulse"] = [0.0, 0.0]
		for button in 2:
			var y: float = row_y(i, button)
			make_rect(Vector2(ROW_LEFT, y - 1), Vector2(ROW_RIGHT - ROW_LEFT, 2), Color(1, 1, 1, 0.12), play_layer)
			var ring: Panel = make_box(Vector2(RING_X - 7, y - 7), Vector2(14, 14), Color(tint, 0.2), Color(tint, 0.8), play_layer)
			make_label(glyphs[button], Vector2(3, 2), true, tint, ring)
			lane["rings"].append(ring)
			var knife: ColorRect = make_rect(Vector2(RING_X - 1, y - 11), Vector2(2, 22), Color(1, 1, 1, 0.9), play_layer)
			knife.visible = false
			lane["knives"].append(knife)
		#--- each player gets their own copy of every ingredient on their own rows
		lane["state"] = [] #--- 0 waiting, 2 perfect, 1 good, -1 late, -2 knocked off early
		lane["on_row"] = [] #--- still drawn on the row (late ones keep sliding until they fall)
		lane["foods"] = []
		for n in notes.size():
			lane["state"].append(0)
			lane["on_row"].append(true)
			var food: Control = make_food(colour_of(notes[n]["ingredient"]), 10, note_layer)
			food.visible = false
			lane["foods"].append(food)
	play_layer.visible = false
	note_layer.visible = false


func build_pantry() -> void:
	#--- the ingredients waiting to be cooked, in the order the song uses them
	var order: Array[String] = []
	var left: Dictionary = {}
	for note in notes:
		if !left.has(note["ingredient"]):
			order.append(note["ingredient"])
			left[note["ingredient"]] = 0
		left[note["ingredient"]] += 1
	pantry_panel = make_box(Vector2(PANEL_X, 46), Vector2(108 - 2, 16 + order.size() * 11), Color(0.16, 0.12, 0.1), Color(0.45, 0.32, 0.2), ui)
	pantry_panel.pivot_offset = Vector2.ZERO
	make_label("PANTRY", Vector2(5, 3), true, Color(1, 0.9, 0.5), pantry_panel)
	for i in order.size():
		var ingredient: String = order[i]
		var y: float = 15 + i * 11
		make_rect(Vector2(5, y + 1), Vector2(6, 6), colour_of(ingredient), pantry_panel)
		var label: Label = make_label(ingredient.left(9), Vector2(14, y), true, Color.WHITE, pantry_panel)
		var count_label: Label = make_label(str(left[ingredient]), Vector2(90, y), true, Color.WHITE, pantry_panel)
		pantry_rows[ingredient] = {"label": label, "count_label": count_label, "left": left[ingredient], "flash": 0}


#--- game ------------------------------------------------------------------------------------------
func song_time() -> float:
	return (Time.get_ticks_usec() - song_start_usec) / 1000000.0


func step():
	tick += 1
	animate_pot()
	update_particles()
	update_floaters()
	match phase:
		INTRO:
			if tick == 45:
				status_label.text = "COOK!"
				detail_label.text = "PRESS THE BUTTON AS FOOD HITS IT"
				play_layer.visible = true
				note_layer.visible = true
				phase = PLAYING
				tick = 0
				song_start_usec = Time.get_ticks_usec()
		PLAYING: play_step()
		RESULT:
			if tick > 30 and any_player_pressed():
				phase = LEAVING
				tick = 0
		LEAVING:
			go_to_next_level()


func animate_pot() -> void:
	for i in steam.size():
		var rect: ColorRect = steam[i]
		rect.position.y = POT_TOP - 8 - ((tick + i * 9) % 24) * 0.6
		rect.color.a = 0.8 - ((tick + i * 9) % 24) / 30.0
	var glow: Color = stew_colour.lerp(Color(0.95, 0.75, 0.3), abs(sin(tick * 0.2)) * 0.5)
	if stew_flash > 0:
		stew_flash -= 1
		glow = glow.lerp(Color(1, 0.95, 0.7), stew_flash / 6.0)
	pot_stew.color = glow


func play_step() -> void:
	var now: float = song_time()

	#--- a soft tick on every beat (with a four-beat count-in) so the rhythm can be heard
	var beat: int = floori((now - LEAD_IN) / BEAT)
	if beat != last_beat and beat >= -4 and now <= notes[notes.size() - 1]["time"] + 0.1:
		Audio.play_sound(global.snd_click)
	last_beat = beat

	release_from_pantry(now)
	for i in lanes.size():
		var lane: Dictionary = lanes[i]
		var input: HeroInput = lane["member"]["input"]
		for button in 2:
			var action: StringName = BUTTON_ACTIONS[button]
			if input.pressed[action]:
				var pressed_at: float = (input.press_usec[action] - song_start_usec) / 1000000.0 + INPUT_OFFSET
				if input.press_usec[action] == 0: pressed_at = now
				press(i, button, pressed_at)
		update_lane(i, now)

	if now > notes[notes.size() - 1]["time"] + 1.6: finish_meal()


func release_from_pantry(now: float) -> void:
	#--- an ingredient leaves the pantry as it appears at the right-hand end of the rows
	for n in notes.size():
		if note_released[n] or RING_X + (notes[n]["time"] - now) * SPEED > ROW_RIGHT + 5: continue
		note_released[n] = true
		var entry: Dictionary = pantry_rows[notes[n]["ingredient"]]
		entry["left"] -= 1
		entry["count_label"].text = str(entry["left"])
		entry["flash"] = 8
	for ingredient in pantry_rows:
		var entry: Dictionary = pantry_rows[ingredient]
		var colour: Color = Color(1, 1, 1, 0.35) if entry["left"] <= 0 else Color.WHITE
		if entry["flash"] > 0:
			entry["flash"] -= 1
			colour = Color(1, 0.9, 0.4)
		entry["label"].modulate = colour
		entry["count_label"].modulate = colour


func press(lane_index: int, button: int, pressed_at: float) -> void:
	var lane: Dictionary = lanes[lane_index]
	#--- the knife always chops and the ring always pulses, so every press can be seen to register
	lane["pulse"][button] = 1.0
	lane["knives"][button].visible = true
	#--- judge the nearest ingredient on this row that has not been dealt with yet
	var best: int = -1
	var best_off: float = 999.0
	for n in notes.size():
		if notes[n]["button"] != button or lane["state"][n] != 0: continue
		var off: float = pressed_at - notes[n]["time"]
		if abs(off) < abs(best_off):
			best_off = off
			best = n
	if best == -1: return
	var y: float = row_y(lane_index, button)
	if abs(best_off) <= GOOD_WINDOW:
		var perfect: bool = abs(best_off) <= PERFECT_WINDOW
		lane["state"][best] = 2 if perfect else 1
		points += 2 if perfect else 1
		counts["perfect" if perfect else "good"] += 1
		chop(lane, best, y)
		if perfect:
			float_text("PERFECT", y, Color(1, 0.9, 0.3))
			Audio.play_sound(global.snd_coin)
		else:
			float_text("GOOD", y, Color(0.7, 1, 0.7))
			Audio.play_sound(global.snd_pickup)
	elif best_off < 0 and -best_off <= EARLY_WINDOW:
		lane["state"][best] = -2
		counts["miss"] += 1
		knock_off(lane, best, Vector2(1.6, -2.2))
		float_text("EARLY", y, Color(1, 0.65, 0.35))


func update_lane(lane_index: int, now: float) -> void:
	var lane: Dictionary = lanes[lane_index]
	for n in notes.size():
		var state: int = lane["state"][n]
		var food: Control = lane["foods"][n]
		#--- gone past the knife unhit
		if state == 0 and now > notes[n]["time"] + GOOD_WINDOW:
			lane["state"][n] = -1
			state = -1
			counts["miss"] += 1
			float_text("LATE", row_y(lane_index, notes[n]["button"]), Color(1, 0.5, 0.5))
		if !lane["on_row"][n]: continue
		var x: float = RING_X + (notes[n]["time"] - now) * SPEED
		food.position = Vector2(x - 5, row_y(lane_index, notes[n]["button"]) - 5)
		food.visible = x <= ROW_RIGHT + 5
		#--- a late one slides off the end of the row and drops to the left of the pot
		if state == -1 and x < POT_X - 10: knock_off(lane, n, Vector2(-1.2, 0.0))
	for button in 2:
		var ring: Panel = lane["rings"][button]
		var pulse: float = lane["pulse"][button]
		ring.scale = Vector2.ONE * (1.0 + pulse * 0.6)
		ring.modulate = Color(1, 1, 1).lerp(Color(2.2, 2.2, 2.2), pulse)
		lane["pulse"][button] = max(0.0, pulse - 0.2)
		if pulse < 0.6: lane["knives"][button].visible = false


#--- falling food ----------------------------------------------------------------------------------
func chop(lane: Dictionary, n: int, y: float) -> void:
	#--- cut in two at the knife; both halves drop into the pot
	lane["on_row"][n] = false
	lane["foods"][n].visible = false
	var colour: Color = colour_of(notes[n]["ingredient"])
	for side in [-1, 1]:
		var half: Control = make_food(colour if side < 0 else colour.darkened(0.15), 5, fx_layer)
		half.position = Vector2(RING_X - 2.5 + side * 3, y - 5)
		particles.append({"node": half, "vel": Vector2(side * 0.4, -2.4), "spin": side * 0.12, "into_pot": true,
			"landed": false, "life": 0, "colour": colour})


func knock_off(lane: Dictionary, n: int, vel: Vector2) -> void:
	lane["on_row"][n] = false
	var food: Control = lane["foods"][n]
	food.visible = false
	var falling: Control = make_food(colour_of(notes[n]["ingredient"]), 10, fx_layer)
	falling.position = food.position
	particles.append({"node": falling, "vel": vel, "spin": 0.25 * sign(vel.x), "into_pot": false,
		"landed": false, "life": 0, "colour": Color.WHITE})


func update_particles() -> void:
	for p in particles.duplicate():
		var node: Control = p["node"]
		if p["landed"]:
			p["life"] -= 1
			node.modulate.a = clamp(p["life"] / 20.0, 0.0, 1.0)
			if p["life"] <= 0:
				node.queue_free()
				particles.erase(p)
			continue
		p["vel"].y += GRAVITY
		node.position += p["vel"]
		node.rotation += p["spin"]
		var bottom: float = node.position.y + node.size.y
		if p["into_pot"]:
			if node.position.y + node.size.y / 2 >= POT_TOP + 2:
				splash(p["colour"], node.position.x + node.size.x / 2)
				node.queue_free()
				particles.erase(p)
		elif p.get("droplet", false):
			if p["vel"].y > 0 and node.position.y >= POT_TOP + 3:
				node.queue_free()
				particles.erase(p)
		elif bottom >= FLOOR_Y:
			node.position.y = FLOOR_Y - node.size.y
			node.rotation = 0.0
			p["landed"] = true
			p["life"] = 40


func splash(colour: Color, x: float) -> void:
	stew_flash = 6
	stew_colour = stew_colour.lerp(colour, 0.08) #--- the stew takes on a little of everything that goes in
	for side in [-1, 1]:
		var drop: ColorRect = make_rect(Vector2(x - 1, POT_TOP + 2), Vector2(2, 2), pot_stew.color, fx_layer)
		var holder: Control = Control.new()
		holder.size = Vector2(2, 2)
		holder.position = drop.position
		drop.position = Vector2.ZERO
		drop.reparent(holder, false)
		fx_layer.add_child(holder)
		particles.append({"node": holder, "vel": Vector2(side * 0.7, -2.0), "spin": 0.0, "into_pot": false,
			"landed": false, "life": 0, "colour": colour, "droplet": true})


func float_text(text: String, y: float, colour: Color) -> void:
	#--- verdicts rise from just left of the knife
	var label: Label = make_label(text, Vector2(RING_X - 10 - text.length() * 8, y - 5), true, colour, fx_layer)
	floaters.append({"label": label, "life": 20})


func update_floaters() -> void:
	for f in floaters.duplicate():
		f["life"] -= 1
		f["label"].position.y -= 0.5
		f["label"].modulate.a = clamp(f["life"] / 8.0, 0.0, 1.0)
		if f["life"] <= 0:
			f["label"].queue_free()
			floaters.erase(f)


func any_player_pressed() -> bool:
	for member in Party.members:
		if member["human"] and member["input"].any_pressed(): return true
	return false


#--- the meal --------------------------------------------------------------------------------------
func finish_meal() -> void:
	phase = RESULT
	tick = 0
	play_layer.visible = false
	note_layer.visible = false
	pantry_panel.visible = false
	var best_possible: int = notes.size() * 2 * lanes.size()
	var quality: float = float(points) / best_possible

	var verdict: String = "EDIBLE..."
	var multiplier: float = 0.5
	if quality >= 0.8:
		verdict = "DELICIOUS!"
		multiplier = 1.5
	elif quality >= 0.45:
		verdict = "TASTY!"
		multiplier = 1.0

	#--- a bigger haul makes a bigger meal (an empty pantry never gets here: see nothing_to_cook)
	var base_heal: float = 1.0 + min(ingredient_count, HEAL_PIECE_CAP) * HEAL_PER_PIECE
	heal_amount = max(1, int(round(base_heal * multiplier))) + Party.cooking_bonus
	var dish: String = Pantry.main_ingredient() + (" HOTPOT" if Pantry.contents.size() > 1 else " STEW")

	Party.eat(heal_amount)
	Pantry.clear()
	Audio.play_sound(global.snd_chest_open)
	SavingLoading.save_game() #--- the gold banked so far is kept even if the game is closed here

	status_label.text = verdict
	var lines: Array[String] = [dish, "PERFECT " + str(counts["perfect"]) + "  GOOD " + str(counts["good"]) + "  MISS " + str(counts["miss"]),
		"EVERYONE RECOVERS " + str(heal_amount) + " HEALTH"]
	for member in Party.members:
		var hero_class: Dictionary = HeroClasses.CLASSES[member["class_id"]]
		if member["hp"] > 0: lines.append(hero_class["name"] + "  " + str(member["hp"]) + "/" + str(member["max_hp"]))
		else: lines.append(hero_class["name"] + "  DOWN")
	lines.append("GOLD: " + str(global.money))
	lines.append("")
	lines.append("PRESS ANY BUTTON TO GO DEEPER")
	detail_label.text = "\n".join(lines)


#--- the companion demo (party.gd --demo) plays along: mostly on time, sometimes early, sometimes not at all
func demo_play(held: Dictionary) -> void:
	if phase != PLAYING: return
	var now: float = song_time()
	for n in notes.size():
		var ahead: float = notes[n]["time"] - now
		if n % 5 == 3: continue #--- let this one slide past
		if n % 7 == 2: ahead -= 0.22 #--- jump the gun on this one
		if ahead >= 0.0 and ahead < 1.0 / 30.0: held[BUTTON_ACTIONS[notes[n]["button"]]] = true


func go_to_next_level() -> void:
	#--- (this choice of the next floor used to live on the old stats screen)
	global.game_start = true
	global.lake = false
	if (global.curr_level >= 5 and global.curr_level <= 8 and not global.gen_black_market):
		if (gml.rand(1,global.prob_lake) == 1):
			global.lake = true
			gml.room_goto("level3")
		else: gml.room_goto("level")
	elif (global.curr_level >= 9 and global.curr_level <= 12): gml.room_goto("level2")
	elif (global.curr_level == 16): gml.room_goto("olmec")
	else: gml.room_goto("level")
