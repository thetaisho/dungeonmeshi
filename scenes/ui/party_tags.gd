extends Node2D
#--- Name tags over the heroes while players are choosing who to play (see Party.show_tags): always in the hub and
#--- in town, and for a few seconds on each new floor and after anyone changes hero. A hero a player can switch to
#--- shows its name in its own colour; a hero someone is playing shows "P1 LAIOS" and so on in white. Tags that would
#--- overlap (the party bunches up) are stacked upwards.

const FONT: Font = preload("res://fonts/small_font.png")
const FONT_SIZE: int = 8
const HEAD_ABOVE: float = 10.0 #--- world pixels from a hero's position up to just over its head
const PAD: Vector2 = Vector2(2, 1)
const BACKING: Color = Color(0.05, 0.06, 0.08, 0.7)

#--- what was drawn last: [text, colour, top-left] per tag. The canvas is only redrawn when this changes.
var tags: Array = []


func _process(_delta: float) -> void:
	var now: Array = build_tags()
	if now != tags:
		tags = now
		queue_redraw()


func build_tags() -> Array:
	var result: Array = []
	if View.viewport == null or !Party.show_tags(): return result
	var hud = get_parent()
	if hud != null and "pause_handling" in hud and hud.pause_handling != null and hud.pause_handling.paused: return result
	var screen: Vector2 = View.viewport.get_visible_rect().size
	var placed: Array[Rect2] = []
	var heroes: Array = []
	for member in Party.members:
		var hero = Party.heroes[member["index"]]
		if !is_instance_valid(hero) or hero.is_queued_for_deletion() or hero.dead: continue
		heroes.append([member, hero])
	heroes.sort_custom(func(a, b): return a[1].position.x < b[1].position.x) #--- stack left to right, steadily
	for pair in heroes:
		var member: Dictionary = pair[0]
		var hero = pair[1]
		var hero_class: Dictionary = HeroClasses.CLASSES[member["class_id"]]
		var text: String = hero_class["name"]
		var colour: Color = hero_class["tint"]
		if member["human"]:
			var number: int = Party.player_number(member["index"])
			text = ("P" + str(number) + " " if number > 0 else "") + text
			colour = Color.WHITE
		var head: Vector2 = View.world_to_screen(hero.position - Vector2(0, HEAD_ABOVE))
		if head.x < 0 or head.x > screen.x or head.y < 0 or head.y > screen.y: continue #--- off screen: the arrows cover it
		var size: Vector2 = Vector2(FONT.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x, FONT_SIZE) + PAD * 2
		var box: Rect2 = Rect2(Vector2(round(head.x - size.x / 2), round(head.y - size.y)), size)
		box.position.x = clamp(box.position.x, 1, screen.x - size.x - 1)
		var moved: bool = true
		while moved:
			moved = false
			for other in placed:
				if box.intersects(other):
					box.position.y = other.position.y - size.y - 1
					moved = true
		placed.append(box)
		result.append([text, colour, box])
	return result


func _draw() -> void:
	for tag in tags:
		var box: Rect2 = tag[2]
		draw_rect(box, BACKING)
		draw_string(FONT, box.position + Vector2(PAD.x, PAD.y + FONT_SIZE - 1), tag[0], HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, tag[1])
