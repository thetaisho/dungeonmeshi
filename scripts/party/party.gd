extends Node
#--- The adventuring party (autoload "Party").
#---
#--- The game was written for exactly one player object. There are now up to four "player1" objects (heroes)
#--- in a room at once, and this node is what the rest of the game asks about them:
#---   * who the four members are, their health, and whether a human or the companion AI drives each one
#---   * which hero a piece of old single-player code means when it asks for "the player" (see resolve())

const MEMBER_COUNT: int = 4
const JOIN_BUTTON: JoyButton = JOY_BUTTON_BACK #--- press on a spare controller to take over / hand back a companion

#--- objects whose code means "the party as a whole", so they get the leader rather than the nearest hero
const LEADER_OBJECTS: Dictionary = {&"game": true, &"level": true, &"screen": true, &"globals": true, &"music": true,
	&"title": true, &"transition": true, &"cooking": true, &"town": true}

var members: Array[Dictionary] = []
var heroes: Array = [null, null, null, null] #--- the player1 node for each member in the current room, or null
var keyboard_input: HeroInput #--- player 1: keyboard plus every controller nobody else has claimed
var claimed_pads: Dictionary = {} #--- joypad device id -> member index
var join_button_was_down: Dictionary = {}

#--- set by the game loop while it runs an object's code, so resolve() knows who is asking
var current: GMObject = null
var collider: GMObject = null
var spawning_companions: bool = false
var loose_hp: int = 4 #--- used when health is touched while no hero exists (menus, boot)
var dice_bet: int = 0 #--- the party's stake at a dice house (player1.bet reads and writes this)


func _ready() -> void:
	keyboard_input = HeroInput.new()
	keyboard_input.use_keyboard = true
	for i in MEMBER_COUNT:
		var hero_class: Dictionary = HeroClasses.CLASSES[HeroClasses.ORDER[i]]
		var ai_input: HeroInput = HeroInput.new()
		ai_input.is_ai = true
		members.append({
			"index": i,
			"class_id": HeroClasses.ORDER[i],
			"hp": hero_class["max_hp"],
			"max_hp": hero_class["max_hp"],
			"input": ai_input,
			"ai_input": ai_input,
			"human": false,
			"brain": CompanionAI.new(),
		})
	set_human(0, keyboard_input)


func _input(event: InputEvent) -> void:
	#--- inputs are read once per tick; this catches presses that come and go between ticks (see HeroInput.feed_event)
	for member in members:
		if member["human"]: member["input"].feed_event(event)


#--- members and inputs ---------------------------------------------------------------------------
func set_human(index: int, input: HeroInput) -> void:
	members[index]["input"] = input
	members[index]["human"] = true


func set_ai(index: int) -> void:
	members[index]["ai_input"].clear()
	members[index]["input"] = members[index]["ai_input"]
	members[index]["human"] = false


#--- town upgrades -------------------------------------------------------------------------------
#--- Permanent, saved with the game. "level" is how many times each has been bought. Prices climb steeply: level n
#--- costs price * (1 + 2 + ... + n), so the first level of anything is affordable after a good run or two and the
#--- last one is a long-term goal.
const UPGRADES: Dictionary = {
	&"smithy": {"name": "SMITHY", "sign": "SMITH", "effect": "+1 MAX HEALTH FOR EVERYONE", "price": 10000, "max_level": 4},
	&"fletcher": {"name": "FLETCHER", "sign": "ARROW", "effect": "+4 ARROWS IN THE QUIVER", "price": 5000, "max_level": 4},
	&"magic": {"name": "MAGIC SCHOOL", "sign": "MAGIC", "effect": "+2 STARTING BOMBS", "price": 8000, "max_level": 4},
	&"outfitter": {"name": "OUTFITTER", "sign": "PACKS", "effect": "+1 STARTING BOMB AND ROPE", "price": 6000, "max_level": 4},
	&"kitchen": {"name": "KITCHENWARE", "sign": "POTS", "effect": "MEALS HEAL +1", "price": 15000, "max_level": 2},
}
var upgrades: Dictionary = {&"smithy": 0, &"fletcher": 0, &"magic": 0, &"outfitter": 0, &"kitchen": 0}


func upgrade_price(id: StringName) -> int: #--- 1x, 3x, 6x, 10x the base price
	var level: int = upgrades[id] + 1
	return UPGRADES[id]["price"] * level * (level + 1) / 2


func can_buy_upgrade(id: StringName) -> bool:
	return upgrades[id] < UPGRADES[id]["max_level"] and global.money >= upgrade_price(id)


