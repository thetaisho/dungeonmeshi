extends RemoteTransform2D
class_name SmoothMotion

@onready var physics_ticks: int = Engine.get_physics_ticks_per_second()
@onready var parent: GMObject = get_parent().get_parent()
var current_pos: Vector2 = Vector2.ZERO
var last_pos: Vector2 = Vector2.ZERO
var diff: Vector2 = Vector2.ZERO
var sprite: AnimatedSprite2D
var waiting_for_reset: bool = false
var fixed_delta: float = 0.0333333333
var tween: Tween
static var paused: bool = false
@export var alt_remote_path: NodePath


func _ready() -> void:
	if parent.object_name == "arrow": #--- making an exception so that rotation works properly
		update_rotation = false

	set_process(false)
	set_sprite()
	set_initial_position()
	
	SignalBus.fps_setting_changed.connect(set_initial_position)


func update_sprite_during_tick() -> void: #--- called in gm_loop once per tick
	set_process(false)
	if GameSettings.smooth_motion:
		if sprite.scale.x == -1:
			scale.x = -1
		else:
			if parent.object_name != "arrow_trap_test":
				scale.x = 1
		
		if parent.global_position.is_equal_approx(current_pos):
			last_pos = current_pos
			position = sprite.global_position
		else:
			last_pos = current_pos
			current_pos = parent.global_position
			
			if !waiting_for_reset and !paused:
				start_sprite_movement_tween()
		
		waiting_for_reset = false


#--- glide from where the sprite is now to the object's new position over one tick.
#--- (this used to create a new Tween per moving object per tick)
var glide_from: Vector2
var glide_elapsed: float = 0.0


func start_sprite_movement_tween() -> void:
	glide_from = position
	glide_elapsed = 0.0
	set_process(true)


func _process(delta: float) -> void:
	if paused: return
	glide_elapsed += delta
	if glide_elapsed >= fixed_delta:
		position = current_pos
		set_process(false)
	else:
		position = glide_from.lerp(current_pos, glide_elapsed / fixed_delta)


func set_sprite():
	remote_path = "../../Sprite"
	if alt_remote_path: remote_path = alt_remote_path
	sprite = get_node(remote_path)


func set_initial_position():
	position = parent.global_position
	parent.animated_sprite_node.global_position = parent.global_position
	last_pos = position
	current_pos = position
	scale.x = 1
	waiting_for_reset = true


func reset_position(passed_position: Vector2 = Vector2.ZERO):
	#--- disabled the check below to fix issue with player position being offset when spawning in at 30 fps
	#--- ideally, the game should not use any part of the interpolation system when running at 30 fps
	#--- but this does fix the issue and seems to have no side effects
	
	#if GameSettings.smooth_motion:
		if passed_position:
			position = passed_position
		else:
			position = sprite.global_position
			waiting_for_reset = true
