class_name CompanionAI
extends RefCounted
#--- Drives a hero nobody is playing. It only ever "presses buttons" on the hero's HeroInput, so companions move
#--- with exactly the same rules as a human player.
#---
#--- Behaviour: stay near the leader, hop over walls and gaps, climb when the leader climbs, hit monsters that come
#--- within reach, and reappear beside the leader if left behind. Companions never use bombs, ropes, shops, items
#--- or the exit door: those stay the players' decisions.
#---
#--- Self-preservation: before stepping off a ledge or jumping, a companion looks at what it would land on. It will
#--- not drop onto spikes or lava, into a bottomless pit, or far enough to die of the fall (judged against its own
#--- health); it jumps across if there is floor within reach, and otherwise waits at the edge until it is counted as
#--- stuck and reappears beside the leader. It will not jump while spikes are underfoot or where it would come down,
#--- and when already falling toward a hazard it steers for the nearest safe column.

const CLIMBING: int = 14
const TELEPORT_DISTANCE: float = 220.0
const LOST_TICKS: int = 75 #--- about 2.5 seconds off-screen or stuck before catching up

#--- how close a monster must be (pixels, same row) before each attack style swings
const ATTACK_REACH: Dictionary = {"sword": 28.0, "axe": 30.0, "dagger": 18.0, "staff": 18.0, "bow": 110.0, "mattock": 24.0, "machete": 26.0}
const ATTACK_COOLDOWN: Dictionary = {"sword": 14, "axe": 22, "dagger": 9, "staff": 16, "bow": 24, "mattock": 22, "machete": 14}
const BOW_DRAW_TICKS: int = 9 #--- how long a companion holds the bow drawn before loosing

#--- hazard sense
const TILE: float = 16.0
const SCAN_ROWS: int = 40 #--- how many tiles down a companion looks before calling a drop bottomless
const JUMP_TILES: int = 3 #--- the widest gap (in tiles) a companion trusts itself to clear with a running jump
#--- the player's fall-damage thresholds (player1.gd, LONG DROP): ticks spent falling -> damage on landing
const FALL_HURT_TICKS: int = 16
const FALL_BAD_TICKS: int = 32
const FALL_DEADLY_TICKS: int = 48
const MAX_FALL_SPEED: float = 10.0 #--- player1 y_vel_limit
const FALL_GRAVITY: float = 1.0 #--- player1 grav: added to y_vel each tick in the air

var lost_ticks: int = 0
var jump_hold: int = 0
var attack_cooldown: int = 0
var last_x: float = 0.0
var blocked_ticks: int = 0
var bow_draw: int = 0
var steer: int = 0 #--- mid-air dodge direction, re-chosen every few ticks
var steer_ticks: int = 0


func think(hero: GMObject, member: Dictionary, leader: GMObject, rank: int) -> void:
	var keys: Dictionary = member["ai_input"].ai_held
	keys.clear()
	if hero.dead or hero.stunned or !hero.active: return
	if attack_cooldown > 0: attack_cooldown -= 1
	if dodge_in_air(hero, member, keys): return

	if leader == null or leader == hero:
		fight(hero, keys)
		return

	var to_leader: Vector2 = leader.position - hero.position
	if should_catch_up(hero, to_leader):
		catch_up(hero, leader)
		return

	if fight(hero, keys): return
	follow(hero, member, leader, to_leader, rank, keys)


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


