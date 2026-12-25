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
	sounds()
	bots()
	looks()
	themes()
	links()
	clothes()
	check(finished == 8, "every part ran to its end")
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
	check(Duel.is_fly(14, 17) and not Duel.is_fly(14, 21), "flight is 3 straight")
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
		["crow", 0, 0, [13, 25, 33], 13, 22, 1, [13, 25, 33]],
		["crow", 0, 0, [9, 25, 33], 13, 22, -1, [9, 25, 33]],
	]:
		var d := Duel.from_server([0, 5, 30, 35], [14, 21] as Array[int], 0, {"kind": c[0], "at": float(c[1]), "goal": float(c[2]), "danger": c[3], "wait": 2.0})
		check(not c[1] or not d.moves(0).has(c[1]) and not d.moves(1).has(c[1]), "nobody lands on the boss")
		check(d.play(c[4]) and not d.broken and d.boss_wait == 1 and not d.reason, "%s waits for the second chicken" % [c])
		check(d.play(c[5]) and d.winner == c[6] and (d.reason == "boss") == (c[6] >= 0), "%s: winner %d" % [c, d.winner])
		check(d.boss_at == c[2] and not d.danger and Array(Duel.cells(d.broken)) == c[7] and d.blocked & d.broken == d.broken, "%s: ends well" % [c])
	var run := Duel.from_server([0, 5, 30, 35, 14, 17], [15, 29] as Array[int], 0, {"kind": "bull", "at": 12.0})
	check(run._aims().any(func(a: Array) -> bool: return a[0] == 16 and a[1] == 1 << 13 | 1 << 15 | 1 << 16), "the bull runs past an egg")
	var lost := 0
	for i in 200: # the medium bot sees the boss coming
		var d := Duel.new(i % 2)
		d.enter(Duel.BOSSES[i % 4])
		check(d.boss and d.danger, "a round has a boss")
		while not d.reason:
			var safe := false # somewhere else, out of the rival's reach
			for to in d.moves(d.turn):
				safe = safe or not d.danger >> to & 1 and not Duel.reach[to].has(d.pos[1 - d.turn])
			var me := d.turn
			var to := d.choose("medium")
			var under := d.danger >> to & 1
			check(d.play(to), "legal with a boss")
			lost += int(under and safe and d.reason == "boss" and d.winner != me)
			check(d.reason or not d.boss_at or not d.pos.has(d.boss_at) and not d.is_blocked(d.boss_at), "the boss has its own tile")
			d.aim()
	# Now and then the other leaf loses too.
	check(lost < 8, "the medium bot walked under the boss %d times" % lost)
	finished += 1


## Every sound that the code asks for has a file, and so has every boss.
func sounds() -> void:
	var asked := Duel.BOSSES.duplicate()
	var find := RegEx.create_from_string("\"(\\w+)\"")
	for file in DirAccess.get_files_at("res://"):
		if file.get_extension() == "gd":
			for line in FileAccess.get_file_as_string("res://" + file).split("\n"):
				if "Sound.play(" in line:
					for m in find.search_all(line.get_slice("Sound.play(", 1)):
						asked.append(m.get_string(1))
	check(asked.size() > 20, "sounds are asked for")
	for called: String in asked:
		check(ResourceLoader.exists("res://sounds/%s.ogg" % called), "no sound %s" % called)
	finished += 1


func bots() -> void:
	var slowest := 0
	for pair in [["medium", "easy", 60, .65], ["hard", "medium", 60, .55]]:
		var won := 0
		for i in pair[2]:
			var strong: int = i % 2
			var d := Duel.new(i / 2 % 2)
			if i % 4 < 2:
				d.enter(Duel.BOSSES.pick_random())
			while not d.reason:
				var t := Time.get_ticks_msec()
				var to := d.choose(pair[0 if d.turn == strong else 1])
				slowest = maxi(slowest, Time.get_ticks_msec() - t)
				check(d.play(to), "bots play legal moves")
				d.aim()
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