func buy_upgrade(id: StringName) -> bool:
	if !can_buy_upgrade(id): return false
	global.money -= upgrade_price(id)
	upgrades[id] += 1
	if id == &"outfitter": #--- supplies for the run about to start
		global.bombs += 1
		global.rope += 1
	if id == &"magic": global.bombs += 2 #--- likewise; Marcille's throws make them sticky
	reset_run() #--- in town everyone is rested, so the new maximums apply at once
	refill_resources()
	SavingLoading.save_game()
	return true


#--- town supplies: bought outright for the next run only, a bundle at a time ---------------------
const SUPPLIES: Dictionary = {
	&"ropes": {"name": "ROPE MAKER", "item": "ROPES", "amount": 3, "price": 1500},
	&"bombs": {"name": "BOMB SHOP", "item": "BOMBS", "amount": 3, "price": 2500},
}
const SUPPLY_CAP: int = 99 #--- the most a hero can carry (see player1)
var supplies_bought: Dictionary = {&"ropes": 0, &"bombs": 0} #--- extra for the next run; added by scr_clear_globals


func supply_count(id: StringName) -> int: #--- how many the party will set off with
	return global.rope if id == &"ropes" else global.bombs


func can_buy_supply(id: StringName) -> bool:
	return global.money >= SUPPLIES[id]["price"] and supply_count(id) + SUPPLIES[id]["amount"] <= SUPPLY_CAP


func buy_supply(id: StringName) -> bool:
	if !can_buy_supply(id): return false
	var amount: int = SUPPLIES[id]["amount"]
	global.money -= SUPPLIES[id]["price"]
	supplies_bought[id] += amount
	if id == &"ropes": global.rope += amount
	else: global.bombs += amount
	SavingLoading.save_game()
	return true


func use_bought_supplies() -> void: #--- a run has started with them: the next one starts without
	for id in supplies_bought: supplies_bought[id] = 0


#--- saving --------------------------------------------------------------------------------------
#--- Gold is saved a second after it last changed, as well as on quit: when the game runs from the editor, stopping
#--- it kills the process without a quit notification, so saving only on close would lose a run's takings.
const AUTOSAVE_DELAY: int = 30
var saved_money: int = 0 #--- the gold in the save file
var unsaved_ticks: int = 0
var autosave: bool = !("--autostart" in OS.get_cmdline_user_args()) #--- test launches leave the real save alone


func autosave_gold() -> void:
	if !autosave or global.money == saved_money:
		unsaved_ticks = 0
		return
	unsaved_ticks += 1
	if unsaved_ticks >= AUTOSAVE_DELAY: SavingLoading.save_game()


func save_data() -> Dictionary:
	saved_money = global.money
	unsaved_ticks = 0
	var saved: Dictionary = {"gold": global.money}
	for id in upgrades: saved[String(id)] = upgrades[id]
	for id in supplies_bought: saved["bought_" + String(id)] = supplies_bought[id]
	return saved


func load_data(saved: Dictionary) -> void: #--- tolerant of older saves that have none of this
	global.money = int(saved.get("gold", 0))
	saved_money = global.money
	for id in upgrades: upgrades[id] = int(saved.get(String(id), 0))
	for id in supplies_bought: supplies_bought[id] = int(saved.get("bought_" + String(id), 0))
	reset_run()


#--- revival -------------------------------------------------------------------------------------
#--- During a run the party can pay a revival team to bring back everyone who has fallen. The price is counted
#--- per run for the whole party: half the gold for the first call, all of it for the second, and after that the
#--- team stops coming for the rest of the run.
#--- When a run ends with the party wiped out, getting everyone back on their feet costs a fifth of the gold.
const REVIVAL_OFFER_TICKS: int = 300 #--- the offer stays open for ten seconds after a death
const MAX_REVIVAL_CALLS: int = 2
const END_OF_RUN_FEE: float = 0.2
var revival_calls_this_run: int = 0
var revival_offer_ticks: int = 0
var last_run_fee: int = -1 #--- shown once on the hub after a failed run


func revival_price() -> int:
	if revival_calls_this_run == 0: return int(ceil(global.money * 0.5))
	return global.money


func can_call_revival() -> bool:
	if PortalLink.is_party(): return false #--- in a Portals Party round a fall counts
	return revival_calls_this_run < MAX_REVIVAL_CALLS and global.money > 0


func revival_offer_title() -> String: #--- the offer's first line, here and on the game-over screen
	if revival_calls_this_run == MAX_REVIVAL_CALLS - 1: return "LAST REVIVAL: CALL THE TEAM?"
	return "CALL THE REVIVAL TEAM?"


