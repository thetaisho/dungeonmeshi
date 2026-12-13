extends GMObject
#--- The meal between floors. The party cooks whatever it gathered on the floor it just finished with a short
#--- rhythm game, eats, recovers, and then the next floor starts.
#---
#--- Rules: every human player has a lane. Notes slide along it toward a ring; press ATTACK as a note reaches the
#--- ring. The better the timing across all players, the better the dish and the more it heals. More ingredients
#--- make a bigger meal (and a slightly longer song).

const FONT_THEME: Theme = preload("res://scenes/font.tres")

#--- timing, in game ticks (30 per second)
const BEAT_TICKS: int = 15
const LEAD_IN_TICKS: int = 75
const PERFECT_WINDOW: int = 2
const GOOD_WINDOW: int = 4
const NOTE_SPEED: float = 3.0 #--- pixels per tick
const RING_X: float = 72.0
const BASE_NOTES: int = 8
const MAX_EXTRA_NOTES: int = 12

enum {INTRO, PLAYING, RESULT, LEAVING}
var phase: int = INTRO
var tick: int = 0
var notes: Array = [] #--- tick at which each note should be hit
var lanes: Array = [] #--- one per human player: {member, judged: Array, row, flash}
var points: int = 0
var ingredient_count: int = 0
var heal_amount: int = 0

var ui: Control
var note_layer: Control
var status_label: Label
var detail_label: Label
var pot_stew: ColorRect
var steam: Array = []


func _ready():
	object_setup()


func create():
	Audio.stop_all_music()
	global.message = ""
	global.message2 = ""
	global.message_timer = 0
	ingredient_count = Pantry.total()
	build_song()
	build_ui()
	for member in Party.members:
		if member["human"]: lanes.append({"member": member, "judged": [], "flash": 0})
	if lanes.is_empty(): lanes.append({"member": Party.members[0], "judged": [], "flash": 0})
	for lane in lanes:
		lane["judged"].resize(notes.size())
		lane["judged"].fill(0)
	build_lanes()
	show_ingredients()


func build_song() -> void:
	#--- mostly on the beat, with an off-beat note or a rest every so often so it is a rhythm rather than a metronome
	var count: int = BASE_NOTES + min(ingredient_count, MAX_EXTRA_NOTES)
	var at: int = LEAD_IN_TICKS
	for i in count:
		notes.append(at)
		var pattern: int = i % 8
		if pattern == 3: at += BEAT_TICKS * 2 #--- a rest
		elif pattern == 5 or pattern == 6: at += BEAT_TICKS / 2 + 1 #--- a quick pair
		else: at += BEAT_TICKS


#--- interface ------------------------------------------------------------------------------------
func make_label(text: String, at: Vector2, small: bool = true, colour: Color = Color.WHITE) -> Label:
	var label: Label = Label.new()
	label.theme = FONT_THEME
	label.theme_type_variation = &"LabelSmall" if small else &"LabelMain"
	label.text = text
	label.position = at
	label.modulate = colour
	ui.add_child(label)
	return label


func make_rect(at: Vector2, size: Vector2, colour: Color, parent: Node = null) -> ColorRect:
	var rect: ColorRect = ColorRect.new()
	rect.position = at
	rect.size = size
	rect.color = colour
	(parent if parent != null else ui).add_child(rect)
	return rect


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
	status_label = make_label("TIME TO COOK!", Vector2(16, 22), false)
	detail_label = make_label("", Vector2(16, 40))

	#--- the campfire and pot, bottom right
	var pot: Vector2 = Vector2(232, 150)
	make_rect(pot + Vector2(-4, 44), Vector2(72, 4), Color(0.35, 0.22, 0.14)) #--- logs
	make_rect(pot + Vector2(10, 36), Vector2(12, 10), Color(0.9, 0.36, 0.19)) #--- flames
	make_rect(pot + Vector2(28, 32), Vector2(10, 14), Color(0.98, 0.62, 0.2))
	make_rect(pot + Vector2(44, 36), Vector2(12, 10), Color(0.9, 0.36, 0.19))
	make_rect(pot, Vector2(64, 34), Color(0.27, 0.29, 0.34)) #--- pot
	make_rect(pot + Vector2(-4, -4), Vector2(72, 5), Color(0.47, 0.49, 0.55)) #--- rim
	pot_stew = make_rect(pot + Vector2(3, 1), Vector2(58, 4), Color(0.84, 0.58, 0.24))
	for i in 3:
		steam.append(make_rect(pot + Vector2(12 + i * 18, -16), Vector2(4, 8), Color(0.87, 0.84, 0.89, 0.8)))


func show_ingredients() -> void:
	if ingredient_count == 0:
		detail_label.text = "NOTHING GATHERED...\nIT WILL BE A THIN SOUP."
		return
	var lines: Array[String] = []
	for ingredient in Pantry.contents:
		lines.append(str(Pantry.contents[ingredient]) + " X " + ingredient)
	detail_label.text = "\n".join(lines.slice(0, 6))


