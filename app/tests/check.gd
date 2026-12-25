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
	king()
	bots()
	looks()
	themes()
	links()
	clothes()
	check(finished == 7, "every part ran to its end")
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


## The same cases as TestKing on the server.
func king() -> void:
	var start := func(a: int, b: int) -> Duel:
		return Duel.from_server([0, 5, 30, 35], [a, b] as Array[int], 0, {"at": 8.0, "target": 26.0, "wait": 2.0})
	var d: Duel = start.call(14, 21)
	check(not d.moves(0).has(8), "nobody lands on the king")
	check(d.play(13) and d.king == 8 and not d.is_blocked(8), "the king waits for the second chicken")
	check(d.play(22) and d.king == 26 and d.target == 0 and d.is_blocked(8) and not d.reason and d.turn == 0, "then it jumps")
	d.aim()
	check(Duel.reach[26].has(d.target) and not d.pos.has(d.target) and d.king_wait == 2, "and aims again")
	d = start.call(20, 27)
	check(d.play(13) and d.play(26) and d.reason == "boss" and d.winner == 0, "whoever stands on its target loses")
	d = start.call(20, 27)
	check(d.play(26) and d.play(28) and d.reason == "boss" and d.winner == 1, "also the one who moved first")
	var lost := 0
	for i in 200: # the medium bot sees the king coming
		d = Duel.new(i % 2)
		d.crown()
		check(d.king and d.target, "a round has a king")
		while not d.reason:
			var safe := false # somewhere else, out of the rival's reach
			for to in d.moves(d.turn):
				safe = safe or to != d.target and not Duel.reach[to].has(d.pos[1 - d.turn])
			var to := d.choose("medium")
			var under := to == d.target
			check(d.play(to), "legal with a king")
			lost += int(under and safe and not d.reason in ["hit", "stuck"])
			d.aim()
	# Now and then the other leaf loses too.
	check(lost < 8, "the medium bot walked under the king %d times" % lost)
	finished += 1


func bots() -> void:
	var slowest := 0
	for pair in [["medium", "easy", 60, .65], ["hard", "medium", 60, .55]]:
		var won := 0
		for i in pair[2]:
			var strong: int = i % 2
			var d := Duel.new(i / 2 % 2)
			if i % 4 < 2:
				d.crown()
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
		for a in ["idle", "hop", "fly", "land", "fall", "wet", "win", "sad"]:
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
