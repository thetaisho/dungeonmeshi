class_name HeroInput
extends RefCounted
#--- One of these per hero. It answers the same questions the old single ControlScripts/Gamepad pair did
#--- (check_left(), check_jump_pressed()...), but for one player's devices only, or for the companion AI.
#---
#--- Human input is read straight from the devices using whatever is bound to each action in the InputMap,
#--- so the in-game rebinding menu keeps working for everyone.

const ACTIONS: Array[StringName] = [&"left", &"right", &"up", &"down", &"jump", &"attack", &"bomb", &"rope",
	&"item", &"flare", &"pay", &"revive", &"run", &"start", &"enter_door", &"switch_hero"]
#--- analogue stick directions count as the matching d-pad direction
const STICK_ALIASES: Dictionary = {&"left": &"stick_left", &"right": &"stick_right", &"up": &"stick_up", &"down": &"stick_down"}
#--- doors open with the "enter door" button, the stick pushed up (as the original input code allowed), or d-pad up
const DOOR_ALIASES: Array[StringName] = [&"stick_up", &"up"]
#--- on a controller the revival team is called with both bumpers held together. The bumpers keep their own actions
#--- (LB cycles the held item, RB enters doors); when the chord completes, the second bumper's press is swallowed.
const REVIVE_CHORD: Array[JoyButton] = [JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER]
const REVIVE_CHORD_SWALLOWS: Array[StringName] = [&"item", &"flare", &"enter_door"]

var use_keyboard: bool = false
var pads: Array[int] = [] #--- joypad device ids this player owns
var is_ai: bool = false
var ai_held: Dictionary = {} #--- action -> bool, written by the companion AI each tick

var held: Dictionary = {}
var pressed: Dictionary = {}
var released: Dictionary = {}
var latched: Dictionary = {} #--- action -> true when a press event arrived since the last poll (so a tap shorter than a tick still counts)
var press_usec: Dictionary = {} #--- action -> Time.get_ticks_usec() of its latest press, for timing-sensitive things like the cooking rhythm game
var chord_held: bool = false
var chord_pressed: bool = false


func _init() -> void:
	for action in ACTIONS:
		held[action] = false
		pressed[action] = false
		released[action] = false
		latched[action] = false
		press_usec[action] = 0


func poll() -> void: #--- once per game tick
	for action in ACTIONS:
		var now: bool = read(action)
		var tapped: bool = latched[action]
		pressed[action] = tapped or (now and !held[action])
		released[action] = !now and held[action]
		held[action] = now
		latched[action] = false
		if pressed[action] and !tapped: press_usec[action] = Time.get_ticks_usec()
	var chord_now: bool = read_revive_chord()
	chord_pressed = chord_now and !chord_held
	chord_held = chord_now


func read_revive_chord() -> bool: #--- every chord button held on one of this player's controllers
	if is_ai: return false
	for pad in pads:
		var all_down: bool = true
		for button in REVIVE_CHORD:
			if !Input.is_joy_button_pressed(pad, button): all_down = false
		if all_down: return true
	return false


#--- Party feeds every input event through here between ticks. Presses are latched so poll() still sees a tap
#--- that was let go before the tick came round, and stamped with the moment they really happened.
func feed_event(event: InputEvent) -> void:
	if is_ai or event.is_echo(): return
	if event is InputEventKey:
		if !use_keyboard: return
	elif event is InputEventJoypadButton or event is InputEventJoypadMotion:
		if !pads.has(event.device): return
	else: return
	for action in ACTIONS:
		if latched[action]: continue
		if event_presses(event, action):
			latched[action] = true
			press_usec[action] = Time.get_ticks_usec()


func event_presses(event: InputEvent, action: StringName) -> bool:
	if InputMap.has_action(action) and event.is_action_pressed(action): return true
	if STICK_ALIASES.has(action) and InputMap.has_action(STICK_ALIASES[action]) and event.is_action_pressed(STICK_ALIASES[action]): return true
	if action == &"enter_door":
		for alias in DOOR_ALIASES:
			if event_presses(event, alias): return true
	return false


func any_pressed() -> bool:
	for action in ACTIONS:
		if pressed[action]: return true
	return false


func clear() -> void:
	for action in ACTIONS:
		held[action] = false
		pressed[action] = false
		released[action] = false
		latched[action] = false
	chord_held = false
	chord_pressed = false
	ai_held.clear()


func read(action: StringName) -> bool:
	if is_ai:
		return ai_held.get(action, false)
	if read_action(action): return true
	if STICK_ALIASES.has(action) and read_action(STICK_ALIASES[action]): return true
	if action == &"enter_door":
		for alias in DOOR_ALIASES:
			if read(alias): return true
	return false


func read_action(action: StringName) -> bool:
	if !InputMap.has_action(action): return false
	var deadzone: float = InputMap.action_get_deadzone(action)
	for event: InputEvent in InputMap.action_get_events(action):
		if event is InputEventKey:
			if !use_keyboard: continue
			if event.physical_keycode != 0:
				if Input.is_physical_key_pressed(event.physical_keycode): return true
			elif event.keycode != 0 and Input.is_key_pressed(event.keycode): return true
		elif event is InputEventJoypadButton:
			for pad in pads:
				if Input.is_joy_button_pressed(pad, event.button_index): return true
		elif event is InputEventJoypadMotion:
			for pad in pads:
				var value: float = Input.get_joy_axis(pad, event.axis)
				if event.axis_value < 0 and value < -deadzone: return true
				if event.axis_value > 0 and value > deadzone: return true
	return false


func consume(action: StringName) -> void: #--- stop a press from being seen twice this tick
	pressed[action] = false


#--- the ControlScripts interface -------------------------------------------------------------
func check_attack() -> bool: return held[&"attack"]
func check_attack_pressed() -> bool: return pressed[&"attack"]
func check_attack_released() -> bool: return released[&"attack"]
func check_bomb_pressed() -> bool: return pressed[&"bomb"]
func check_down() -> bool: return held[&"down"]
func check_down_pressed() -> bool: return pressed[&"down"]
func check_flare_pressed() -> bool: return pressed[&"flare"]
func check_item_pressed() -> bool: return pressed[&"item"]
func check_jump() -> bool: return held[&"jump"]
func check_jump_pressed() -> bool: return pressed[&"jump"]
func check_jump_released() -> bool: return released[&"jump"]
func check_left() -> bool: return held[&"left"]
func check_left_pressed() -> bool: return pressed[&"left"]
func check_left_released() -> bool: return released[&"left"]
func check_pay_pressed() -> bool: return pressed[&"pay"]
func check_revive_pressed() -> bool: return pressed[&"revive"] or chord_pressed #--- LB+RB / V: call the revival team


func consume_revive() -> void:
	consume(&"revive")
	if chord_pressed:
		for action in REVIVE_CHORD_SWALLOWS: consume(action)
	chord_pressed = false
func check_right() -> bool: return held[&"right"]
func check_right_pressed() -> bool: return pressed[&"right"]
func check_right_released() -> bool: return released[&"right"]
func check_rope_pressed() -> bool: return pressed[&"rope"]
func check_start_pressed() -> bool: return pressed[&"start"]
func check_switch_hero_pressed() -> bool: return pressed[&"switch_hero"]
func check_up() -> bool: return held[&"up"]
func check_up_pressed() -> bool: return pressed[&"up"]
func check_enter_door() -> bool: return held[&"enter_door"]


func check_run() -> bool:
	if is_ai: return held[&"run"]
	if GameSettings.auto_run: return !held[&"run"]
	return held[&"run"]
