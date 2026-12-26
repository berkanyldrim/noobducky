extends SceneTree
## godot --headless --path app -s tests/check.gd

var failed := 0
var finished := 0 ## a script error ends a function early without failing it


func check(ok: bool, what: String) -> void:
	if not ok:
		failed += 1
		printerr("FAIL: ", what)


func _init() -> void:
	rules()
	bosses()
	items()
	sounds()
	bots()
	looks()
	themes()
	links()
	clothes()
	check(finished == 9, "every part ran to its end")
	print("failed: %d" % failed if failed else "ok")
	quit(mini(failed, 1))


## Trying clothes on leaves the chicken where it stands.
func clothes() -> void:
	var chicken := Chicken.new()
	chicken.wear({})
	chicken.stand(Vector3(1, 0, 2))
	var at := chicken.position
	for i in 3:
		chicken.wear({"color": "brown"})
	check(chicken.position.is_equal_approx(at), "a change of clothes does not move the chicken")
	chicken.wear({"duck": "classic", "splash": "water", "hat": "straw"})
	check(chicken.new_splash() != null and Chicken.outfit({"splash": "water", "hat": "straw"}).hat == "straw", "a save from the days of the duck still works")
	chicken.free()
	finished += 1


func links() -> void:
	var online := preload("res://online.gd")
	check(online.room_in("https://example.com/j/ABC234") == "ABC234" and online.room_in(" abc234 ") == "ABC234", "an invite link and a typed code open the room")
	check(online.room_in("abc") == "" and online.room_in("") == "", "anything else does not")
	finished += 1


func rules() -> void:
	check(Duel.reach[14].size() == 10, "centre: 8 swims, 2 flights")
	check(Duel.is_fly(14, 17) and Duel.is_fly(14, 28) and not Duel.is_fly(14, 21), "a flight passes over tiles")
	for i in 200:
		var d := Duel.new(i % 2)
		check(d.turn == i % 2 and d.pos[0] + d.pos[1] == 35 and not d.moves(0).has(d.pos[1]), "fair start")
	var d := Duel.new()
	d.pos = [14, 16]
	check(not d.play(16) and not d.play(0), "two cells away and corners are illegal")
	check(d.play(15) and d.is_blocked(14) and d.turn == 1, "the left leaf sinks, turn passes")
	check(not d.play(14), "a blocked leaf is illegal")
	check(d.play(15) and d.reason == "hit" and d.winner == 1, "landing on the rival wins")
	check(not d.play(9), "nothing after the end")
	d = Duel.from_server([0.0, 5.0, 14.0], [15, 16] as Array[int], 1)
	check(d.turn == 1 and d.is_blocked(14) and not d.is_blocked(1) and d.moves(1).has(15), "takes over the server's round")
	d = Duel.new()
	d.pos = [14, 1]
	for c in Duel.reach[1]:
		d.blocked |= 1 << c
	check(d.play(20) and d.reason == "stuck" and d.winner == 0, "a rival with no move loses")
	finished += 1


