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
	bots()
	looks()
	links()
	check(finished == 4, "every part ran to its end")
	print("failed: %d" % failed if failed else "ok")
	quit(mini(failed, 1))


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
	check(d.play(15) and d.is_sunk(14) and d.turn == 1, "the left leaf sinks, turn passes")
	check(not d.play(14), "a sunk leaf is illegal")
	check(d.play(15) and d.reason == "cup" and d.winner == 1, "landing on the rival wins")
	check(not d.play(9), "nothing after the end")
	d = Duel.from_server([0.0, 5.0, 14.0], [15, 16] as Array[int], 1)
	check(d.turn == 1 and d.is_sunk(14) and not d.is_sunk(1) and d.moves(1).has(15), "takes over the server's round")
	d = Duel.new()
	d.pos = [14, 1]
	for c in Duel.reach[1]:
		d.sunk |= 1 << c
	check(d.play(20) and d.reason == "stuck" and d.winner == 0, "a rival with no move loses")
	finished += 1


func bots() -> void:
	var slowest := 0
	for pair in [["medium", "easy", 60, .65], ["hard", "medium", 20, .6]]:
		var won := 0
		for i in pair[2]:
			var strong: int = i % 2
			var d := Duel.new(i / 2 % 2)
			while not d.reason:
				var t := Time.get_ticks_msec()
				var to := d.choose(pair[0 if d.turn == strong else 1])
				slowest = maxi(slowest, Time.get_ticks_msec() - t)
				check(d.play(to), "bots play legal moves")
			won += int(d.winner == strong)
		print("%s beats %s: %d of %d" % [pair[0], pair[1], won, pair[2]])
		check(won >= pair[2] * pair[3], "%s is stronger than %s" % [pair[0], pair[1]])
	print("slowest bot move: %d ms" % slowest)
	finished += 1


## Every item in the catalog has its scene, and every duck keeps the contract.
func looks() -> void:
	var server := FileAccess.get_file_as_string("res://../config/cosmetics.json")
	check(server == FileAccess.get_file_as_string("res://cosmetics.json"), "app/cosmetics.json is a copy of config/cosmetics.json")
	for item in Duck.catalog().items:
		if item.slot == "color" or item.id == "none":
			continue
		var path := Duck.scene_path(item.slot, item.id)
		check(ResourceLoader.exists(path), "missing " + path)
		if item.slot != "duck":
			continue
		var model: Node = load(path).instantiate()
		for socket in ["socket_hat", "socket_neck"]:
			check(model.find_child(socket) is Node3D, item.id + " needs " + socket)
		var player: AnimationPlayer = model.find_child("AnimationPlayer")
		for a in ["idle", "hop", "fly", "land", "fall", "wet", "win", "sad"]:
			check(player and player.has_animation(a), item.id + " needs animation " + a)
		var names := {}
		for m: MeshInstance3D in model.find_children("*", "MeshInstance3D"):
			names[m.mesh.surface_get_material(0).resource_name] = true
		check(names.has("body") and names.has("wing"), item.id + " needs materials body and wing")
		model.free()
	finished += 1
