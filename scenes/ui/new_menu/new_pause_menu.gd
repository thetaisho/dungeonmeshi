extends Control

@onready var resume_game: Button = $PauseScreen/MarginContainer2/VBoxContainer/ResumeGame
@onready var end_adventure: Button = $PauseScreen/MarginContainer2/VBoxContainer/EndAdventure
@onready var exit_game: Button = $PauseScreen/MarginContainer2/VBoxContainer/ExitGame
@onready var background: ColorRect = $Background
@onready var pause_screen: VBoxContainer = $PauseScreen
@onready var settings: VBoxContainer = $Settings
@onready var graphics: VBoxContainer = $Graphics
@onready var audio: VBoxContainer = $Audio
@onready var gameplay: VBoxContainer = $Gameplay
@onready var controller_config: VBoxContainer = $ControllerConfig
@onready var keyboard_config: VBoxContainer = $KeyboardConfig
@onready var game_modes: VBoxContainer = $GameModes
@onready var viewport: Viewport = get_viewport()
@onready var arrow_left: TextureRect = %ArrowLeft
@onready var arrow_right: TextureRect = %ArrowRight
@onready var money: Label = $PauseScreen/MarginContainer/HBoxContainer/VBoxContainer/Money
@onready var kills: Label = $PauseScreen/MarginContainer/HBoxContainer/VBoxContainer/Kills
@onready var saves: Label = $PauseScreen/MarginContainer/HBoxContainer/VBoxContainer/Saves
@onready var level: Label = $PauseScreen/MarginContainer/HBoxContainer/VBoxContainer2/Level
@onready var depth: Label = $PauseScreen/MarginContainer/HBoxContainer/VBoxContainer2/Depth
@onready var time: Label = $PauseScreen/MarginContainer/HBoxContainer/VBoxContainer2/Time
var current_menu_screen: VBoxContainer

var room: StringName


func _ready() -> void:
	SignalBus.connect("menu_screen_change_requested", _handle_menu_screen_change)
	room = gml.room_get_name()
	end_adventure.hide()
	exit_game.connect("pressed", _exit_game_pressed)
	build_map_panel()
	build_credits_screen()


#--- the dungeon map (left side of the pause screen) ---------------------------------------------
const MAP_PANEL_WIDTH: float = 190.0
var map_window: Control #--- clips the map; the picture scrolls inside it to keep the marker in view
var map_picture: TextureRect
var map_marker: TextureRect
var map_scale: float = 1.0
var marker_target: Vector2 = Vector2.ZERO
var marker_position: Vector2 = Vector2.ZERO
var marker_placed: bool = false
var map_credit: Label


func build_map_panel() -> void:
	map_window = Control.new()
	map_window.clip_contents = true
	map_window.position = Vector2(4, 4)
	map_window.size = Vector2(MAP_PANEL_WIDTH, 232)
	map_window.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(map_window)
	move_child(map_window, background.get_index() + 1)
	map_picture = TextureRect.new()
	map_picture.texture = load(DungeonMap.MAP_TEXTURE)
	map_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	map_scale = MAP_PANEL_WIDTH / map_picture.texture.get_width()
	map_picture.size = Vector2(map_picture.texture.get_size()) * map_scale
	map_picture.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	map_picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map_window.add_child(map_picture)
	map_marker = TextureRect.new()
	map_marker.texture = load(DungeonMap.MARKER_TEXTURE)
	map_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map_picture.add_child(map_marker)
	#--- the pause menu itself moves over to make room
	pause_screen.anchor_left = (MAP_PANEL_WIDTH + 8) / 426.0
	pause_screen.offset_left = 0


func update_map() -> void:
	var room_name: String = gml.room_get_name()
	var depth_in_level: float = 0.0
	var hero = Party.leader()
	if hero != null and InLevel.is_level(): depth_in_level = hero.position.y / max(float(gml.room_height), 1.0)
	marker_target = DungeonMap.point_for(room_name, global.curr_level, depth_in_level) * map_picture.size
	if !marker_placed:
		marker_position = marker_target
		marker_placed = true