func hero_fell(index: int) -> void: #--- called by a hero as it dies
	PortalLink.note_fell(index)
	if can_call_revival(): revival_offer_ticks = REVIVAL_OFFER_TICKS
	#--- a player whose hero is down takes over a companion who is still standing (in a Portals Party round,
	#--- only a spare one: a hero a party player or party CPU is on stays theirs)
	if !members[index]["human"]: return
	for other in members:
		if other["human"] or !hero_alive(other["index"]) or PortalLink.is_seated(other["index"]): continue
		move_control(index, other["index"])
		if !borrowed_from.has(members[other["index"]]["input"]): borrowed_from[members[other["index"]]["input"]] = index
		return


var borrowed_from: Dictionary = {} #--- a player's input -> the member index of the hero they chose and lost


func move_control(from_index: int, to_index: int) -> void:
	var input: HeroInput = members[from_index]["input"]
	for pad in claimed_pads:
		if claimed_pads[pad] == from_index: claimed_pads[pad] = to_index
	set_ai(from_index)
	set_human(to_index, input)


func return_borrowed_heroes() -> void: #--- after a revival everyone goes back to their own hero
	for member in members:
		if !member["human"] or !borrowed_from.has(member["input"]): continue
		var home: int = borrowed_from[member["input"]]
		if home != member["index"] and !members[home]["human"]: move_control(member["index"], home)
	borrowed_from.clear()


func update_revival_offer() -> void:
	if revival_offer_ticks <= 0: return
	if !all_dead(): revival_offer_ticks -= 1 #--- a wiped-out party keeps the offer until the game-over screen is left
	if !InLevel.is_level() or !can_call_revival() or fallen_heroes().is_empty():
		revival_offer_ticks = 0
		return
	global.message = revival_offer_title()
	global.message2 = "PRESS " + revive_button_name() + ": " + str(revival_price()) + " GOLD"
	global.message_timer = 2
	for member in members:
		if member["human"] and member["input"].check_revive_pressed():
			member["input"].consume_revive()
			call_revival()
			return


func revive_button_name() -> String: #--- both bumpers on a controller (HeroInput.REVIVE_CHORD), V on the keyboard (the "revive" action)
	if global.gamepad_on: return "LB+RB"
	for event: InputEvent in InputMap.action_get_events(&"revive"):
		if event is InputEventKey: return ButtonNames.get_key_name(event.physical_keycode)
	return "V"


func fallen_heroes() -> Array:
	var fallen: Array = []
	for hero in heroes:
		if is_instance_valid(hero) and !hero.is_queued_for_deletion() and hero.dead: fallen.append(hero)
	return fallen


func call_revival() -> void:
	var fallen: Array = fallen_heroes()
	if fallen.is_empty() or !can_call_revival(): return
	var wiped_out: bool = all_dead()
	global.money -= revival_price()
	revival_calls_this_run += 1
	revival_offer_ticks = 0
	var lead: GMObject = leader()
	for hero in fallen:
		#--- back beside a hero who is still standing, or where they fell if nobody is
		var spot: Vector2 = hero.position if wiped_out else lead.position
		hero.revive_at(spot, int(ceil(hero.member["max_hp"] / 2.0)))
	return_borrowed_heroes()
	if wiped_out:
		#--- the game-over screen had started: put the level back on its feet
		global.draw_hud = true
		var game = gml.get_instance("game")
		if game != null:
			game.draw_status = 0
			game.money_count = 0
		Audio.start_music()
	global.message = "THE REVIVAL TEAM ARRIVES!"
	global.message2 = "GOLD LEFT: " + str(global.money)
	if revival_calls_this_run >= MAX_REVIVAL_CALLS: global.message2 = "NO MORE REVIVALS THIS RUN"
	global.message_timer = 120
	Audio.play_sound(global.snd_teleport)


func return_fee() -> int: #--- what settle_failed_run will take; shown on the game-over screen
	return int(ceil(global.money * END_OF_RUN_FEE))


func settle_failed_run() -> void:
	#--- the whole party went down and nobody was called: reviving them back in town costs a share of the gold
	last_run_fee = return_fee()
	global.money -= last_run_fee
	if demo: print("[demo] run failed: fee=", last_run_fee, " gold left=", global.money)


func reset_run() -> void: #--- a new run starts: everyone back to full health
	return_borrowed_heroes()
	revival_calls_this_run = 0
	revival_offer_ticks = 0
	cooking_bonus = upgrades[&"kitchen"]
	for member in members:
		var hero_class: Dictionary = HeroClasses.CLASSES[member["class_id"]]
		member["max_hp"] = hero_class["max_hp"] + upgrades[&"smithy"]
		member["hp"] = member["max_hp"]
		member["carry"] = "" #--- a new run starts with each class's own tool


func refill_resources() -> void: #--- start of a run and after every meal
	for member in members:
		var hero_class: Dictionary = HeroClasses.CLASSES[member["class_id"]]
		if hero_class.has("quiver"): global.arrows = max(global.arrows, hero_class["quiver"] + 4 * upgrades[&"fletcher"])