## The same cases as TestBossStrikes on the server.
func bosses() -> void:
	for c in [ # kind, at, goal, danger, a goes, b goes, winner, broken
		["frog", 8, 26, [26], 13, 22, -1, [8]],
		["frog", 8, 26, [26], 13, 26, 0, [8]],
		["bull", 24, 29, [25, 26, 27, 28, 29], 13, 22, -1, []],
		["bull", 12, 17, [13, 14, 15, 16, 17], 13, 22, 1, []],
		["bull", 12, 17, [13, 14, 15, 16, 17], 13, 15, 0, []],
		["mole", 4, 28, [22, 27, 28, 29, 34], 13, 22, 0, [4]],
		["crow", -1, -1, [13, 25, 33], 13, 22, 1, [13, 25, 33]],
		["crow", -1, -1, [9, 25, 33], 13, 22, -1, [9, 25, 33]],
	]:
		var d := Duel.from_server([0, 5, 30, 35], [14, 21] as Array[int], 0, {"kind": c[0], "at": float(c[1]), "goal": float(c[2]), "danger": c[3], "wait": 2.0})
		check(not d.moves(0).has(c[1]) and not d.moves(1).has(c[1]), "nobody lands on the boss")
		check(d.play(c[4]) and not d.broken and d.boss_wait == 1 and not d.reason, "%s waits for the second chicken" % [c])
		check(d.play(c[5]) and d.winner == c[6] and (d.reason == "boss") == (c[6] >= 0), "%s: winner %d" % [c, d.winner])
		check(d.boss_at == c[2] and not d.danger and Array(Duel.cells(d.broken)) == c[7] and d.blocked & d.broken == d.broken, "%s: ends well" % [c])
	var run := Duel.from_server([0, 5, 30, 35, 14, 17], [15, 29] as Array[int], 0, {"kind": "bull", "at": 12.0})
	check(run._aims().any(func(a: Array) -> bool: return a[0] == 16 and a[1] == 1 << 13 | 1 << 15 | 1 << 16), "the bull runs past an egg")
	run = Duel.from_server([0, 5, 30, 35], [1, 2] as Array[int], 0, {"kind": "bull", "at": 24.0})
	check(run._aims() == [[29, 0b11111 << 25], [6, 1 << 18 | 1 << 12 | 1 << 6], [31, 1 << 31], [4, 1 << 19 | 1 << 14 | 1 << 9 | 1 << 4]], "the bull runs diagonally too")
	run.pos = [4, 2]
	check(run._aims()[3] == [9, 1 << 19 | 1 << 14 | 1 << 9 | 1 << 4], "nor is the end of its way safe")
	run.pos = [1, 2]
	run.boss_was = 4
	check(run._aims().size() == 3, "the bull does not run straight back")
	run = Duel.from_server([15], [1, 2] as Array[int], 0, {"kind": "bull", "at": 12.0}, [], [0, 0], [false, false], [15])
	check(run._aims()[0] == [14, 1 << 13 | 1 << 14], "a bale stops the bull")
	run = Duel.from_server([], [20, 35] as Array[int], 0, {"kind": "frog", "at": 8.0})
	check(run._aims().has([26, 1 << 14 | 1 << 20 | 1 << 26]) and run._aims().has([9, 1 << 9]), "the frog is dangerous under its way")
	var lost := 0
	for i in 200: # the medium bot sees the boss coming
		var straw := Duel.new_bales()
		var d := Duel.new(i % 2, straw)
		check(Duel._count(straw) == 4 and Duel.cells(straw)[0] + Duel.cells(straw)[3] == 35, "bales lie opposite each other")
		d.enter(Duel.BOSSES[i % 4])
		d.drop()
		check(d.boss and d.danger and d.items.size() == 1, "a round has a boss and an item")
		while not d.reason:
			var safe := false # somewhere else, out of the rival's reach
			for to in d.moves(d.turn):
				safe = safe or not d.danger >> to & 1 and not Duel.reach[to].has(d.pos[1 - d.turn])
			var me := d.turn
			var to := d.choose("medium")
			var under := d.danger >> to & 1
			check(d.play(to), "legal with a boss")
			lost += int(under and safe and d.reason == "boss" and d.winner != me)
			check(d.reason or d.boss_at == Duel.NONE or not d.pos.has(d.boss_at) and not d.is_blocked(d.boss_at), "the boss has its own tile")
			d.aim()
			d.drop()
			for c: int in d.items:
				check(d.reason or not d.is_blocked(c) and not d.pos.has(c) and c != d.boss_at and c != d.goal, "an item can be taken")
	# Now and then the other leaf loses too.
	check(lost < 8, "the medium bot walked under the boss %d times" % lost)
	finished += 1


