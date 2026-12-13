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
		if hero_class.has("max_mana"):
			members[i]["max_mana"] = hero_class["max_mana"]
			members[i]["mana"] = hero_class["max_mana"]
	set_human(0, keyboard_input)


#--- members and inputs ---------------------------------------------------------------------------
func set_human(index: int, input: HeroInput) -> void:
	members[index]["input"] = input
	members[index]["human"] = true


func set_ai(index: int) -> void:
	members[index]["ai_input"].clear()
	members[index]["input"] = members[index]["ai_input"]
	members[index]["human"] = false


func reset_run() -> void: #--- a new run starts: everyone back to full health
	for member in members:
		var hero_class: Dictionary = HeroClasses.CLASSES[member["class_id"]]
		member["max_hp"] = hero_class["max_hp"]
		member["hp"] = member["max_hp"]
		if hero_class.has("max_mana"):
			member["max_mana"] = hero_class["max_mana"]
			member["mana"] = member["max_mana"]


func refill_resources() -> void: #--- start of a run and after every meal
	for member in members:
		var hero_class: Dictionary = HeroClasses.CLASSES[member["class_id"]]
		if member.has("max_mana"): member["mana"] = member["max_mana"]
		if hero_class.has("quiver"): global.arrows = max(global.arrows, hero_class["quiver"])


const MANA_TRICKLE_TICKS: int = 300 #--- one point of mana back every ten seconds
var mana_tick: int = 0


func trickle_mana() -> void:
	mana_tick += 1
	if mana_tick < MANA_TRICKLE_TICKS: return
	mana_tick = 0
	for member in members:
		if member.has("mana") and member["mana"] < member["max_mana"] and hero_alive(member["index"]): member["mana"] += 1


#--- Testing aid: "-- --demo" makes player 1 wander, jump and attack by itself so a headless/unattended run
#--- exercises movement, combat and the companions.
var demo: bool = "--demo" in OS.get_cmdline_user_args()
var demo_tick: int = 0


func run_demo_input() -> void:
	demo_tick += 1
	if InLevel.is_room("cooking"):
		#--- in the kitchen: tap roughly on the beat
		keyboard_input.is_ai = true
		keyboard_input.ai_held.clear()
		if demo_tick % 15 == 0: keyboard_input.ai_held[&"attack"] = true
		return
	keyboard_input.is_ai = true
	var keys: Dictionary = keyboard_input.ai_held
	keys.clear()
	var phase: int = (demo_tick / 90) % 4
	if phase == 0 or phase == 1: keys[&"right"] = true
	elif phase == 2: keys[&"left"] = true
	if demo_tick % 45 < 8: keys[&"jump"] = true
	if demo_tick % 20 == 0: keys[&"attack"] = true


func step() -> void: #--- once per tick, before any object steps
	update_controllers()
	if demo: run_demo_input()
	if InLevel.is_level(): trickle_mana()
	var lead: GMObject = leader()
	#--- the camera stays on the leader, whoever that currently is
	if lead != null and View.object_following != lead and is_hero(View.object_following):
		View.object_following = lead
	var rank: int = 0
	for member in members:
		if !member["human"]:
			var hero = heroes[member["index"]]
			if is_instance_valid(hero) and !hero.is_queued_for_deletion():
				member["brain"].think(hero, member, lead, rank)
				rank += 1
		member["input"].poll()


func update_controllers() -> void:
	var connected: Array[int] = Input.get_connected_joypads()
	#--- forget controllers that were unplugged
	for pad in claimed_pads.keys():
		if !connected.has(pad):
			set_ai(claimed_pads[pad])
			claimed_pads.erase(pad)
	#--- the join button toggles a controller between "extra player" and "shared with player 1"
	for pad in connected:
		var down: bool = Input.is_joy_button_pressed(pad, JOIN_BUTTON)
		if down and !join_button_was_down.get(pad, false):
			if claimed_pads.has(pad):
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


func resolve() -> GMObject:
	#--- "the player", for old code that only knew one. In order: the hero whose own code is running, the hero
	#--- involved in the collision being handled, the hero nearest to whatever object is asking, the leader.
	if is_instance_valid(current):
		if heroes.has(current): return current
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
	#--- the class resource shown on the HUD (arrows for the archer, mana for the mage); empty for the others
	if member.has("mana"): return str(member["mana"])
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