#--- Testing aid: "-- --demo" makes player 1 wander, jump and attack by itself so a headless/unattended run
#--- exercises movement, combat and the companions.
var demo: bool = "--demo" in OS.get_cmdline_user_args()
var demo_tick: int = 0


var demo_second_player: HeroInput = null


func run_demo_input() -> void:
	demo_tick += 1
	for arg in OS.get_cmdline_user_args():
		#--- "--shots=EVERY,DIR": save a screenshot every EVERY ticks into DIR, to look at an unattended run afterwards
		if !arg.begins_with("--shots="): continue
		var parts: PackedStringArray = arg.trim_prefix("--shots=").split(",", true, 1)
		if parts.size() == 2 and demo_tick % max(1, int(parts[0])) == 0:
			get_viewport().get_texture().get_image().save_png(parts[1].path_join("shot_%05d.png" % demo_tick))
	if "--demo-split" in OS.get_cmdline_user_args() and InLevel.is_level():
		if demo_second_player == null:
			demo_second_player = HeroInput.new()
			demo_second_player.is_ai = true
			set_human(2, demo_second_player)
		demo_second_player.ai_held.clear()
		demo_second_player.ai_held[&"left"] = true
		if demo_tick % 30 < 8: demo_second_player.ai_held[&"jump"] = true
		if demo_tick == 200 and is_instance_valid(heroes[2]) and is_instance_valid(heroes[0]):
			heroes[2].position = heroes[0].position + Vector2(-120, 330 if heroes[0].position.y < 270 else -330) #--- put them well out of view to show the arrow
			heroes[2].invincible = 600
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if "--demo-soak" in args:
		run_soak()
		return
	if demo_tick % 15 == 0 and "--demo-door" in args:
		var h = heroes[0]
		print("[demo] tick=", demo_tick, " room=", gml.room_get_name(), " hero=", h.position if is_instance_valid(h) else null, " sprite=", h.sprite_index if is_instance_valid(h) else "", " game_start=", global.game_start, " level=", global.curr_level)
	if "--demo-door" in args and InLevel.is_room("title"):
		keyboard_input.is_ai = true
		keyboard_input.ai_held.clear()
		var hub_hero = heroes[0]
		if is_instance_valid(hub_hero):
			if hub_hero.position.x > 394: keyboard_input.ai_held[&"left"] = true
			else: keyboard_input.ai_held[&"enter_door"] = true
		return
	if "--demo-door" in args and InLevel.is_room("town"):
		#--- walk to the crypt door and go in
		keyboard_input.is_ai = true
		keyboard_input.ai_held.clear()
		var town = gml.get_instance("town")
		if demo_tick > 60 and town != null:
			var h = heroes[0]
			if !is_instance_valid(h): return
			if h.position.x > town.crypt_x + 3: keyboard_input.ai_held[&"left"] = true
			elif h.position.x < town.crypt_x - 3: keyboard_input.ai_held[&"right"] = true
			else: keyboard_input.ai_held[&"enter_door"] = true
		return
	if InLevel.is_room("town"):
		#--- walk the street and try every door
		keyboard_input.is_ai = true
		keyboard_input.ai_held.clear()
		keyboard_input.ai_held[&"right"] = true
		if demo_tick % 6 == 0: keyboard_input.ai_held[&"up"] = true
		return
	if "--demo-revive" in OS.get_cmdline_user_args() and InLevel.is_level():
		#--- scripted check of the revival prices: one hero falls, call (half); everyone falls, call (all, the last);
		#--- gold is found again and everyone falls: no offer this time, so the run ends
		keyboard_input.is_ai = true
		keyboard_input.ai_held.clear()
		if demo_tick == 60: global.money = 1000
		if demo_tick == 100: members[1]["hp"] = 0
		if demo_tick == 260: for member in members: member["hp"] = 0
		if demo_tick == 400: global.money = 2000
		if demo_tick == 420: for member in members: member["hp"] = 0
		if demo_tick in [160, 330, 430]: keyboard_input.ai_held[&"revive"] = true #--- (the press at 430 must do nothing)
		if demo_tick in [99, 159, 162, 329, 332, 419, 425, 435]:
			print("[demo] tick=", demo_tick, " gold=", global.money, " calls=", revival_calls_this_run, " offer=", revival_offer_ticks, " hp=", members.map(func(m): return m["hp"]), " dead=", heroes.map(func(h): return is_instance_valid(h) and h.dead), " humans=", members.map(func(m): return m["human"]))
		if demo_tick > 500 and demo_tick % 10 == 0: keyboard_input.ai_held[&"attack"] = true
		if demo_tick % 50 == 0 and demo_tick > 500: print("[demo] tick=", demo_tick, " room=", gml.room_get_name(), " gold=", global.money)
		return
	if InLevel.is_room("cooking"):
		#--- in the kitchen: the cooking room plays along with its own song
		keyboard_input.is_ai = true
		keyboard_input.ai_held.clear()
		if gml.instance_exists("cooking"): gml.get_instance("cooking").demo_play(keyboard_input.ai_held)
		return
	keyboard_input.is_ai = true
	var keys: Dictionary = keyboard_input.ai_held
	keys.clear()
	var phase: int = (demo_tick / 90) % 4
	if phase == 0 or phase == 1: keys[&"right"] = true
	elif phase == 2: keys[&"left"] = true
	if demo_tick % 45 < 8: keys[&"jump"] = true
	if demo_tick % 20 == 0: keys[&"attack"] = true
	if "--demo-switch" in args and demo_tick % 100 == 50: #--- change hero every few seconds
		keys[&"switch_hero"] = true
		print("[demo] tick=", demo_tick, " switch from=", members.map(func(m): return m["human"]))