func build_lanes() -> void:
	note_layer = Control.new()
	ui.add_child(note_layer)
	for i in lanes.size():
		var row: float = 112.0 + i * 26.0
		lanes[i]["row"] = row
		var hero_class: Dictionary = HeroClasses.CLASSES[lanes[i]["member"]["class_id"]]
		make_rect(Vector2(16, row + 7), Vector2(196, 2), Color(1, 1, 1, 0.15))
		lanes[i]["ring"] = make_rect(Vector2(RING_X - 8, row), Vector2(16, 16), Color(hero_class["tint"], 0.35))
		make_label(hero_class["name"].left(1), Vector2(RING_X - 3, row + 4), true, hero_class["tint"])
		lanes[i]["note_rects"] = []
		for n in notes.size():
			var note: ColorRect = make_rect(Vector2(400, row + 3), Vector2(10, 10), hero_class["tint"], note_layer)
			lanes[i]["note_rects"].append(note)
		lanes[i]["verdict"] = make_label("", Vector2(RING_X + 14, row - 9), true)
	note_layer.visible = false


#--- game ------------------------------------------------------------------------------------------
func step():
	tick += 1
	animate_pot()
	match phase:
		INTRO:
			if tick == 45:
				status_label.text = "COOK!"
				detail_label.text = "PRESS ATTACK AS EACH NOTE\nREACHES THE RING"
				note_layer.visible = true
				phase = PLAYING
				tick = 0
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
		rect.position.y = 134 - ((tick + i * 9) % 24) * 0.6
		rect.color.a = 0.8 - ((tick + i * 9) % 24) / 30.0
	pot_stew.color = Color(0.84, 0.58, 0.24).lerp(Color(0.95, 0.75, 0.3), abs(sin(tick * 0.2)))


func play_step() -> void:
	#--- a soft tick on every beat so the rhythm can be heard
	if tick >= LEAD_IN_TICKS - BEAT_TICKS * 4 and (tick - LEAD_IN_TICKS) % BEAT_TICKS == 0: Audio.play_sound(global.snd_click)

	for lane in lanes:
		var judged: Array = lane["judged"]
		if lane["member"]["input"].check_attack_pressed():
			#--- judge the nearest note this lane has not dealt with yet
			var best: int = -1
			var best_off: int = 999
			for n in notes.size():
				if judged[n] != 0: continue
				var off: int = abs(notes[n] - tick)
				if off < best_off:
					best_off = off
					best = n
			if best != -1 and best_off <= GOOD_WINDOW:
				if best_off <= PERFECT_WINDOW:
					judged[best] = 2
					points += 2
					show_verdict(lane, "PERFECT", Color(1, 0.9, 0.3))
					Audio.play_sound(global.snd_coin)
				else:
					judged[best] = 1
					points += 1
					show_verdict(lane, "GOOD", Color(0.7, 1, 0.7))
					Audio.play_sound(global.snd_pickup)
		#--- notes that went past unhit
		for n in notes.size():
			if judged[n] == 0 and tick > notes[n] + GOOD_WINDOW:
				judged[n] = -1
				show_verdict(lane, "MISS", Color(1, 0.5, 0.5))
		#--- move the notes
		for n in notes.size():
			var rect: ColorRect = lane["note_rects"][n]
			rect.position.x = RING_X - 5 + (notes[n] - tick) * NOTE_SPEED
			rect.visible = judged[n] == 0 and rect.position.x < 216
		if lane["flash"] > 0:
			lane["flash"] -= 1
			if lane["flash"] == 0: lane["verdict"].text = ""

	if tick > notes[notes.size() - 1] + GOOD_WINDOW + 15: finish_meal()


func show_verdict(lane: Dictionary, text: String, colour: Color) -> void:
	lane["verdict"].text = text
	lane["verdict"].modulate = colour
	lane["flash"] = 12


func any_player_pressed() -> bool:
	for member in Party.members:
		if member["human"] and (member["input"].check_attack_pressed() or member["input"].check_start_pressed()): return true
	return false


func finish_meal() -> void:
	phase = RESULT
	tick = 0
	note_layer.visible = false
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

	#--- a bigger haul makes a bigger meal; an empty pantry still gives one bite each
	var base_heal: float = 1.0 + min(ingredient_count, 9) / 3.0
	heal_amount = max(1, int(round(base_heal * multiplier))) + Party.cooking_bonus
	if ingredient_count == 0: heal_amount = 1

	var dish: String = "THIN SOUP"
	if ingredient_count > 0:
		var main: String = Pantry.main_ingredient()
		dish = main + (" HOTPOT" if Pantry.contents.size() > 1 else " STEW")

	Party.eat(heal_amount)
	Pantry.clear()
	Audio.play_sound(global.snd_chest_open)
	SavingLoading.save_game() #--- the gold banked so far is kept even if the game is closed here

	status_label.text = verdict
	var lines: Array[String] = [dish, "", "EVERYONE RECOVERS " + str(heal_amount) + " HEALTH"]
	for member in Party.members:
		var hero_class: Dictionary = HeroClasses.CLASSES[member["class_id"]]
		if member["hp"] > 0: lines.append(hero_class["name"] + "  " + str(member["hp"]) + "/" + str(member["max_hp"]))
		else: lines.append(hero_class["name"] + "  DOWN")
	lines.append("")
	lines.append("GOLD: " + str(global.money))
	lines.append("")
	lines.append("PRESS ATTACK TO GO DEEPER")
	detail_label.text = "\n".join(lines)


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
