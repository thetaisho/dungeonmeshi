extends Node
class_name GameSettings

static var default_setting_values: Dictionary = {
	#--- graphics
	"window_scale" : 5,
	"high_detail" : true,
	"vsync" : true,
	"fullscreen" : true,
	"frame_rate" : 60, #--- 0 (uncapped) used to be the default and let a 320x240 game render 1000+ fps when vsync was not applied
	"show_fps" : false,
	"force_integer_scaling" : false,
	
	#--- sound
	"sfx_volume" : 5,
	"music_volume" : 5,
	"master_volume" : 5,
	
	#--- gameplay
	"auto_run" : false,
	"rumble" : 1,
	"screen_shake" : 2,
	
	#--- HUD/UI
	"display_fps" : false,
	"new_pause_menu" : true,
	
	#--- controls (controller)
	"controller_attack" : [JOY_BUTTON_X, 0],
	"controller_run" : [JOY_AXIS_TRIGGER_RIGHT, 1],
	"controller_jump" : [JOY_BUTTON_A, 0],
	"controller_bomb" : [JOY_BUTTON_B, 0],
	"controller_rope" : [JOY_BUTTON_Y, 0],
	"controller_pay" : [JOY_BUTTON_RIGHT_SHOULDER, 0],
	"controller_item" : [JOY_BUTTON_LEFT_SHOULDER, 0],
	"controller_enter_door" : [JOY_BUTTON_DPAD_UP, 0],
	"controller_left" : [JOY_BUTTON_DPAD_LEFT, 0],
	"controller_right" : [JOY_BUTTON_DPAD_RIGHT, 0],
	"controller_up" : [JOY_BUTTON_DPAD_UP, 0],
	"controller_down" : [JOY_BUTTON_DPAD_DOWN, 0],
	"controller_start" : [JOY_BUTTON_START, 0],
	
	#--- controls (keyboard)
	"keyboard_attack" : KEY_X,
	"keyboard_run" : KEY_SHIFT,
	"keyboard_jump" : KEY_Z,
	"keyboard_bomb" : KEY_C,
	"keyboard_rope" : KEY_S,
	"keyboard_pay" : KEY_P,
	"keyboard_item" : KEY_C,
	"keyboard_enter_door" : KEY_UP,
	"keyboard_left" : KEY_LEFT,
	"keyboard_right" : KEY_RIGHT,
	"keyboard_up" : KEY_UP,
	"keyboard_down" : KEY_DOWN,
	"keyboard_start" : KEY_ESCAPE
}

#--- graphics
static var smooth_motion: bool = true
static var high_detail: bool = true
static var vsync: bool = false:
	set(value):
		vsync = value
		if value == true:
			DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED)
		else:
			DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		apply_frame_rate_cap() #--- "uncapped" is only safe while vsync limits it
		
static var fullscreen: bool = false:
	set(value):
		fullscreen = value
		if value == true:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		else:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
			GameInitialization.initalize_window()

static var frame_rate: int = 60:
	set(value):
		frame_rate = value
		apply_frame_rate_cap()

		if value == 30: smooth_motion = false
		else: smooth_motion = true
		SignalBus.emit_signal("fps_setting_changed")


#--- the game only simulates 30 ticks a second, so drawing far beyond the screen's refresh rate is wasted work.
#--- "uncapped" (0) is left to vsync; when vsync is off (or not applied, e.g. when the game is embedded in the
#--- editor) it is held to the screen's refresh rate instead of being truly unlimited.
static var window_focused: bool = true


static func effective_max_fps() -> int:
	if !window_focused: return 30 #--- in the background: keep the machine free for whatever has focus
	if frame_rate > 0: return frame_rate
	if vsync: return 0
	var refresh: float = DisplayServer.screen_get_refresh_rate()
	return int(round(refresh)) if refresh > 0 else 144


static func apply_frame_rate_cap() -> void:
	Engine.max_fps = effective_max_fps()


static var window_scale: int = 5:
	set(value):
		window_scale = value
		GameInitialization.pixel_scale_factor = value
		if !fullscreen: GameInitialization.initalize_window()


static var show_fps: bool = false:
	set(value):
		show_fps = value
		SignalBus.emit_signal("show_fps", value)