#--- "-- --demo --demo-soak": an unattended run through many floors to shake out errors. In each level the
#--- leader wanders and fights for a while, then is put at the exit (on some floors carrying a gold idol) and
#--- walks out; every fourth floor nobody is protected, so deaths, game over and the town get covered too.
var soak_room: String = ""
var soak_room_tick: int = 0
var soak_floors: int = 0
var soak_dead_seen: Array = [false, false, false, false]


func run_soak() -> void:
	keyboard_input.is_ai = true
	var keys: Dictionary = keyboard_input.ai_held
	keys.clear()
	if global.current_room != soak_room:
		soak_room = global.current_room
		soak_room_tick = 0
		if InLevel.is_level(): soak_floors += 1
		print("[soak] tick=", demo_tick, " room=", soak_room, " level=", global.curr_level, " floors=", soak_floors, " gold=", global.money)
	soak_room_tick += 1
	var hero = leader()
	if soak_room_tick == 10 and InLevel.is_level(): #--- what each hero arrived holding (carried over from the last floor)
		print("[soak] held on arrival: level=", global.curr_level, " ", heroes.map(func(h): return h.pickup_item_type if is_instance_valid(h) and h.hold_item != null else "-"))
	if InLevel.is_room("title"):
		if is_instance_valid(hero):
			if hero.position.x > 394: keys[&"left"] = true
			else: keys[&"enter_door"] = true
		return
	if InLevel.is_room("town"):
		var town = gml.get_instance("town")
		if soak_room_tick > 60 and town != null and is_instance_valid(hero):
			if hero.position.x > town.crypt_x + 3: keys[&"left"] = true
			elif hero.position.x < town.crypt_x - 3: keys[&"right"] = true
			else: keys[&"enter_door"] = true
		return
	if InLevel.is_room("cooking"):
		var cooking = gml.get_instance("cooking")
		for arg in OS.get_cmdline_user_args(): #--- "--soak-start=N": after the first meal, skip ahead to floor N
			if arg.begins_with("--soak-start=") and soak_floors == 1 and global.curr_level < int(arg.trim_prefix("--soak-start=")):
				global.curr_level = int(arg.trim_prefix("--soak-start="))
		if cooking != null:
			#--- the song follows the wall clock, but a --fixed-fps run is faster than real time: tie it to ticks
			if cooking.phase == cooking.PLAYING: cooking.song_start_usec = Time.get_ticks_usec() - int(cooking.tick * 1000000.0 / 30.0)
			cooking.demo_play(keys)
			if cooking.phase == cooking.RESULT and soak_room_tick % 10 == 0: keys[&"attack"] = true
		return
	if !InLevel.is_level():
		if soak_room_tick % 30 == 0: keys[&"attack"] = true #--- press through any other screen
		return
	for i in MEMBER_COUNT:
		var h = heroes[i]
		if is_instance_valid(h) and h.dead and !soak_dead_seen[i]:
			print("[soak] hero ", i, " died: level=", global.curr_level, " pos=", h.position, " room_h=", gml.room_height, " sprite=", h.sprite_index, " leader=", h == hero)
		soak_dead_seen[i] = is_instance_valid(h) and h.dead
	var protect: bool = soak_floors % 4 != 0
	if protect:
		for h in heroes:
			if is_instance_valid(h): h.invincible = max(h.invincible, 30)
	if soak_room_tick % 600 == 0:
		print("[soak] level status: level=", global.curr_level, " hero=", hero.position if is_instance_valid(hero) else null, " dead=", hero.dead if is_instance_valid(hero) else null, " all_dead=", all_dead(), " hp=", members.map(func(m): return m["hp"]), " exit=", gml.get_instance("exit") != null)
	if all_dead():
		if soak_room_tick % 20 == 0: keys[&"attack"] = true #--- through the game-over screen
		return
	if !is_instance_valid(hero) or hero.dead: return
	var wander_ticks: int = 300 if protect else 900
	if soak_room_tick < wander_ticks:
		var phase: int = (soak_room_tick / 70) % 4
		if phase < 2: keys[&"right"] = true
		elif phase == 2: keys[&"left"] = true
		if soak_room_tick % 37 < 8: keys[&"jump"] = true
		if soak_room_tick % 13 == 0 and soak_room_tick < wander_ticks - 40: keys[&"attack"] = true
		if soak_room_tick == wander_ticks - 20 and soak_floors == 1 and "--soak-carry" in OS.get_cmdline_user_args():
			for h in all_heroes(): #--- "--soak-carry": everyone swaps their tool for a shotgun, to check it comes along
				if is_instance_valid(h.hold_item):
					h.hold_item.held = false #--- a held item being destroyed empties "the player's" hands (item.destroy)
					gml.instance_destroy(h.hold_item)
				h.hold_item = gml.instance_create(h.position.x, h.position.y, Objects.shotgun, h)
				h.hold_item.held = true
				h.pickup_item_type = "shotgun"
		if soak_room_tick % 157 == 0: keys[&"bomb"] = true
		if soak_room_tick % 211 == 0: keys[&"rope"] = true
		return
	var exit = gml.get_instance("exit")
	if exit == null: return
	if soak_room_tick == wander_ticks:
		hero.position = exit.position + Vector2(8, 8)
		hero.x_vel = 0
		hero.y_vel = 0
		if soak_floors % 2 == 0 and hero.hold_item == null:
			var idol = gml.instance_create(hero.position.x, hero.position.y, Objects.gold_idol, hero)
			idol.trigger = false
			idol.held = true
			hero.hold_item = idol
			hero.pickup_item_type = idol.type
	if soak_room_tick % 4 < 2: keys[&"enter_door"] = true
	if soak_room_tick == wander_ticks + 150:
		print("[soak] stuck at exit: level=", global.curr_level, " hero=", hero.position, " exit=", exit.position, " sprite=", hero.sprite_index, " state=", hero.state)