## The same cases as TestItems and TestShield on the server.
func items() -> void:
	var gone := [0, 5, 30, 35]
	var d := Duel.from_server(gone, [14, 29] as Array[int], 0, {}, [{"kind": "wings", "at": 13.0}, {"kind": "corn", "at": 10.0}])
	check(d.play(13) and d.wings[0] and d.items.size() == 1 and d.turn == 1, "wings are taken")
	d.play(28)
	check(d.moves(0).has(34) and d.moves(0).has(15) and d.moves(0).has(31) and not d.moves(0).has(26), "wings go up to three cells")
	check(d.play(12) and d.wings[0], "a move that needs no wings keeps them")
	d.play(22)
	check(not d.play(14) and d.play(24) and not d.wings[0], "eggs still stop a move, and two straight uses the wings")
	d = Duel.from_server(gone, [13, 28] as Array[int], 0, {}, [], [0, 0], [true, false])
	check(d.play(27) and not d.wings[0], "two diagonally uses the wings")
	d = Duel.from_server(gone, [14, 29] as Array[int], 0, {"kind": "crow", "danger": [29], "wait": 2.0}, [{"kind": "corn", "at": 13.0}])
	check(d.play(13) and d.turn == 0 and d.boss_wait == 2, "corn is one more move, which the boss does not count")
	d = Duel.from_server(gone + Array(Duel.reach[2]).filter(func(c: int) -> bool: return c != 1), [1, 29] as Array[int], 0, {}, [{"kind": "corn", "at": 2.0}])
	check(d.play(2) and d.turn == 1, "corn with nowhere to go passes the turn")
	d = Duel.from_server(gone, [12, 27] as Array[int], 0, {}, [{"kind": "shield", "at": 13.0}])
	check(d.play(13) and d.play(28) and d.play(16) and d.shield[0] == Duel.HELD, "a shield waits while nobody is near")
	check(d.play(22) and d.play(15) and d.shield[0] == Duel.RAISED and not d.moves(1).has(15), "nobody lands on a raised shield")
	check(d.play(21) and d.play(14) and not d.shield[0] and d.moves(1).has(14), "it protects for one turn")
	for c in [ # kind, at, goal, danger, where the boss ends, broken
		["frog", 8, 26, [14, 20, 26], 8, []],
		["frog", 25, 28, [26, 27, 28], 28, [25]],
		["bull", 24, 29, [25, 26, 27, 28, 29], 29, []],
		["mole", 8, 32, [26, 32], 32, [8]],
		["crow", -1, -1, [26, 4], -1, [4]],
	]:
		d = Duel.from_server(gone, [12, 21] as Array[int], 0, {"kind": c[0], "at": float(c[1]), "goal": float(c[2]), "danger": c[3], "wait": 2.0}, [], [0, Duel.HELD])
		check(d.play(18) and d.play(26) and not d.reason and d.shield[1] == Duel.RAISED and d.saved == [1] and d.boss_at == c[4] and Array(Duel.cells(d.broken)) == c[5], "a shield takes the %s's blow" % c[0])
	# The search works on numbers; it must see what the rules do.
	for i in 300:
		d = Duel.new(i % 2, Duel.new_bales())
		d.enter(Duel.BOSSES[i % 4])
		for n in i % 9:
			d.drop()
			if not d.reason:
				d.play(d.choose("easy"))
				d.aim()
		if d.reason or d.moves(d.turn).has(d.pos[1 - d.turn]): # choose takes that one without a search
			continue
		var best := -Duel.FAR
		for to in d.moves(d.turn):
			best = maxi(best, _worth(d, to, 3))
		var seen := -Duel.FAR
		for to in d.moves(d.turn):
			seen = maxi(seen, d._try(to, d.pos[d.turn], d.pos[1 - d.turn], d.blocked | 1 << d.pos[d.turn], 3, -Duel.FAR, Duel.FAR, d.boss_at, d.goal, d.danger, d._wreck(), d.boss_wait, d._gear(d.turn), d._gear(1 - d.turn)))
		check(best == 0 or seen * best > 900, "the search sees %d where the rules give %d" % [seen, best])
	finished += 1


## 1 or -1 when a move wins or loses for sure within `depth` moves, otherwise 0.
func _worth(d: Duel, to: int, depth: int) -> int:
	var next := Duel.new()
	for p in ["blocked", "boss", "boss_at", "goal", "danger", "boss_wait", "broken", "bales", "turn"]:
		next.set(p, d.get(p))
	next.pos.assign(d.pos)
	next.shield.assign(d.shield)
	next.wings.assign(d.wings)
	next.items = d.items.duplicate()
	next.play(to)
	if next.reason:
		return 1 if next.winner == d.turn else -1
	if depth == 1:
		return 0
	var best := -1
	for on in next.moves(next.turn):
		best = maxi(best, _worth(next, on, depth - 1))
	return best if next.turn == d.turn else -best


## Every sound that the code asks for has a file, and so has every boss and item.
func sounds() -> void:
	var asked := Duel.BOSSES + Duel.POWERS
	var find := RegEx.create_from_string("\"(\\w+)\"")
	for file in DirAccess.get_files_at("res://"):
		if file.get_extension() == "gd":
			for line in FileAccess.get_file_as_string("res://" + file).split("\n"):
				if "Sound.play(" in line:
					for m in find.search_all(line.get_slice("Sound.play(", 1)):
						asked.append(m.get_string(1))
	check(asked.size() > 15, "sounds are asked for")
	for called: String in asked:
		check(ResourceLoader.exists("res://sounds/%s.ogg" % called), "no sound %s" % called)
	finished += 1


