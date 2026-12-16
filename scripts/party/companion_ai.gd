class_name CompanionAI
extends RefCounted
#--- Drives a hero nobody is playing. It only ever "presses buttons" on the hero's HeroInput, so companions move
#--- with exactly the same rules as a human player.
#---
#--- Behaviour: stay near the leader, hop over walls and gaps, climb when the leader climbs, hit monsters that come
#--- within reach, and reappear beside the leader if left behind. Companions never use bombs, ropes, shops, items
#--- or the exit door: those stay the players' decisions.

const CLIMBING: int = 14
const TELEPORT_DISTANCE: float = 220.0
const LOST_TICKS: int = 75 #--- about 2.5 seconds off-screen or stuck before catching up

#--- how close a monster must be (pixels, same row) before each attack style swings
const ATTACK_REACH: Dictionary = {"sword": 28.0, "axe": 30.0, "dagger": 18.0, "staff": 18.0, "bow": 110.0, "mattock": 24.0, "machete": 26.0}
const ATTACK_COOLDOWN: Dictionary = {"sword": 14, "axe": 22, "dagger": 9, "staff": 16, "bow": 24, "mattock": 22, "machete": 14}
const BOW_DRAW_TICKS: int = 9 #--- how long a companion holds the bow drawn before loosing

var lost_ticks: int = 0
var jump_hold: int = 0
var attack_cooldown: int = 0
var last_x: float = 0.0
var blocked_ticks: int = 0
var bow_draw: int = 0


func think(hero: GMObject, member: Dictionary, leader: GMObject, rank: int) -> void:
	var keys: Dictionary = member["ai_input"].ai_held
	keys.clear()
	if hero.dead or hero.stunned or !hero.active: return
	if attack_cooldown > 0: attack_cooldown -= 1

	if leader == null or leader == hero:
		fight(hero, keys)
		return

	var to_leader: Vector2 = leader.position - hero.position
	if should_catch_up(hero, to_leader):
		catch_up(hero, leader)
		return

	if fight(hero, keys): return
	follow(hero, leader, to_leader, rank, keys)


func should_catch_up(hero: GMObject, to_leader: Vector2) -> bool:
	if to_leader.length() > TELEPORT_DISTANCE: return true
	var view_left: float = gml.view("xview")
	var view_top: float = gml.view("yview")
	var off_screen: bool = hero.position.x < view_left - 8 or hero.position.x > view_left + gml.view("wview") + 8 \
		or hero.position.y < view_top - 8 or hero.position.y > view_top + gml.view("hview") + 8
	var stuck: bool = blocked_ticks > LOST_TICKS and to_leader.length() > 48
	if off_screen or stuck: lost_ticks += 1
	else: lost_ticks = 0
	return lost_ticks > LOST_TICKS


func catch_up(hero: GMObject, leader: GMObject) -> void:
	#--- only reappear next to a leader who is standing somewhere safe
	if !Collision.is_collision_bottom(1, leader) and leader.state != CLIMBING: return
	gml.instance_create(hero.position.x, hero.position.y, Objects.poof, hero)
	hero.position = leader.position
	hero.x_vel = 0
	hero.y_vel = 0
	hero.fall_timer = 0
	hero.reset_interpolation_this_frame = true
	gml.instance_create(hero.position.x, hero.position.y, Objects.poof, hero)
	lost_ticks = 0
	blocked_ticks = 0


