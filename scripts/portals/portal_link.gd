extends Node
#--- PortalLink (autoload): Dungeon Meshi's side of the Portals Party "Party Link".
#---
#--- Portals Party is the local board game inside the desktop Portals launcher. A portal space on its board can
#--- launch this game: every choice (who plays, on which controller, which hero, the mode, how deep to go) was
#--- made in Portals, so the game skips the town and drops the party straight onto the first floor. When the
#--- round is over it sends the result back and quits, and Portals moves the players on its board.
#---
#--- Portals starts the game through the itch.io app, which passes no arguments, so the link arrives in the
#--- PORTALS_LINK environment variable (or after "++" on the command line, for a dev launch):
#---   portals=v1;target:<gold_rush|last_standing|team>;party:<code>
#--- The setup and the result travel through the Portals Party relay on the Portals room server, under that
#--- one-time code (32 hex characters):
#---   GET <relay>/party/<code>/launch   the setup Portals stored, read at boot
#---   PUT <relay>/party/<code>/result   the result, sent when the round ends (or is abandoned)
#--- The protocol is documented in the Portals repo, docs/party-link.md. Portals ships this game's description
#--- (capability_doc()) as res://data/party_games/dungeon_meshi.json; refresh that copy when modes or heroes change.
#---
#--- Every mode is a dive of "floors" floors (default 2), at most "minutes" long (default 8):
#---   gold_rush      places by the gold each player picked up themselves
#---   last_standing  places by who stayed on their feet longest; gold breaks ties
#---   team           everyone shares one place: 1st if the party gets through, last if it doesn't
#---
#--- A party run never touches the real save: it starts with an empty purse, nothing is written, and the revival
#--- team stays away (a fall counts). Each player plays the hero they picked in Portals (or the next free one); a
#--- party CPU plays its hero as a companion; heroes nobody took are ordinary companions. A player whose
#--- controller Portals named but this PC can't match takes it over by pressing BACK on it.

## The launch finished loading (ok = a party round is set up and will start).
signal loaded(ok: bool)
## A result went to the relay (ok = the relay took it).
signal result_sent(doc: Dictionary, ok: bool)

const PROTOCOL: int = 1
const GAME_ID: String = "dungeon_meshi"
const RELAY_URL: String = "https://portals-rooms.taishoholdings.workers.dev"
const RELAY_ARG: String = "--party-relay-url=" #--- dev: point at a local relay
const LINK_ENV: String = "PORTALS_LINK"
const LINK_PREFIX: String = "portals="
const RELAY_TIMEOUT: float = 5.0
const FETCH_TRIES: int = 3

const MODES: Array[String] = ["gold_rush", "last_standing", "team"]
const MODE_NAMES: Dictionary = {"gold_rush": "Gold Rush", "last_standing": "Last One Standing", "team": "Team Dive"}
const MAX_PLAYERS: int = 4 #--- one per hero
const DEFAULT_FLOORS: int = 2
const DEFAULT_MINUTES: float = 8.0
const RETURN_SECONDS: float = 4.0 #--- the round-over message stays up this long before the game hands back
const WIPE_SECONDS: float = 3.0 #--- after the last hero falls
const CLAIM_NAG_SECONDS: float = 3.0

## Tests set this false to inspect the result instead of quitting.
var quit_on_finish: bool = true

var link: Dictionary = {} #--- the link's keys: target, party
var nonce: String = ""
var mode: String = ""
var launch: Dictionary = {}
var load_error: String = ""
var floors_goal: int = DEFAULT_FLOORS
var time_limit: float = DEFAULT_MINUTES * 60.0
## True while load_party() waits on the relay.
var loading: bool = false

#--- One entry per party player, in launch order:
#---   {party_id, name, color, kind, input (from the launch), pick, member, hero_input, gold, fell_at}
#--- "member" is the Party member (hero) they were seated on; "hero_input" the HeroInput they play with.
var players: Array[Dictionary] = []
var clock: float = 0.0 #--- seconds of the round, counted in game ticks
var floors_cleared: int = 0