func run_pause_aid() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if !arg.begins_with("--pause-at="): continue
		var parts: PackedStringArray = arg.trim_prefix("--pause-at=").split(",")
		if demo_tick != int(parts[0]): continue
		var hud = get_tree().get_first_node_in_group("hud")
		if hud == null:
			print("[demo] no hud to pause")
			return
		hud.pause_handling.pause_handling()
		if parts.size() > 1 and parts[1] == "credits": hud.pause_handling.new_pause_menu.open_credits()


func step() -> void: #--- once per tick, before any object steps
	update_controllers()
	if demo: run_pause_aid()
	if demo: run_demo_input()
	var lead: GMObject = leader()
	update_camera()
	var rank: int = 0
	for member in members:
		if !member["human"]:
			var hero = heroes[member["index"]]
			if is_instance_valid(hero) and !hero.is_queued_for_deletion():
				member["brain"].think(hero, member, lead, rank)
				rank += 1
		member["input"].poll()
	update_revival_offer()
	update_hero_select()
	if tag_ticks > 0: tag_ticks -= 1
	autosave_gold()


#--- camera ------------------------------------------------------------------------------------------
const MIN_ZOOM: float = 0.7 #--- how far the view pulls back for spread-out players; beyond this they become edge arrows
const ZOOM_MARGIN: Vector2 = Vector2(28, 28) #--- room kept around the furthest player


func camera_hero() -> GMObject:
	#--- the camera belongs to whoever is playing Laios; if nobody is (or he has fallen), to the leading player
	var laios = heroes[0]
	if members[0]["human"] and is_instance_valid(laios) and !laios.is_queued_for_deletion() and !laios.dead: return laios
	return leader()


func update_camera() -> void:
	var focus: GMObject = camera_hero()
	if focus == null:
		View.target_zoom = View.room_zoom
		return
	var follows_party: bool = is_hero(View.object_following) or (View.object_following == null and InLevel.is_room("town"))
	if View.object_following != focus and follows_party: View.object_following = focus
	if View.room_zoom < 1.0: #--- the room has set its own zoom
		View.target_zoom = View.room_zoom
		return
	#--- pull back just enough to keep the other players in view, up to a limit
	var half_screen: Vector2 = Vector2(160 + View.half_offset, 120)
	var wanted: float = 1.0
	for member in members:
		if !member["human"]: continue
		var hero = heroes[member["index"]]
		if hero == focus or !is_instance_valid(hero) or hero.is_queued_for_deletion() or hero.dead: continue
		var reach: Vector2 = (hero.position - focus.position).abs() + ZOOM_MARGIN
		wanted = min(wanted, half_screen.x / reach.x, half_screen.y / reach.y)
	View.target_zoom = clamp(wanted, MIN_ZOOM, 1.0)