func fight(hero: GMObject, keys: Dictionary) -> bool:
	#--- returns true when this tick was spent on a monster
	var enemy: GMObject = nearest_foe(hero)
	if enemy == null: return false
	var offset: Vector2 = (enemy.position + Vector2(8, 8)) - hero.position
	var style: String = hero.hero_class["attack"]
	if is_instance_valid(hero.hold_item) and hero.hold_item.type == "bow" and global.arrows > 0: style = "bow"
	if is_instance_valid(hero.hold_item) and hero.hold_item.type in ["mattock", "machete"]: style = hero.hold_item.type #--- a held tool replaces the class swing
	if abs(offset.y) > 14 or abs(offset.x) > ATTACK_REACH[style]: return false

	var wants_left: bool = offset.x < 0
	if wants_left != (hero.facing == hero.LEFT):
		keys[&"left" if wants_left else &"right"] = true #--- turn to face it
		return true
	if style == "bow":
		#--- hold the button to draw, let go to loose
		if attack_cooldown == 0:
			bow_draw += 1
			if bow_draw < BOW_DRAW_TICKS: keys[&"attack"] = true
			else:
				bow_draw = 0
				attack_cooldown = ATTACK_COOLDOWN[style]
		return true
	if attack_cooldown == 0 and !hero.whipping:
		keys[&"attack"] = true
		attack_cooldown = ATTACK_COOLDOWN[style]
	return true


func nearest_foe(hero: GMObject) -> GMObject:
	#--- the nearest monster worth hitting. Shopkeepers share the "enemy" group, but one who has not been angered
	#--- is left alone: a single swing at him would turn the whole shop on the party.
	var nearest: GMObject = null
	var nearest_distance: float = INF
	for enemy in gml.get_all_instances("enemy"):
		if !enemy.visible: continue
		if enemy.is_in_group("shopkeeper") and !enemy.angered: continue
		var distance: float = hero.position.distance_squared_to(enemy.position)
		if distance < nearest_distance:
			nearest_distance = distance
			nearest = enemy
	return nearest


func follow(hero: GMObject, leader: GMObject, to_leader: Vector2, rank: int, keys: Dictionary) -> void:
	var keep_distance: float = 14.0 + 12.0 * rank #--- each companion trails a little further back
	var on_ground: bool = Collision.is_collision_bottom(1, hero)
	var climbing: bool = hero.state == CLIMBING

	#--- ladders and ropes: line up with the leader's rope and climb the same way
	if climbing and leader.state != CLIMBING:
		#--- on a rope or ladder the leader is not using: climb down to their level, then let go toward them
		if to_leader.y > 6: keys[&"down"] = true
		else:
			keys[&"jump"] = true
			keys[&"left" if to_leader.x < 0 else &"right"] = true
		return
	if leader.state == CLIMBING:
		if abs(to_leader.x) > 3 and !climbing:
			keys[&"left" if to_leader.x < 0 else &"right"] = true
		if to_leader.y < -6: keys[&"up"] = true
		elif to_leader.y > 6 and climbing: keys[&"down"] = true
		if climbing or abs(to_leader.x) <= 3: return

	var direction: int = 0
	if to_leader.x < -keep_distance: direction = -1
	elif to_leader.x > keep_distance: direction = 1

	if direction != 0:
		keys[&"left" if direction < 0 else &"right"] = true
		if abs(to_leader.x) > 72: keys[&"run"] = true

		#--- not getting anywhere while pushing: there is a wall in the way
		if abs(hero.position.x - last_x) < 0.5: blocked_ticks += 1
		else: blocked_ticks = 0
		var wall_ahead: bool = Collision.is_collision_left(1, hero) if direction < 0 else Collision.is_collision_right(1, hero)
		#--- a gap ahead that the leader is not below: jump it rather than fall in
		var floor_ahead = gml.collision_point(hero.position.x + direction * 12, hero.position.y + 16, "solid", 0, 0)
		var gap_ahead: bool = on_ground and floor_ahead == null and to_leader.y < 24
		if on_ground and (wall_ahead or gap_ahead) and jump_hold == 0: jump_hold = 9
	else:
		blocked_ticks = 0
		#--- right under the leader but they are up a ledge: jump for it
		if on_ground and to_leader.y < -20 and jump_hold == 0 and leader.state != CLIMBING: jump_hold = 9

	if jump_hold > 0:
		jump_hold -= 1
		if jump_hold > 0: keys[&"jump"] = true #--- held for a full-height jump, released on the last tick
	last_x = hero.position.x