func follow(hero: GMObject, member: Dictionary, leader: GMObject, to_leader: Vector2, rank: int, keys: Dictionary) -> void:
	var keep_distance: float = 14.0 + 12.0 * rank #--- each companion trails a little further back
	var on_ground: bool = Collision.is_collision_bottom(1, hero)
	var climbing: bool = hero.state == CLIMBING
	var hp: int = member["hp"]

	#--- ladders and ropes: line up with the leader's rope and climb the same way
	if climbing and leader.state != CLIMBING:
		#--- on a rope or ladder the leader is not using: climb down to their level, then let go toward them
		if to_leader.y > 6: keys[&"down"] = true
		else:
			var away: int = -1 if to_leader.x < 0 else 1
			#--- only let go if what is below the spot it would drop to is survivable
			if drop_is_safe(scan_drop(hero.position.x + away * TILE, feet_of(hero)), hp):
				keys[&"jump"] = true
				keys[&"left" if away < 0 else &"right"] = true
			else: blocked_ticks += 1 #--- hang on; counts toward reappearing beside the leader
		return
	if leader.state == CLIMBING:
		if abs(to_leader.x) > 3 and !climbing:
			var toward: int = -1 if to_leader.x < 0 else 1
			if on_ground and !edge_is_safe(hero, toward, hp): blocked_ticks += 1
			else: keys[&"left" if toward < 0 else &"right"] = true
		if to_leader.y < -6: keys[&"up"] = true
		elif to_leader.y > 6 and climbing: keys[&"down"] = true
		if climbing or abs(to_leader.x) <= 3: return

	var direction: int = 0
	if to_leader.x < -keep_distance: direction = -1
	elif to_leader.x > keep_distance: direction = 1

	if direction != 0:
		var run: bool = abs(to_leader.x) > 72

		#--- not getting anywhere while pushing: there is a wall in the way
		if abs(hero.position.x - last_x) < 0.5: blocked_ticks += 1
		else: blocked_ticks = 0
		var wall_ahead: bool = Collision.is_collision_left(1, hero) if direction < 0 else Collision.is_collision_right(1, hero)
		var edge_x: float = hero.position.x + direction * 12
		var floor_ahead: bool = has_floor(edge_x, hero.position.y + 16)

		if on_ground and !floor_ahead and jump_hold == 0:
			#--- at an edge: look at what is down there before going any further
			var below: Dictionary = scan_drop(edge_x, feet_of(hero))
			var safe_drop: bool = drop_is_safe(below, hp)
			var leader_below: bool = to_leader.y >= 24
			if leader_below and safe_drop: pass #--- step off after the leader
			elif !leader_below and (safe_drop or gap_landing(hero, direction) > 0):
				jump_hold = 9 #--- jump the gap rather than fall in
				run = run or !safe_drop
			else:
				hold_back(hero, direction, keys) #--- nowhere safe to go: wait here
				last_x = hero.position.x
				return
		elif on_ground and floor_ahead and run and !edge_is_safe(hero, direction, hp, 1):
			run = false #--- a deadly edge is coming up: walk, so there is time to stop at it
		elif on_ground and wall_ahead and jump_hold == 0:
			if jump_is_safe(hero, direction): jump_hold = 9
			else:
				hold_back(hero, direction, keys) #--- spikes on top of the wall or underfoot
				last_x = hero.position.x
				return

		keys[&"left" if direction < 0 else &"right"] = true
		if run: keys[&"run"] = true
	else:
		blocked_ticks = 0
		#--- right under the leader but they are up a ledge: jump for it
		if on_ground and to_leader.y < -20 and jump_hold == 0 and leader.state != CLIMBING and jump_is_safe(hero, 0):
			jump_hold = 9

	if jump_hold > 0:
		jump_hold -= 1
		if jump_hold > 0: keys[&"jump"] = true #--- held for a full-height jump, released on the last tick
	last_x = hero.position.x


#--- hazards -----------------------------------------------------------------------------------------

func feet_of(hero: GMObject) -> float:
	return hero.position.y + 8 #--- collision bounds are -8..+8


func has_floor(x: float, y: float) -> bool:
	return gml.collision_point(x, y, "solid", 0, 0) != null or gml.collision_point(x, y, "platform", 0, 0) != null


func scan_drop(x: float, feet: float) -> Dictionary:
	#--- what a body dropping down this column lands on: "drop" in pixels, and "hazard" is one of
	#--- &"" (plain floor), &"spikes", &"lava", &"water" (breaks any fall) or &"pit" (nothing within SCAN_ROWS)
	for row in SCAN_ROWS:
		var top: float = feet + row * TILE
		var bottom: float = top + TILE - 1
		if gml.collision_rectangle(x - 4, top, x + 4, bottom, "lava", 0, 0): return {"drop": row * TILE, "hazard": &"lava"}
		if gml.collision_rectangle(x - 4, top, x + 4, bottom, "spikes", 0, 0): return {"drop": row * TILE, "hazard": &"spikes"}
		if gml.collision_rectangle(x - 4, top, x + 4, bottom, "water", 0, 0): return {"drop": row * TILE, "hazard": &"water"}
		if gml.collision_rectangle(x - 4, top, x + 4, bottom, "solid", 0, 0) \
			or gml.collision_rectangle(x - 4, top, x + 4, bottom, "platform", 0, 0):
			return {"drop": row * TILE, "hazard": &""}
	return {"drop": SCAN_ROWS * TILE, "hazard": &"pit"}


