extends Node3D
## A match against the bot: the turns, the camera and the panels.

const WINS := 2
const PLAYER := {} # the catalog's default look
const BOT := {"color": "white", "hat": "straw", "neck": "scarf_red"} # as on the server
const MAX_WIDTH := 480.0

var level := "medium"
var duel: Duel
var score: Array[int] = [0, 0]
var first := 0
var busy := false ## a move is playing out
var game := 0 ## goes up with every round, so a wait from an older one can tell
var ducks: Array[Duck] = []
var shake := 0.0
var _rest := Transform3D() ## the camera when nothing shakes it
var _still := false ## the phone asks for less motion

@onready var pond: Pond = $Pond
@onready var camera: Camera3D = $Camera
@onready var top: Control = %Top
@onready var low: Control = %Low


func _ready() -> void:
	randomize()
	_still = DisplayServer.accessibility_should_reduce_animation() == 1
	for look in [PLAYER, BOT]:
		var duck := Duck.new()
		add_child(duck)
		duck.wear(look)
		ducks.append(duck)
		[%MyFace, %RivalFace][ducks.size() - 1].draw_duck(look)
	for b: Button in %Levels.get_children():
		b.pressed.connect(start_match.bind(b.name.to_lower()))
	%Next.pressed.connect(start_round)
	# shortcut: only resolution is capped, add a low-effects setting if real phones stutter
	get_viewport().scaling_3d_scale = minf(1, 1080.0 / DisplayServer.window_get_size().x)
	get_viewport().size_changed.connect(fit)
	top.resized.connect(fit)
	low.resized.connect(fit)
	start_match(level)
	fit()


func start_match(with: String) -> void:
	level = with
	score = [0, 0]
	first = randi() % 2
	start_round()


func start_round() -> void:
	if score.max() == WINS:
		score = [0, 0]
	game += 1
	busy = false
	Engine.time_scale = 1
	duel = Duel.new(first)
	first = 1 - first
	pond.reset(duel)
	for i in 2:
		ducks[i].stand(Pond.at(duel.pos[i]))
	face_off()
	next_turn()


## Each duck looks at its rival, but turned enough for its face to be seen.
func face_off() -> void:
	for i in 2:
		var d := (Pond.at(duel.pos[1 - i]) - Pond.at(duel.pos[i])).normalized()
		ducks[i].facing = atan2(d.x * .7, d.z * .5 + .9)
		ducks[i].calm(duel.moves(i).size() < 3)


func next_turn() -> void:
	show_state()
	if not duel.reason and duel.turn == 1:
		bot_turn()


func bot_turn() -> void:
	var id := game
	var here := duel
	var strength := level
	var answer: Array[int] = []
	# The hard bot thinks long enough to drop frames, so it does not think on this thread.
	var task := WorkerThreadPool.add_task(func() -> void: answer.append(here.choose(strength)))
	await get_tree().create_timer(.7).timeout
	while not WorkerThreadPool.is_task_completed(task):
		await get_tree().process_frame
	WorkerThreadPool.wait_for_task_completion(task)
	if id == game:
		play(answer[0])


func play(to: int) -> void:
	var id := game
	var me := duel.turn
	var from := duel.pos[me]
	if busy or not duel.play(to):
		return
	busy = true
	show_state()
	var duck := ducks[me]
	var a := Pond.at(from)
	var b := Pond.at(to)
	var fly := Duel.is_fly(from, to)
	var time := .85 if fly else .42
	duck.facing = atan2(b.x - a.x, b.z - a.z)
	duck.act("fly" if fly else "hop")
	duck.travel(b, .12, time, 1.55 if fly else .45)
	if not await wait(.12, id):
		return
	pond.push(from, -1.6)
	if not await wait(.18, id):
		return
	pond.sink(from)
	pond.ripple(a, .9)
	pond.spray(a)
	if not await wait(time - .18, id):
		return
	duck.act("land")
	pond.push(to, -2.6 if fly else -1.5)
	pond.ripple(b, 1.0 if fly else .6)
	if fly:
		pond.spray(b)
	if duel.reason == "cup":
		if not await knock_off(ducks[1 - me], b, b - a, id):
			return
	elif not await wait(.3, id):
		return
	busy = false
	if duel.reason:
		finish(me)
	else:
		face_off()
	next_turn()


## CUP!: the rival tumbles over the nearest free side into the water.
func knock_off(duck: Duck, from: Vector3, push: Vector3, id: int) -> bool:
	# Off to one side, so the winner does not hide it when they stood at the edge.
	var side: Vector3
	if absf(push.x) > absf(push.z):
		side = Vector3(signf(push.x) * 2.95, 0, from.z + (.9 if from.z < 2 else -.9))
	else:
		side = Vector3(from.x + (.9 if from.x < 0 else -.9), 0, signf(push.z) * 3.3)
	duck.act("fall")
	duck.travel(side, 0, .95, 2)
	pop_cup()
	Input.vibrate_handheld(60)
	if not _still:
		shake = .14
		Engine.time_scale = .3
		await get_tree().create_timer(.35, true, false, true).timeout
		if id != game:
			return false
		Engine.time_scale = 1
	if not await wait(.85, id):
		return false
	duck.soak()
	pond.burst(duck.new_splash(), side)
	if not _still:
		shake = .12
	for strength in [1.0, .9, .7]:
		pond.ripple(side, strength)
		if not await wait(.2, id):
			return false
	return true