#--- hero select -------------------------------------------------------------------------------------
#--- A player presses CHANGE HERO (R3 / Tab) to step to the next hero nobody else is playing: in the hub, in town
#--- and during a run, where only heroes still standing can be picked. In the hub and town ITEM does it too, as it
#--- always has. Name tags float over the heroes while choosing (see scenes/ui/party_tags.gd).
const TAG_TICKS_ON_ARRIVAL: int = 120 #--- tags show this long when the party enters a room in the dungeon
const TAG_TICKS_ON_SWITCH: int = 90 #--- and this long after anyone changes hero there
var tag_ticks: int = 0


func show_tags() -> bool:
	return tag_ticks > 0 or InLevel.is_room("title") or InLevel.is_room("town")


func update_hero_select() -> void:
	var in_hub: bool = InLevel.is_room("title") or InLevel.is_room("town")
	if !in_hub and !InLevel.is_level(): return
	for member in members.duplicate():
		if !member["human"]: continue
		var input: HeroInput = member["input"]
		if !input.check_switch_hero_pressed() and !(in_hub and input.check_item_pressed()): continue
		input.consume(&"switch_hero")
		if in_hub: input.consume(&"item")
		switch_to_next_hero(member["index"])


func switch_to_next_hero(index: int) -> bool:
	for step in range(1, MEMBER_COUNT):
		var other: Dictionary = members[(index + step) % MEMBER_COUNT]
		if other["human"] or PortalLink.is_seated(other["index"]): continue
		var hero = heroes[other["index"]]
		if !is_instance_valid(hero) or hero.is_queued_for_deletion() or hero.dead: continue
		move_control(index, other["index"])
		gml.instance_create(hero.position.x, hero.position.y, Objects.poof, hero)
		global.message = "NOW PLAYING " + HeroClasses.CLASSES[other["class_id"]]["name"]
		global.message2 = ""
		global.message_timer = 60
		tag_ticks = TAG_TICKS_ON_SWITCH
		Audio.play_sound(global.snd_pickup)
		return true
	return false #--- everyone else is taken or down


func switch_button_name() -> String:
	if global.gamepad_on: return str(ButtonNames.get_button_name(GameSettings.controller_switch_hero))
	return ButtonNames.get_key_name(GameSettings.keyboard_switch_hero)


func hero_select_hint() -> String:
	return "CHANGE HERO: " + switch_button_name()


func player_number(index: int) -> int: #--- 1 for the keyboard player, then 2, 3, 4 for extra controllers in pad order
	var input: HeroInput = members[index]["input"]
	if !members[index]["human"]: return 0
	if input == keyboard_input: return 1
	var pads: Array = claimed_pads.keys()
	pads.sort()
	for n in pads.size():
		if members[claimed_pads[pads[n]]]["input"] == input: return n + 2
	return 0


func update_controllers() -> void:
	var connected: Array[int] = Input.get_connected_joypads()
	#--- forget controllers that were unplugged
	for pad in claimed_pads.keys():
		if !connected.has(pad):
			set_ai(claimed_pads[pad])
			PortalLink.pad_lost(claimed_pads[pad]) #--- a Portals Party player gets it back with BACK
			claimed_pads.erase(pad)
	#--- the join button toggles a controller between "extra player" and "shared with player 1"
	for pad in connected:
		var down: bool = Input.is_joy_button_pressed(pad, JOIN_BUTTON)
		if down and !join_button_was_down.get(pad, false):
			if PortalLink.is_party():
				PortalLink.claim_pad(pad) #--- in a Portals Party round BACK only hands a party player their controller
			elif claimed_pads.has(pad):
				set_ai(claimed_pads[pad])
				claimed_pads.erase(pad)
			else:
				var free_member: int = first_ai_member()
				if free_member != -1:
					var input: HeroInput = HeroInput.new()
					input.pads = [pad]
					set_human(free_member, input)
					claimed_pads[pad] = free_member
		join_button_was_down[pad] = down
	keyboard_input.pads.clear()
	for pad in connected:
		if !claimed_pads.has(pad): keyboard_input.pads.append(pad)


func first_ai_member() -> int:
	for member in members:
		if !member["human"] and hero_alive(member["index"]): return member["index"]
	for member in members:
		if !member["human"]: return member["index"]
	return -1