var _active: bool = false #--- a party launch was usable: this whole run is a party round
var _started: bool = false
var _running: bool = false #--- the round is being played (gold and falls count)
var _reached_level: bool = false #--- the party has been on the first floor (the room change takes a frame)
var _reported: bool = false
var _finishing: bool = false
var _wipe_left: float = -1.0
var _pending_pads: Array[int] = [] #--- members whose player still has to press BACK on their controller
var _nag_left: float = 0.0
var _pending_result: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	link = parse_link(link_text())
	var code: String = str(link.get("party", ""))
	if code != "": load_party(code)


func _physics_process(delta: float) -> void:
	if _active and !_started and _ready_to_start(): _start_run()
	if !_running: return
	clock += delta
	if InLevel.is_level() and !_reached_level:
		_reached_level = true
		print("[PortalLink] the party is on floor %d" % global.curr_level)
	if _reached_level and (InLevel.is_room("town") or InLevel.is_room("title")):
		_end_round("left_dungeon") #--- the party got out of the dungeon some other way (a game over that was pressed through)
		return
	_nag_pending(delta)
	if _wipe_left >= 0.0:
		_wipe_left -= delta
		if _wipe_left < 0.0:
			_end_round("wiped")
			return
	elif InLevel.is_level() and !Party.all_heroes().is_empty() and Party.all_dead():
		_wipe_left = WIPE_SECONDS
	if clock >= time_limit: _end_round("time")


# --- Public state -------------------------------------------------------------------------------------
## True for the whole life of a party launch whose setup was usable.
func is_party() -> bool:
	return _active


## True while the round is being played.
func is_running() -> bool:
	return _running


## True when a party player was seated on this hero: nobody else may take it over.
func is_seated(member_index: int) -> bool:
	if !_active: return false
	for p in players:
		if int(p["member"]) == member_index: return true
	return false


# --- The link -----------------------------------------------------------------------------------------
## The Portals link this run was started with: after "++" on the command line first, then PORTALS_LINK.
func link_text() -> String:
	for arg in OS.get_cmdline_user_args():
		if str(arg).begins_with(LINK_PREFIX): return str(arg)
	return OS.get_environment(LINK_ENV)


## "portals=v1;target:gold_rush;party:abc" -> {target: "gold_rush", party: "abc"}; {} for anything else.
static func parse_link(text: String) -> Dictionary:
	text = text.strip_edges()
	if !text.begins_with(LINK_PREFIX): return {}
	var parts: PackedStringArray = text.trim_prefix(LINK_PREFIX).split(";")
	if parts.is_empty() or parts[0] != "v1": return {}
	var out: Dictionary = {}
	for i in range(1, parts.size()):
		var colon: int = parts[i].find(":")
		if colon > 0: out[parts[i].left(colon)] = parts[i].substr(colon + 1)
	return out