func bots() -> void:
	var slowest := 0
	for pair in [["medium", "easy", 60, .65], ["hard", "medium", 60, .55]]:
		var won := 0
		for i in pair[2]:
			var strong: int = i % 2
			var d := Duel.new(i / 2 % 2, Duel.new_bales())
			if i % 4 < 2:
				d.enter(Duel.BOSSES.pick_random())
			while not d.reason:
				var t := Time.get_ticks_msec()
				var to := d.choose(pair[0 if d.turn == strong else 1])
				slowest = maxi(slowest, Time.get_ticks_msec() - t)
				check(d.play(to), "bots play legal moves")
				d.aim()
				d.drop()
			won += int(d.winner == strong)
		print("%s beats %s: %d of %d" % [pair[0], pair[1], won, pair[2]])
		check(won >= pair[2] * pair[3], "%s is stronger than %s" % [pair[0], pair[1]])
	print("slowest bot move: %d ms" % slowest)
	finished += 1


## Every item in the catalog has its scene, and every chicken keeps the contract.
func looks() -> void:
	var server := FileAccess.get_file_as_string("res://../config/cosmetics.json")
	check(server == FileAccess.get_file_as_string("res://cosmetics.json"), "app/cosmetics.json is a copy of config/cosmetics.json")
	for item in Chicken.catalog().items:
		if item.slot in ["color", "theme"] or item.id == "none":
			continue
		var path := "res://cosmetics/versus/%s.gdshader" % item.id if item.slot == "versus" else Chicken.scene_path(item.slot, item.id)
		check(ResourceLoader.exists(path), "missing " + path)
		if item.slot != "chicken":
			continue
		var model: Node = load(path).instantiate()
		for socket in ["socket_hat", "socket_neck"]:
			check(model.find_child(socket) is Node3D, item.id + " needs " + socket)
		check(model.find_child("comb") is Node3D, item.id + " needs a comb")
		var player: AnimationPlayer = model.find_child("AnimationPlayer")
		for a in ["idle", "walk", "hop", "fly", "land", "fall", "wet", "win", "sad"]:
			check(player and player.has_animation(a), item.id + " needs animation " + a)
		var names := {}
		for m: MeshInstance3D in model.find_children("*", "MeshInstance3D"):
			names[m.mesh.surface_get_material(0).resource_name] = true
		check(names.has("body") and names.has("wing"), item.id + " needs materials body and wing")
		model.free()
	finished += 1


## Every theme is complete, and its home screen leads everywhere it must.
func themes() -> void:
	var listed: Array = Chicken.catalog().items.filter(func(i: Dictionary) -> bool: return i.slot == "theme").map(func(i: Dictionary) -> String: return i.id)
	check(listed == Look.THEMES.keys(), "the catalog and look.gd list the same themes")
	for id: String in listed:
		for key: String in Look.THEMES.sun:
			check(Look.THEMES[id].has(key), "%s needs %s" % [id, key])
		check(Look.THEMES[id].boxes.keys() == Look.THEMES.sun.boxes.keys(), id + " needs every box")
		for font: Array in Look.THEMES[id].fonts:
			check(ResourceLoader.exists("res://fonts/%s.ttf" % font[0]), "missing font " + font[0])
		Look.current = id
		var home := Look.home().instantiate()
		var goes := home.find_children("*", "Button").map(func(b: Button) -> String: return b.get_meta("go", ""))
		for place in ["ranked", "friend", "board", "profile", "shop"]:
			check(place in goes, "%s home needs a button for %s" % [id, place])
		for label in ["Name", "Rank"]:
			check(home.find_child(label) is Label, "%s home needs %s" % [id, label])
		home.free()
	check(Look.of({}) == "sun" and Look.of({"theme": "gone"}) == "sun" and Look.of({"theme": "night"}) == "night", "an unknown theme is the default")
	check(Look.versus({"versus": "gone"}).id == "rays" and Look.versus({"versus": "aurora"}).id == "aurora", "an unknown VS background is the default")
	finished += 1