func fall_ticks(drop: float) -> int:
	#--- how many ticks the player's fall timer runs while dropping this far (gravity 1, capped at 10 px a tick)
	var speed: float = 0.0
	var fallen: float = 0.0
	var ticks: int = 0
	while fallen < drop:
		speed = min(speed + FALL_GRAVITY, MAX_FALL_SPEED)
		fallen += speed
		ticks += 1
	return ticks


func fall_damage(drop: float) -> int:
	var ticks: int = fall_ticks(drop)
	if ticks > FALL_DEADLY_TICKS: return 10
	if ticks > FALL_BAD_TICKS: return 2
	if ticks > FALL_HURT_TICKS: return 1
	return 0


func drop_is_safe(below: Dictionary, hp: int) -> bool:
	match below["hazard"]:
		&"spikes", &"lava", &"pit": return false
		&"water": return true
	return fall_damage(below["drop"]) < hp


func edge_is_safe(hero: GMObject, direction: int, hp: int, tiles_ahead: int = 0) -> bool:
	#--- true unless the ground runs out within tiles_ahead tiles in this direction onto a drop that would kill
	for step in tiles_ahead + 1:
		var x: float = hero.position.x + direction * (12 + step * TILE)
		if has_floor(x, hero.position.y + 16): continue
		return drop_is_safe(scan_drop(x, feet_of(hero)), hp)
	return true


func gap_landing(hero: GMObject, direction: int) -> float:
	#--- distance to the far side of the gap ahead, if a running jump can reach floor at about this height with
	#--- nothing nasty on it; 0 when there is no such landing
	for step in range(1, JUMP_TILES + 1):
		var x: float = hero.position.x + direction * (12 + step * TILE)
		var below: Dictionary = scan_drop(x, feet_of(hero))
		if below["hazard"] == &"" and below["drop"] <= TILE: return step * TILE
		if gml.collision_rectangle(x - 4, hero.position.y - 8, x + 4, hero.position.y + 7, "solid", 0, 0): return 0.0 #--- a wall, not a gap
	return 0.0


func jump_is_safe(hero: GMObject, direction: int) -> bool:
	#--- a jump lands back underfoot or a couple of tiles ahead (on top of a wall it is hopping): no spikes there
	var near: float = hero.position.x - 6 * (direction if direction != 0 else 1)
	var far: float = hero.position.x + 40 * direction if direction != 0 else hero.position.x + 6
	return gml.collision_rectangle(min(near, far), hero.position.y - 40, max(near, far), feet_of(hero), "spikes", 0, 0) == null


func hold_back(hero: GMObject, direction: int, keys: Dictionary) -> void:
	#--- stop short of a hazard: brake against any momentum still carrying toward it, and count the wait as being
	#--- stuck so the companion eventually reappears beside the leader instead
	if hero.x_vel * direction > 0.5: keys[&"left" if direction > 0 else &"right"] = true
	blocked_ticks += 1


func dodge_in_air(hero: GMObject, member: Dictionary, keys: Dictionary) -> bool:
	#--- already falling: if the column below is deadly, steer for the nearest one that is not. True while steering.
	if hero.state == CLIMBING or hero.y_vel <= 0 or Collision.is_collision_bottom(1, hero):
		steer_ticks = 0
		return false
	if steer_ticks > 0:
		steer_ticks -= 1
	else:
		steer_ticks = 3 #--- the scan is not free; re-choose a few times a second
		steer = 0
		var hp: int = member["hp"]
		if !drop_is_safe(scan_drop(hero.position.x, feet_of(hero)), hp):
			var lean: int = 1 if hero.x_vel >= 0 else -1 #--- prefer the way it is already drifting
			for reach in [TILE, TILE * 2, TILE * 3]:
				for side in [lean, -lean]:
					if steer == 0 and drop_is_safe(scan_drop(hero.position.x + side * reach, feet_of(hero)), hp): steer = side
	if steer == 0: return false
	keys[&"left" if steer < 0 else &"right"] = true
	keys[&"run"] = true
	jump_hold = 0 #--- a jump still being held would fire again on landing
	return true