static func is_valid_nonce(value: String) -> bool:
	if value.length() < 1 or value.length() > 64: return false
	for ch in value:
		var ok: bool = (ch >= "a" and ch <= "z") or (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9") or ch == "-" or ch == "_"
		if !ok: return false
	return true


## The relay's address: RELAY_URL, or --party-relay-url=<url> for development.
func relay_url() -> String:
	for arg in OS.get_cmdline_user_args() + OS.get_cmdline_args():
		if str(arg).begins_with(RELAY_ARG): return str(arg).substr(RELAY_ARG.length()).trim_suffix("/")
	return RELAY_URL


# --- Capability ---------------------------------------------------------------------------------------
## What Portals needs to know about this game. Portals bundles a copy as res://data/party_games/dungeon_meshi.json.
func capability_doc() -> Dictionary:
	var modes: Array = []
	for id in MODES:
		modes.append({
			"id": id, "name": MODE_NAMES[id], "min_players": 1, "max_players": MAX_PLAYERS, "teams": false,
			"settings": {"floors": {"min": 1, "max": 4, "default": DEFAULT_FLOORS},
				"minutes": {"min": 3, "max": 20, "default": int(DEFAULT_MINUTES)}},
		})
	var catalog: Array = []
	for id in HeroClasses.ORDER:
		catalog.append({"id": String(id), "name": str(HeroClasses.CLASSES[id]["name"]).capitalize(),
			"shell": "#" + (HeroClasses.CLASSES[id]["tint"] as Color).to_html(false), "playable": true})
	return {
		"protocol": PROTOCOL,
		"game": GAME_ID,
		"name": "Dungeon Meshi",
		"itch_game_id": 0,
		"cpu_players": true, #--- a {kind:"cpu"} player plays their hero as a companion
		"modes": modes,
		"control_schemes": [],
		"maps": [],
		"catalog": catalog,
		"result_columns": [
			{"key": "hero", "label": "Hero", "format": "text"},
			{"key": "gold", "label": "Gold"},
			{"key": "floors", "label": "Floors"},
			{"key": "time_survived", "label": "Survived", "format": "seconds"},
		],
	}


# --- Loading the launch -------------------------------------------------------------------------------
## Fetch the launch Portals stored on the relay and set the round up. Emits `loaded`. On failure an aborted
## result goes back (so Portals isn't left waiting, if the relay is reachable at all) and the game boots normally.
func load_party(requested_nonce: String) -> bool:
	_reset()
	if !is_valid_nonce(requested_nonce):
		load_error = "bad_nonce"
		push_warning("PortalLink: ignoring unsafe party code '%s'" % requested_nonce)
		loaded.emit(false)
		return false
	loading = true
	var doc: Variant = null
	var status: int = 0
	for attempt in range(FETCH_TRIES):
		var res: Dictionary = await _relay(HTTPClient.METHOD_GET, "/party/%s/launch" % requested_nonce, "")
		status = int(res["status"])
		if status == 200 and res["data"] is Dictionary:
			doc = res["data"]
			break
		if attempt < FETCH_TRIES - 1: await get_tree().create_timer(1.0, true).timeout
	loading = false
	var ok: bool = false
	if doc == null:
		nonce = requested_nonce
		mode = str(link.get("target", "")) if str(link.get("target", "")) in MODES else ""
		load_error = "relay_unreachable" if status == 0 else "launch_missing"
		push_warning("PortalLink: no launch for %s on %s (%s, status %d)" % [requested_nonce, relay_url(), load_error, status])
		_send_result(_aborted_doc(load_error))
	else:
		ok = begin_with(requested_nonce, doc)
	loaded.emit(ok)
	return ok


## Set the round up from a launch document (load_party's second half; the smoke test calls it directly).
## The round itself starts once the game has booted into town (see _ready_to_start).
func begin_with(requested_nonce: String, doc: Variant) -> bool:
	_reset()
	if !is_valid_nonce(requested_nonce):
		load_error = "bad_nonce"
		return false
	nonce = requested_nonce
	mode = str(link.get("target", "")) if str(link.get("target", "")) in MODES else ""
	var err: String = _read_launch(doc)
	if err != "":
		load_error = err
		push_warning("PortalLink: unusable launch for %s (%s)" % [nonce, err])
		_send_result(_aborted_doc(err))
		return false
	_active = true
	Party.autosave = false #--- the real save stays as it was (SavingLoading.save_game checks is_party too)
	get_tree().set_auto_accept_quit(false) #--- closing the window still reports back (see leave())
	print("[PortalLink] party launch %s: mode=%s players=%d floors=%d minutes=%.1f" % [nonce, mode, players.size(), floors_goal, time_limit / 60.0])
	return true


func _reset() -> void:
	nonce = ""
	mode = ""
	launch = {}
	load_error = ""
	players.clear()
	clock = 0.0
	floors_cleared = 0
	floors_goal = DEFAULT_FLOORS
	time_limit = DEFAULT_MINUTES * 60.0
	_active = false
	_started = false
	_running = false
	_reached_level = false
	_reported = false
	_finishing = false
	_wipe_left = -1.0
	_pending_pads.clear()
	_pending_result = {}


func _read_launch(parsed: Variant) -> String:
	if !(parsed is Dictionary): return "launch_unreadable"
	var doc: Dictionary = parsed
	if int(doc.get("v", 0)) != 1: return "launch_version"
	if str(doc.get("nonce", "")) != nonce: return "nonce_mismatch"
	var doc_mode: String = str(doc.get("mode", ""))
	if doc_mode in MODES: mode = doc_mode #--- the launch is the source of truth; the link is a hint
	if mode == "": return "bad_mode"
	var raw: Variant = doc.get("players", [])
	if !(raw is Array) or (raw as Array).is_empty(): return "bad_players"
	if (raw as Array).size() > MAX_PLAYERS: return "player_count"
	var settings: Dictionary = doc.get("settings", {}) if doc.get("settings", {}) is Dictionary else {}
	floors_goal = clampi(int(settings.get("floors", DEFAULT_FLOORS)), 1, 16)
	time_limit = clampf(float(settings.get("minutes", DEFAULT_MINUTES)), 0.05, 60.0) * 60.0
	launch = doc
	var humans: int = 0
	for i in range((raw as Array).size()):
		var rp: Variant = raw[i]
		if !(rp is Dictionary): return "bad_player"
		var input: Dictionary = rp.get("input", {}) if rp.get("input", {}) is Dictionary else {}
		var kind: String = str(input.get("kind", "joy"))
		if kind != "keyboard" and kind != "joy" and kind != "cpu": return "bad_input_kind"
		if kind != "cpu": humans += 1
		var pid: Variant = rp.get("party_id", i)
		if pid is float and pid == floorf(pid): pid = int(pid) #--- JSON numbers parse as floats
		players.append({
			"party_id": pid,
			"name": str(rp.get("name", "")).strip_edges().left(16),
			"color": str(rp.get("color", "")),
			"kind": kind,
			"input": input,
			"pick": str(rp.get("pick", "random")),
			"member": -1,
			"hero_input": null,
			"gold": 0,
			"fell_at": -1.0,
		})
	if humans == 0: return "no_humans" #--- CPUs alone have nobody to play for
	_assign_heroes()
	return ""


## Everyone gets the hero they picked, first come first served; the rest take the free heroes in order.
func _assign_heroes() -> void:
	var free: Array = HeroClasses.ORDER.duplicate()
	for p in players:
		var want: StringName = StringName(str(p["pick"]))
		if free.has(want):
			p["member"] = HeroClasses.ORDER.find(want)
			free.erase(want)
	for p in players:
		if int(p["member"]) < 0: p["member"] = HeroClasses.ORDER.find(free.pop_front())


# --- Starting the round -------------------------------------------------------------------------------
func _ready_to_start() -> bool:
	return InLevel.is_room("town") and Engine.get_physics_frames() > 5


func _start_run() -> void:
	_started = true
	_seat_players()
	MiscScripts.scr_clear_globals() #--- fresh health, bombs and ropes for everyone
	global.money = 0 #--- the round's own purse
	global.curr_level = 1
	global.custom_level = false
	global.test_level = ""
	Party.refill_resources()
	global.game_start = true
	_running = true
	clock = 0.0
	gml.room_goto.call_deferred("level")
	print("[PortalLink] round started: ", players.map(func(p): return "%s=%s(%s)" % [p["name"], HeroClasses.ORDER[p["member"]], p["kind"]]))


## Put every party player on their hero with their own controls. Party CPUs keep their hero's companion AI.
func _seat_players() -> void:
	for member in Party.members: Party.set_ai(member["index"])
	Party.claimed_pads.clear()
	_pending_pads.clear()
	var keyboard_taken: bool = false
	var taken: Array[int] = []
	for p in players:
		var index: int = p["member"]
		var given: Dictionary = p["input"]
		if p["kind"] == "cpu":
			p["hero_input"] = Party.members[index]["ai_input"]
			continue
		var input: HeroInput = HeroInput.new()
		#--- the keyboard is one player's; player one on a pad also has it ("also_keyboard")
		var wants_keyboard: bool = p["kind"] == "keyboard" or bool(given.get("also_keyboard", false))
		if wants_keyboard and !keyboard_taken:
			input.use_keyboard = true
			keyboard_taken = true
		if p["kind"] == "joy":
			var device: int = resolve_pad(given, taken)
			if device >= 0:
				input.pads = [device]
				taken.append(device)
				Party.claimed_pads[device] = index
		if !input.use_keyboard and input.pads.is_empty():
			_pending_pads.append(index) #--- a pad this PC can't match (or a second keyboard player): press BACK to take one
			continue
		Party.set_human(index, input)
		p["hero_input"] = input


## Pick the connected pad that best matches what Portals saw: same GUID and the same position among identical
## GUIDs, then the same name, then the same device index. -1 when nothing plausible is free.
static func resolve_pad(input: Dictionary, taken: Array[int]) -> int:
	var connected: Array[int] = []
	for d in Input.get_connected_joypads(): connected.append(int(d))
	connected.sort()
	var guid: String = str(input.get("guid", ""))
	if guid != "":
		var same: Array[int] = []
		for d in connected:
			if Input.get_joy_guid(d) == guid: same.append(d)
		var ordinal: int = int(input.get("guid_ordinal", 0))
		if ordinal >= 0 and ordinal < same.size() and !taken.has(same[ordinal]): return same[ordinal]
	var joy_name: String = str(input.get("joy_name", ""))
	var wanted: int = int(input.get("device", -1))
	if joy_name != "":
		var named: Array[int] = []
		for d in connected:
			if Input.get_joy_name(d) == joy_name and !taken.has(d): named.append(d)
		if named.has(wanted): return wanted
		if !named.is_empty(): return named[0]
	if wanted >= 0 and connected.has(wanted) and !taken.has(wanted): return wanted
	return -1


## Party.update_controllers, in a party round: BACK on a free controller gives it to the first player still
## waiting for theirs. Nobody else joins, and nobody hands their hero back.
func claim_pad(pad: int) -> void:
	if _pending_pads.is_empty() or Party.claimed_pads.has(pad): return
	var index: int = _pending_pads.pop_front()
	var input: HeroInput = HeroInput.new()
	input.pads = [pad]
	Party.set_human(index, input)
	Party.claimed_pads[pad] = index
	var p: Dictionary = _seated_on(index)
	if !p.is_empty(): p["hero_input"] = input
	global.message = (_name_of(p) + " IS IN!").to_upper()
	global.message2 = ""
	global.message_timer = 60
	print("[PortalLink] %s took pad %d" % [_name_of(p), pad])


## Party.update_controllers, in a party round: a player's controller was unplugged. Their hero goes back to the
## companion AI until they press BACK on a controller again.
func pad_lost(member_index: int) -> void:
	var p: Dictionary = _seated_on(member_index)
	if p.is_empty() or p["kind"] == "cpu" or _pending_pads.has(member_index): return
	_pending_pads.append(member_index)


func _nag_pending(delta: float) -> void:
	if _pending_pads.is_empty(): return
	_nag_left -= delta
	if _nag_left > 0.0: return
	_nag_left = CLAIM_NAG_SECONDS
	global.message = (_name_of(_seated_on(_pending_pads[0])) + ": PRESS BACK ON YOUR CONTROLLER").to_upper()
	global.message2 = ""
	global.message_timer = int(CLAIM_NAG_SECONDS * 30)


# --- During the round ---------------------------------------------------------------------------------
## The party player playing this hero now: whoever's controls are on it, else the player seated on it (a party
## CPU, or a player still waiting for their controller). {} for a spare companion.
func player_on(member_index: int) -> Dictionary:
	if member_index < 0 or member_index >= Party.members.size(): return {}
	var input: Variant = Party.members[member_index]["input"]
	for p in players:
		if p["hero_input"] != null and p["hero_input"] == input: return p
	return _seated_on(member_index)


func _seated_on(member_index: int) -> Dictionary:
	for p in players:
		if int(p["member"]) == member_index: return p
	return {}


func _name_of(p: Dictionary) -> String:
	if p.is_empty(): return "SOMEONE"
	if str(p["name"]) != "": return str(p["name"])
	return str(HeroClasses.CLASSES[HeroClasses.ORDER[p["member"]]]["name"])


## global.collect went up by `amount` (gold, gems, a sold idol...): it goes to whoever Party.resolve() says
## picked it up, the hero whose code is running or the one nearest the thing that paid out.
func note_gold(amount: int) -> void:
	if !_running or amount <= 0: return
	note_gold_by(Party.resolve(), amount)


## Gold a particular hero brought in (an idol carried out of the exit).
func note_gold_by(hero: Object, amount: int) -> void:
	if !_running or amount <= 0: return
	var p: Dictionary = player_on(Party.hero_index(hero))
	if !p.is_empty(): p["gold"] = int(p["gold"]) + amount


## Party.hero_fell: a hero is down. The player on it has fallen (their first fall is what counts).
func note_fell(member_index: int) -> void:
	if !_running: return
	var p: Dictionary = player_on(member_index)
	if !p.is_empty() and float(p["fell_at"]) < 0.0: p["fell_at"] = clock


## player1, as the party walks out of a floor's exit. True when that was the last floor of the round: the
## round ends here and the game should stay put rather than head for the kitchen.
func floor_done() -> bool:
	if !_active: return false
	if _finishing or _reported:
		global.game_start = true #--- the exit animation may end again: keep it coming back here, not to a new run
		return true
	if !_running: return false
	floors_cleared += 1
	print("[PortalLink] floor %d of %d cleared at %.1fs" % [floors_cleared, floors_goal, clock])
	if floors_cleared < floors_goal: return false
	global.game_start = true #--- (see above)
	_end_round("floors")
	return true


# --- The result ---------------------------------------------------------------------------------------
func _end_round(reason: String) -> void:
	if _finishing or _reported: return
	_running = false
	_finishing = true
	var doc: Dictionary = build_result(reason)
	_pending_result = doc
	_show_banner(doc)
	for hero in Party.all_heroes(): hero.invincible = max(hero.invincible, 9999) #--- nothing changes now
	print("[PortalLink] round over (%s): %s" % [reason, JSON.stringify(doc)])
	await get_tree().create_timer(RETURN_SECONDS, true, false, true).timeout
	if _reported: return
	await _send_result(doc)
	if quit_on_finish: get_tree().quit()


## The finished round as Portals reads it.
func build_result(reason: String = "") -> Dictionary:
	var rows: Array = []
	var made_it: bool = floors_cleared >= floors_goal
	var total_gold: int = 0
	for p in players:
		var fell: bool = float(p["fell_at"]) >= 0.0
		total_gold += int(p["gold"])
		rows.append({
			"party_id": p["party_id"],
			"place": 0,
			"team": 0 if mode == "team" else -1,
			"hero": String(HeroClasses.ORDER[p["member"]]),
			"gold": int(p["gold"]),
			"floors": floors_cleared,
			"fell": fell,
			"time_survived": snappedf(float(p["fell_at"]) if fell else clock, 0.01),
		})
	match mode:
		"gold_rush":
			assign_places(rows, func(r): return [r["gold"]])
		"last_standing":
			assign_places(rows, func(r): return [0 if r["fell"] else 1, r["time_survived"], r["gold"]])
		_:
			for r in rows: r["place"] = 1 if made_it else rows.size()
	var teams: Array = []
	if mode == "team": teams.append({"team": 0, "score": total_gold, "place": 1 if made_it else rows.size()})
	return {
		"v": 1,
		"nonce": nonce,
		"status": "finished",
		"mode": mode,
		"reason": reason,
		"duration": snappedf(clock, 0.01),
		"floors": floors_cleared,
		"floors_goal": floors_goal,
		"players": rows,
		"teams": teams,
	}


## Standard competition ranking (1, 1, 3): the best key first, keys compared element by element. Equal keys share
## a place.
static func assign_places(rows: Array, key_of: Callable) -> void:
	var order: Array = rows.duplicate()
	order.sort_custom(func(a, b): return _better(key_of.call(a), key_of.call(b)))
	var prev: Array = []
	var place: int = 0
	for i in order.size():
		var key: Array = key_of.call(order[i])
		if i == 0 or key != prev:
			place = i + 1
			prev = key
		order[i]["place"] = place


static func _better(a: Array, b: Array) -> bool:
	for i in mini(a.size(), b.size()):
		if a[i] != b[i]: return a[i] > b[i]
	return false


func _show_banner(doc: Dictionary) -> void:
	var winners: Array = []
	for r in doc["players"]:
		if int(r["place"]) == 1:
			for p in players:
				if p["party_id"] == r["party_id"]: winners.append(_name_of(p))
	var title: String
	match mode:
		"team":
			title = "THE PARTY MADE IT!" if floors_cleared >= floors_goal else "THE DUNGEON WINS THIS TIME"
		"last_standing":
			title = (winners[0] + " LASTED LONGEST!") if winners.size() == 1 else "A TIE!"
		_:
			title = (winners[0] + " FOUND THE MOST GOLD!") if winners.size() == 1 else "A TIE FOR THE GOLD!"
	global.message = title.to_upper()
	global.message2 = "BACK TO PORTALS PARTY"
	global.message_timer = int((RETURN_SECONDS + 2.0) * 30)
	global.draw_hud = true


# --- Leaving / reporting ------------------------------------------------------------------------------
## gml.game_end asks this first (the pause menu's quit, F10, closing the window). True when PortalLink takes
## over: it reports to Portals (an aborted round, or the result if the round had just ended) and then quits.
func leave() -> bool:
	if !_active or _reported: return false
	_leave()
	return true


func _leave() -> void:
	_running = false
	await _send_result(_pending_result if !_pending_result.is_empty() else _aborted_doc("left_match"))
	get_tree().quit()


func _aborted_doc(reason: String) -> Dictionary:
	return {
		"v": 1,
		"nonce": nonce,
		"status": "aborted",
		"reason": reason,
		"mode": mode,
		"duration": snappedf(clock, 0.01),
		"players": [],
		"teams": [],
	}


## Send the result to the relay, once. True when the relay took it.
func _send_result(doc: Dictionary) -> bool:
	if nonce == "" or _reported: return false
	_reported = true
	var res: Dictionary = await _relay(HTTPClient.METHOD_PUT, "/party/%s/result" % nonce, JSON.stringify(doc))
	var ok: bool = int(res["status"]) == 200
	print("[PortalLink] result %s for %s: %s" % [doc.get("status", ""), nonce, "sent" if ok else "not sent (status %d)" % int(res["status"])])
	result_sent.emit(doc, ok)
	return ok


## {status, data}; status 0 when the relay never answered.
func _relay(method: int, path: String, body: String) -> Dictionary:
	var http: HTTPRequest = HTTPRequest.new()
	http.timeout = RELAY_TIMEOUT
	http.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(http)
	var err: int = http.request(relay_url() + path, PackedStringArray(["content-type: application/json"]), method, body)
	if err != OK:
		http.queue_free()
		return {"status": 0, "data": null}
	var answer: Array = await http.request_completed
	http.queue_free()
	if int(answer[0]) != HTTPRequest.RESULT_SUCCESS: return {"status": 0, "data": null}
	var text: String = (answer[3] as PackedByteArray).get_string_from_utf8()
	return {"status": int(answer[1]), "data": JSON.parse_string(text) if text != "" else null}