static var force_integer_scaling: bool = false:
	set(value):
		force_integer_scaling = value
		GameInitialization.set_window_scale_stretch_mode()
		

#--- audio
const volume_levels_linear: PackedFloat32Array = [0, 0.2, 0.4, 0.6, 0.8, 1]
static var sfx_volume: int = 5:
	set(value):
		sfx_volume = value
		handle_bus_volume(2, value)

static var music_volume: int = 5:
	set(value):
		music_volume = value
		handle_bus_volume(1, value)
		
static var master_volume: int = 5:
	set(value):
		master_volume = value
		handle_bus_volume(0, value, -18)


static func handle_bus_volume(bus_idx: int, value: int, volume_db_offset: float = 0):
	AudioServer.set_bus_volume_linear(bus_idx, volume_levels_linear[value])
	if volume_db_offset:
		AudioServer.set_bus_volume_db(bus_idx, AudioServer.get_bus_volume_db(bus_idx) + volume_db_offset)

#--- gameplay
static var auto_run: bool = false:
	set(value):
		auto_run = value
static var rumble: int = 1:
	set(value):
		rumble = value
static var screen_shake: int = 2:
	set(value):
		screen_shake = value
		

#--- HUD/UI
static var display_fps: bool = false
static var new_pause_menu: bool = true

#--- controls
#--- for controller, first value is button, second is input type. 0 = JoyButton, 1 = JoyAxis
static var controller_attack: PackedInt32Array = [JOY_BUTTON_X, 0]
static var controller_run: PackedInt32Array = [JOY_AXIS_TRIGGER_RIGHT, 1]
static var controller_jump: PackedInt32Array = [JOY_BUTTON_A, 0]
static var controller_bomb: PackedInt32Array = [JOY_BUTTON_B, 0]
static var controller_rope: PackedInt32Array = [JOY_BUTTON_Y, 0]
static var controller_pay: PackedInt32Array = [JOY_BUTTON_RIGHT_SHOULDER, 0]
static var controller_item: PackedInt32Array = [JOY_BUTTON_LEFT_SHOULDER, 0]
static var controller_enter_door: PackedInt32Array = [JOY_BUTTON_RIGHT_SHOULDER, 0]
static var controller_left: PackedInt32Array = [JOY_BUTTON_DPAD_LEFT, 0]
static var controller_right: PackedInt32Array = [JOY_BUTTON_DPAD_RIGHT, 0]
static var controller_up: PackedInt32Array = [JOY_BUTTON_DPAD_UP, 0]
static var controller_down: PackedInt32Array = [JOY_BUTTON_DPAD_DOWN, 0]
static var controller_start: PackedInt32Array = [JOY_BUTTON_START, 0]
#--- change hero: a button nothing else uses (RB already enters doors). Fixed, not in the rebinding menu, so not saved.
static var controller_switch_hero: PackedInt32Array = [JOY_BUTTON_RIGHT_STICK, 0]

static var keyboard_attack: Key = KEY_X
static var keyboard_run: Key = KEY_SHIFT
static var keyboard_jump: Key = KEY_Z
static var keyboard_bomb: Key = KEY_C
static var keyboard_rope: Key = KEY_S
static var keyboard_pay: Key = KEY_P
static var keyboard_item: Key = KEY_C
static var keyboard_enter_door: Key = KEY_UP
static var keyboard_left: Key = KEY_LEFT
static var keyboard_right: Key = KEY_RIGHT
static var keyboard_up: Key = KEY_UP
static var keyboard_down: Key = KEY_DOWN
static var keyboard_start: Key = KEY_ESCAPE
static var keyboard_switch_hero: Key = KEY_TAB


static func get_screen_shake_value() -> int:
	var values: PackedInt32Array = [0, 1, 3, 5]
	return values[screen_shake]


static func start_controller_rumble(duration: float = 0.3) -> void:
	var values: PackedVector2Array = [Vector2(0.0, 0.0), Vector2(0.3, 0.3), Vector2(0.6, 0.6), Vector2(0.9, 0.9)]
	Input.start_joy_vibration(0, values[rumble].x, values[rumble].y, duration)