#--- heroes in the room ---------------------------------------------------------------------------
func register_hero(hero: GMObject) -> int:
	#--- called from player1.create(). The first hero made in a room is the room's own player object; it then
	#--- brings the other three in beside it.
	for i in MEMBER_COUNT:
		if !is_instance_valid(heroes[i]) or heroes[i].is_queued_for_deletion():
			heroes[i] = hero
			return i
	return -1


func spawn_companions(first_hero: GMObject) -> void:
	if spawning_companions: return
	spawning_companions = true
	if InLevel.is_level(): tag_ticks = TAG_TICKS_ON_ARRIVAL #--- a new floor: remind everyone who is who
	for i in MEMBER_COUNT:
		if !is_instance_valid(heroes[i]) or heroes[i].is_queued_for_deletion():
			var companion: GMObject = gml.instance_create(first_hero.position.x, first_hero.position.y, Objects.player1, first_hero)
			companion.facing = first_hero.facing
	spawning_companions = false


func hero_index(hero: Object) -> int:
	return heroes.find(hero)


func is_hero(object) -> bool:
	return is_instance_valid(object) and heroes.has(object)


func hero_alive(index: int) -> bool:
	var hero = heroes[index]
	return is_instance_valid(hero) and !hero.dead


func living_heroes() -> Array:
	var result: Array = []
	for hero in heroes:
		if is_instance_valid(hero) and !hero.dead: result.append(hero)
	return result


func all_heroes() -> Array:
	var result: Array = []
	for hero in heroes:
		if is_instance_valid(hero) and !hero.is_queued_for_deletion(): result.append(hero)
	return result


func all_dead() -> bool:
	for hero in heroes:
		if is_instance_valid(hero) and !hero.dead: return false
	return true


func leader() -> GMObject:
	#--- the hero the camera, HUD and "party-wide" code follow: a living human-controlled hero if there is one
	var fallback: GMObject = null
	var any: GMObject = null
	for i in MEMBER_COUNT:
		var hero = heroes[i]
		if !is_instance_valid(hero) or hero.is_queued_for_deletion(): continue
		if any == null: any = hero
		if hero.dead: continue
		if members[i]["human"]: return hero
		if fallback == null: fallback = hero
	return fallback if fallback != null else any


func nearest(from: Vector2, living_only: bool = true) -> GMObject:
	var best: GMObject = null
	var best_distance: float = INF
	for hero in heroes:
		if !is_instance_valid(hero) or hero.is_queued_for_deletion(): continue
		if living_only and hero.dead: continue
		var distance: float = from.distance_squared_to(hero.position)
		if distance < best_distance:
			best_distance = distance
			best = hero
	if best == null and living_only: return nearest(from, false)
	return best


func holder_of(obj) -> GMObject: #--- the hero carrying obj, if any
	for hero in heroes:
		if is_instance_valid(hero) and !hero.is_queued_for_deletion() and hero.hold_item == obj: return hero
	return null


func resolve() -> GMObject:
	#--- "the player", for old code that only knew one. In order: the hero whose own code is running, the hero
	#--- involved in the collision being handled, the hero nearest to whatever object is asking, the leader.
	#--- A carried object always means the hero carrying it (not whoever made it, and not whoever walks closest).
	if is_instance_valid(current):
		if heroes.has(current): return current
		var holder: GMObject = holder_of(current)
		if holder != null: return holder
		if is_instance_valid(current.hero_owner) and heroes.has(current.hero_owner): return current.hero_owner
		if is_instance_valid(collider) and heroes.has(collider): return collider
		if !LEADER_OBJECTS.has(current.object_name):
			var near: GMObject = nearest(current.position)
			if near != null: return near
	return leader()


#--- health ---------------------------------------------------------------------------------------
#--- global.plife reads and writes go through these, so the hundred-odd places that damage "the player"
#--- now damage whichever hero resolve() picks.
func get_context_hp() -> int:
	var index: int = heroes.find(resolve())
	if index == -1: return loose_hp
	return members[index]["hp"]


func set_context_hp(value: int) -> void:
	var index: int = heroes.find(resolve())
	if index == -1:
		loose_hp = value
		return
	members[index]["hp"] = value


func resource_text(member: Dictionary) -> String:
	#--- the class resource shown on the HUD (arrows for the archer); empty for the others
	if HeroClasses.CLASSES[member["class_id"]].has("quiver"): return str(global.arrows)
	return ""


var cooking_bonus: int = 0 #--- extra health per meal, bought in town


func eat(amount: int) -> void:
	#--- everyone still standing recovers; class resources are topped up
	for member in members:
		if member["hp"] > 0: member["hp"] = min(member["hp"] + amount, member["max_hp"])
	refill_resources()


func hp_of(hero: Object) -> int:
	var index: int = heroes.find(hero)
	if index == -1: return 0
	return members[index]["hp"]