func _process(delta: float) -> void:
	if !visible or map_picture == null: return
	#--- the marker glides to where the party is now, with a small bob so it is easy to spot
	marker_position = marker_position.lerp(marker_target, min(1.0, delta * 4.0))
	var bob: float = sin(Time.get_ticks_msec() / 200.0) * 1.5
	map_marker.position = marker_position - map_marker.texture.get_size() / 2 + Vector2(0, bob)
	#--- scroll the picture so the marker stays inside the window
	var wanted: float = map_window.size.y / 2 - marker_position.y
	map_picture.position.y = clamp(wanted, map_window.size.y - map_picture.size.y, 0.0)
	if credits_screen != null and credits_screen.visible: scroll_credits(delta)


#--- credits ------------------------------------------------------------------------------------
@onready var credits_screen: VBoxContainer = $Credits
@onready var credits_window: Control = $Credits/Window
@onready var credits_text: Label = $Credits/Window/Text
@onready var credits_back: Button = $Credits/Back
var credits_scroll: float = 0.0


func build_credits_screen() -> void:
	#--- (the screen and its button on the pause list are in the scene; the words come from CreditsData)
	credits_text.text = CreditsData.as_text()
	credits_back.pressed.connect(func(): _handle_menu_screen_change(credits_screen, pause_screen, false))


func open_credits() -> void:
	_handle_menu_screen_change(pause_screen, credits_screen)


func scroll_credits(delta: float) -> void:
	#--- rolls slowly and starts again from the top when it runs out
	credits_scroll += delta * 14.0
	var travel: float = credits_text.size.y + credits_window.size.y
	if credits_scroll > travel: credits_scroll = 0.0
	credits_text.position.y = credits_window.size.y * 0.6 - credits_scroll


func _input(event: InputEvent) -> void:
	if visible:
		if Input.is_action_just_pressed("ui_back"):
			if current_menu_screen and current_menu_screen.previous_menu_screen:
				_handle_menu_screen_change(current_menu_screen, current_menu_screen.previous_menu_screen, false)
			else:
				SignalBus.emit_signal("game_unpaused")
				viewport.set_input_as_handled()


func set_default_focus():
	resume_game.grab_focus()


func _exit_game_pressed():
	gml.game_end()


func set_initial_pause_visibility() -> void:
	self.show()
	background.show()
	pause_screen.show()
	#--- every pause opens on the first screen, so "back" from here unpauses
	current_menu_screen = pause_screen
	pause_screen.previous_menu_screen = null
	map_window.show()
	credits_screen.hide()
	update_map()
	settings.hide()
	graphics.hide()
	audio.hide()
	gameplay.hide()
	controller_config.hide()
	keyboard_config.hide()
	game_modes.hide()


func _handle_menu_screen_change(requesting_screen, next_screen, set_prev_screen: bool = true) -> void:
	next_screen.display_menu_screen()
	requesting_screen.hide()
	current_menu_screen = next_screen
	if set_prev_screen:
		next_screen.previous_menu_screen = requesting_screen
	
	arrow_left.hide()
	arrow_right.hide()
	map_window.visible = next_screen == pause_screen #--- the map belongs to the first pause screen only
	if next_screen == credits_screen: credits_scroll = 0.0


func update_game_status_text() -> void:
	if InLevel.is_level(): end_adventure.show() #--- only shows "end adventure" option when in a level
	var status_lines: Array[Label] = [money, kills, saves, level, depth, time]
	
	var player1 = gml.get_instance("player1")
	
	var py: float = player1.position.y if player1 != null else 0.0
	
	#--- the strip is narrow now that the map shares the screen: where the party is, and its gold
	for line in status_lines: line.text = ""
	if (InLevel.is_level()):
		level.text = DungeonMap.area_name(global.curr_level)
		depth.text = "LEVEL " + str(global.curr_level)
		time.text = "GOLD: " + str(global.money)
	else:
		time.text = "GOLD: " + str(global.money)
		if InLevel.is_room("town"): level.text = "THE VILLAGE"
		elif InLevel.is_room("title"): level.text = "THE DUNGEON ENTRANCE"