func pop_cup() -> void:
	var cup: Label = %Cup
	cup.pivot_offset = cup.size / 2
	cup.modulate.a = 1
	cup.scale = Vector2.ONE * (1.0 if _still else .2)
	var t := create_tween()
	t.tween_property(cup, "scale", Vector2.ONE, .4).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	t.tween_property(cup, "modulate:a", 0, .3).set_delay(.7)


## False if another round started meanwhile, and the caller must stop.
func wait(time: float, id: int) -> bool:
	await get_tree().create_timer(time).timeout
	return id == game


func finish(winner: int) -> void:
	score[winner] += 1
	ducks[winner].facing = 0
	ducks[winner].act("win")
	if duel.reason == "stuck":
		ducks[1 - winner].act("sad")


# ---- panels ----

func show_state() -> void:
	var over := duel.reason != "" and not busy
	var mine := duel.moves(0) if my_turn() else PackedInt32Array()
	pond.mark(duel.pos[0], duel.pos[1], mine)
	%Score.text = "%d – %d" % score
	for i in 2:
		var panel: PanelContainer = [%Me, %Rival][i]
		panel.theme_type_variation = "SeatOn" if not duel.reason and duel.turn == i else "Seat"
		panel.get_node("Row/Box/Moves").text = "%d hamle" % duel.moves(i).size()
	%Next.visible = over
	%Next.text = "Yeni maç" if score.max() == WINS else "Sonraki raunt"
	if over:
		%Message.text = ending()
	elif my_turn():
		%Message.text = "Rakibe dokun: CUP!" if mine.has(duel.pos[1]) else "Sıra sende: bir halkaya dokun"
	elif duel.reason:
		%Message.text = "CUP!" if duel.reason == "cup" else ""
	elif duel.turn == 1:
		%Message.text = "Bot düşünüyor…"


func ending() -> String:
	var won := duel.winner == 0
	var why: String
	if duel.reason == "cup":
		why = "Botu suya düşürdün." if won else "Bot üstüne kondu."
	else:
		why = "Botun gidecek yaprağı kalmadı." if won else "Gidecek yaprağın kalmadı."
	var what := "Maçı" if score.max() == WINS else "Raundu"
	return "%s %s %s" % [why, what, "kazandın!" if won else "bot kazandı."]


func my_turn() -> bool:
	return not busy and not duel.reason and duel.turn == 0


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and my_turn()):
		return
	var cell_px := camera.unproject_position(Vector3(.5, 0, 0)).distance_to(camera.unproject_position(Vector3(-.5, 0, 0)))
	var pick := -1
	var near := maxf(26, cell_px * .6)
	for to in duel.moves(0):
		var d := camera.unproject_position(Pond.at(to) + Vector3.UP * (.35 if to == duel.pos[1] else .1)).distance_to(event.position)
		if d < near:
			near = d
			pick = to
	if pick >= 0:
		play(pick)


# ---- camera ----

func _process(dt: float) -> void:
	shake = maxf(0, shake - dt * .3)
	camera.transform = _rest.translated(Vector3(randf_range(-shake, shake), randf_range(-shake, shake), 0))


## Keeps the panels off the notch and the board as large as fits between them.
func fit() -> void:
	var view := get_viewport().get_visible_rect().size
	var px := view.x / DisplayServer.window_get_size().x
	var safe := Rect2(DisplayServer.get_display_safe_area())
	var window := Rect2(DisplayServer.window_get_position(), DisplayServer.window_get_size())
	var phone := OS.has_feature("mobile")
	top.offset_top = 10 + (maxf(0, safe.position.y - window.position.y) * px if phone else 0.0)
	low.offset_bottom = -12 - (maxf(0, window.end.y - safe.end.y) * px if phone else 0.0)
	var half := minf(view.x - 24, MAX_WIDTH) / 2
	for panel in [top, low]:
		panel.offset_left = -half
		panel.offset_right = half

	var upper := top.position.y + top.size.y
	var lower := view.y - 190 + low.offset_bottom
	camera.fov = 42 if view.x < view.y else 34
	var dist := 6.0
	while dist < 32:
		dist *= 1.02
		var at := Vector3(0, dist * .72, dist * .694)
		_rest = Transform3D(Basis.looking_at(-at), at)
		camera.transform = _rest
		var box := Rect2(camera.unproject_position(Vector3(-3.15, 0, 2.6)), Vector2.ZERO)
		for p in [Vector3(3.15, 0, 2.6), Vector3(-3, 0, 3.3), Vector3(3, .9, -3)]:
			box = box.expand(camera.unproject_position(p))
		if box.size.x < view.x - 8 and box.size.y < lower - upper:
			# Slide the picture so the board sits midway between the panels.
			var unit := 2 * at.length() * tan(deg_to_rad(camera.fov) / 2) / view.y
			_rest.origin += _rest.basis.y * ((upper + lower) / 2 - box.get_center().y) * unit
			return
