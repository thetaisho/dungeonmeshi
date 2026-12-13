extends Node2D
#--- Edge-of-screen arrows for heroes the camera cannot see. The camera stays on Laios's player and zooms out a
#--- little when other players wander; anyone further away than that is shown as an arrow in their colour,
#--- pointing the way to them.

const EDGE_INSET: float = 12.0
const ARROW_LENGTH: float = 9.0
const ARROW_HALF_WIDTH: float = 6.0
const FONT: Font = preload("res://fonts/small_font.png")

#--- what was drawn last: [shape, tint, letter, letter position] per arrow. The canvas is only redrawn when this
#--- changes, instead of every rendered frame.
var arrows: Array = []


func _process(_delta: float) -> void:
	var now: Array = build_arrows()
	if now != arrows:
		arrows = now
		queue_redraw()


func build_arrows() -> Array:
	var result: Array = []
	if View.viewport == null: return result
	var screen: Vector2 = View.viewport.get_visible_rect().size
	var centre: Vector2 = screen / 2
	for member in Party.members:
		var hero = Party.heroes[member["index"]]
		if !is_instance_valid(hero) or hero.is_queued_for_deletion() or hero.dead: continue
		var at: Vector2 = View.world_to_screen(hero.position)
		if at.x >= 0 and at.x <= screen.x and at.y >= 0 and at.y <= screen.y: continue #--- on screen: no arrow needed
		var hero_class: Dictionary = HeroClasses.CLASSES[member["class_id"]]
		var direction: Vector2 = (at - centre).normalized()
		var tip: Vector2 = at.clamp(Vector2(EDGE_INSET, EDGE_INSET), screen - Vector2(EDGE_INSET, EDGE_INSET))
		var back: Vector2 = tip - direction * ARROW_LENGTH
		var side: Vector2 = direction.orthogonal() * ARROW_HALF_WIDTH
		var shape: PackedVector2Array = [tip + direction * 3, back + side, back - side]
		#--- the hero's initial sits just behind the arrow
		var letter_at: Vector2 = (back - direction * 8).clamp(Vector2(4, 10), screen - Vector2(10, 4))
		result.append([shape, hero_class["tint"], hero_class["name"].left(1), letter_at])
	return result


func _draw() -> void:
	for arrow in arrows:
		var shape: PackedVector2Array = arrow[0]
		draw_colored_polygon(shape, arrow[1])
		draw_polyline([shape[0], shape[1], shape[2], shape[0]], Color.BLACK, 1.0)
		draw_string(FONT, arrow[3] + Vector2(-3, 3), arrow[2], HORIZONTAL_ALIGNMENT_LEFT, -1, 8, arrow[1])
