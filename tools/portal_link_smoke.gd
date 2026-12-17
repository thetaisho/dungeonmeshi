extends Node
#--- Smoke check for PortalLink (the Portals Party link). Run headless, with an address nothing answers on so no
#--- result leaves the machine:
#---   godot --headless --path . res://tools/portal_link_smoke.tscn -- --party-relay-url=http://127.0.0.1:9
#--- Prints PASS/FAIL per check and exits 1 on any failure. "--print-capability" also prints the description
#--- Portals ships as data/party_games/dungeon_meshi.json.

var fails: int = 0


func check(ok: bool, what: String) -> void:
	print("PASS  " if ok else "FAIL  ", what)
	if !ok: fails += 1


func _ready() -> void:
	await get_tree().process_frame
	if "--print-capability" in OS.get_cmdline_user_args(): print(JSON.stringify(PortalLink.capability_doc(), "  "))
	var link: Dictionary = PortalLink.parse_link("portals=v1;target:team;party:abc123")
	check(link == {"target": "team", "party": "abc123"}, "a Portals link parses: %s" % link)
	check(PortalLink.parse_link("portals=v2;party:x").is_empty() and PortalLink.parse_link("-fast").is_empty(), "anything else is ignored")

	var code: String = "0123456789abcdef0123456789abcdef"
	var doc: Dictionary = {"v": 1, "nonce": code, "game": "dungeon_meshi", "mode": "gold_rush",
		"settings": {"floors": 3, "minutes": 5},
		"players": [
			{"party_id": 0.0, "name": "Mika", "input": {"kind": "keyboard", "layout": 0}, "pick": "marcille"},
			{"party_id": 1.0, "name": "Bot", "input": {"kind": "cpu"}, "pick": "random"},
			{"party_id": 2.0, "name": "Ren", "input": {"kind": "joy", "guid": "nope", "device": 7}, "pick": "marcille"},
		]}
	PortalLink.quit_on_finish = false
	check(PortalLink.begin_with(code, doc), "a launch is accepted")
	check(PortalLink.is_party() and !Party.autosave, "and the real save is left alone")
	check(PortalLink.floors_goal == 3 and is_equal_approx(PortalLink.time_limit, 300.0), "floors and minutes come from the launch")
	check(PortalLink.players.map(func(p): return p["member"]) == [3, 0, 1], "picks first, then free heroes in order: %s" % [PortalLink.players.map(func(p): return p["member"])])
	PortalLink._seat_players()
	check(Party.members[3]["human"] and Party.members[3]["input"].use_keyboard, "the keyboard player is on Marcille")
	check(!Party.members[0]["human"] and PortalLink.player_on(0)["name"] == "Bot", "the party CPU plays Laios as a companion")
	check(PortalLink._pending_pads == [1] and !Party.members[1]["human"], "an unmatched pad waits for BACK: %s" % [PortalLink._pending_pads])
	check(PortalLink.is_seated(1) and !PortalLink.is_seated(2), "seated heroes can't be taken over, spare ones can")
	check(!Party.can_call_revival(), "no revival team in a party round")

	#--- gold and falls, with stand-in heroes
	PortalLink._running = true
	var stand_ins: Array = []
	for i in Party.MEMBER_COUNT:
		stand_ins.append(Node2D.new())
		Party.heroes[i] = stand_ins[i]
	PortalLink.note_gold_by(stand_ins[3], 500)
	PortalLink.note_gold_by(stand_ins[0], 800)
	PortalLink.note_gold_by(stand_ins[2], 999) #--- a spare companion: nobody's
	PortalLink.clock = 30.0
	PortalLink.note_fell(3)
	PortalLink.clock = 40.0
	PortalLink.note_fell(3) #--- only the first fall counts
	PortalLink.note_fell(0)
	PortalLink.clock = 60.0
	check(PortalLink.players.map(func(p): return p["gold"]) == [500, 800, 0], "gold goes to whoever found it")

	var r: Dictionary = PortalLink.build_result("time")
	check(_places(r) == [2, 1, 3] and r["status"] == "finished", "gold rush: most gold first: %s" % [_places(r)])
	check(r["players"][0]["hero"] == "marcille" and r["players"][2]["time_survived"] == 60.0, "rows carry hero and time")
	PortalLink.mode = "last_standing"
	check(_places(PortalLink.build_result()) == [3, 2, 1], "last one standing: never fell first, later falls next")
	PortalLink.mode = "team"
	PortalLink.floors_cleared = 3
	var team: Dictionary = PortalLink.build_result()
	check(_places(team) == [1, 1, 1] and team["teams"][0]["score"] == 1300, "team dive: through, everyone 1st")
	PortalLink.floors_cleared = 1
	check(_places(PortalLink.build_result()) == [3, 3, 3], "team dive: short of the goal, everyone last")
	check(PortalLink.floor_done() == false and PortalLink.floors_cleared == 2, "a floor short of the goal carries on")

	var ties: Array = [{"g": 5}, {"g": 9}, {"g": 5}]
	PortalLink.assign_places(ties, func(row): return [row["g"]])
	check(ties.map(func(row): return row["place"]) == [2, 1, 2], "ties share a place")

	for n in stand_ins: n.free()
	print("%s: %d failed" % ["OK" if fails == 0 else "FAILED", fails])
	get_tree().quit(1 if fails > 0 else 0)


func _places(result: Dictionary) -> Array:
	return result["players"].map(func(row): return row["place"])
