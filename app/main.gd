extends Node3D
## The board, and the match on it: against the bot on this phone, or online,
## where the server decides and this only shows what it says.

const WINS := 2
const BOT := {"color": "brown", "hat": "straw", "neck": "scarf_red"} # as on the server
const MAX_WIDTH := 480.0
const TAKEN := { # what an item does, for the player and for the rival
	"wings": ["Altın kanat! Bir kez her yöne 3 kareye kadar uçarsın", "%s altın kanat aldı: her yöne 3 kare uçabilir"],
	"shield": ["Kalkan! İlk tehlikede seni bir el korur", "%s kalkan aldı: ilk tehlikede bir el korunur"],
	"corn": ["Mısır! Bir hamle daha yap", "%s mısır yedi, bir daha oynuyor"],
}
const MENU_CELL := 20 ## where the player's chicken stands behind the menu

var mode := "" ## "" in the menu, "bot", or a mode of the server
var level := "medium"
var duel: Duel
var names: Array[String] = ["Sen", "Bot"]
var score: Array[int] = [0, 0]
var first := 0
var straw := 0 ## the bales of a match with the bot
var busy := false ## a move is playing out
var game := 0 ## goes up with every round, so a wait from an older one can tell
var chickens: Array[Chicken] = []
var shake := 0.0
var latest := {} ## the server's newest state of an online match
var shown_round := 0
var sent_seq := 0 ## the state our last move answered; anything up to it is old news
var turn_ends := 0
var leaving_until := 0 ## a second tap on Back before this gives up the match
var _rest := Transform3D() ## the camera when nothing shakes it
var _you := Label3D.new() ## a sign over the player's chicken
var _slow := 0 ## how many effects are off, because the phone could not keep up
var _frames := 0
var _took := 0.0
var _still := false ## the phone asks for less motion
var _alike := false ## the two chickens have one colour
var _note := "" ## what the last move picked up
var _party := 0 ## the round whose end is celebrated

@onready var board: Board = $Board
@onready var boss: Boss = $Boss
var _boss := randi() % Duel.BOSSES.size() ## the last one the bot matches had
@onready var stage: Stage = $Stage
@onready var camera: Camera3D = $Camera
@onready var top: Control = %Top
@onready var low: Control = %Low
@onready var menu: Menu = %Menu
@onready var versus: Versus = %Versus
@onready var talk: Talk = %Talk


func _ready() -> void:
	randomize()
	add_child(Sound.new())
	%Mute.pressed.connect(func() -> void:
		Sound.turn(not Sound.effects)
		show_sound())
	_still = DisplayServer.accessibility_should_reduce_animation() == 1
	for i in 2:
		chickens.append(Chicken.new())
		add_child(chickens[i])
	_you.text = "Sen"
	_you.font_size = 64
	_you.outline_size = 24
	_you.pixel_size = .006
	_you.modulate = Color("ffce2e")
	_you.outline_modulate = Color("12444b")
	_you.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	add_child(_you)
	for b: Button in %Levels.get_children():
		b.pressed.connect(start_match.bind(b.name.to_lower()))
	%Next.pressed.connect(_on_next)
	%Back.pressed.connect(_on_back)
	talk.chickens = chickens
	talk.use(%EmoteButton, %ChatButton)
	talk.emote.connect(_on_emote)
	talk.text.connect(func(line: String) -> void:
		var wrong := await Online.tell("say", {"text": line})
		if wrong:
			talk.refused(line, Menu.PROBLEMS.get(wrong, Menu.PROBLEMS.offline)))
	talk.block.connect(func() -> void: _shun(["block"]))
	talk.report.connect(func() -> void: _shun(["report", "block"]))
	menu.play_bot.connect(func() -> void: start_match(level))
	menu.look_changed.connect(wear)
	menu.preview.connect(func(loadout: Dictionary) -> void: versus.open_briefly(loadout, BOT))
	Online.profile_changed.connect(func() -> void: # the server may know a newer look
		if not mode and not menu.dressing():
			wear(Online.profile.loadout))
	Online.snapshot.connect(_on_snapshot)
	Online.room_closed.connect(_on_room_closed)
	get_tree().quit_on_go_back = false
	get_viewport().scaling_3d_scale = minf(1, 900.0 / DisplayServer.window_get_size().x)
	get_viewport().size_changed.connect(fit)
	top.resized.connect(fit)
	low.resized.connect(fit)
	show_menu()


## The player's own look: the chicken's clothes and the theme of everything else.
func wear(loadout: Dictionary) -> void:
	chickens[0].wear(loadout)
	if Look.of(loadout) != Look.current:
		Look.paint(Look.of(loadout))
		Look.dress(self)
		_you.font = top.get_theme_default_font()
		boss.use_font(_you.font)
		stage.use_font(_you.font)
		menu.build_home()


func show_menu() -> void:
	mode = ""
	clear_round()
	Online.unwatch()
	duel = Duel.new()
	board.reset(duel)
	board.mark(0, 0, [])
	boss.follow(duel)
	wear(Online.profile.loadout)
	chickens[0].stand(Board.at(MENU_CELL))
	chickens[0].facing = 0
	chickens[1].hide()
	_you.hide()
	versus.hide()
	$Panels.hide()
	menu.open()
	fit()


func show_sound() -> void:
	%Mute.icon = preload("res://icons/sound.svg") if Sound.effects else preload("res://icons/sound_off.svg")
	%Mute.accessibility_name = "Sesi kapat" if Sound.effects else "Sesi aç"


func enter_match(kind: String, called: Array[String], looks: Array) -> void:
	mode = kind
	names = called
	show_sound()
	for i in 2:
		chickens[i].wear(looks[i])
		chickens[i].show()
		[%MyFace, %RivalFace][i].draw_chicken(looks[i])
	# Two chickens of one colour are hard to tell apart.
	var default: Dictionary = Chicken.catalog()["default"]
	_alike = looks[0].get("color", default.color) == looks[1].get("color", default.color)
	%Me.get_node("Row/Box/Name").text = names[0]
	%Rival.get_node("Row/Box/Name").text = names[1]
	menu.close()
	talk.begin(kind == "bot")
	$Panels.show()
	fit()


## Stops whatever still plays out.
func clear_round() -> void:
	game += 1
	busy = false
	shake = 0
	Engine.time_scale = 1
	set_stage(false)


func start_match(with: String) -> void:
	var from_menu := not mode
	level = with
	score = [0, 0]
	first = randi() % 2
	straw = Duel.new_bales()
	enter_match("bot", ["Sen", "Bot"], [Online.profile.loadout, BOT])
	if from_menu:
		place(Duel.new(first, straw))
		var id := game
		versus.open_briefly(Online.profile.loadout, BOT)
		await versus.hidden
		if id != game: # left meanwhile
			return
	start_round()


func start_round() -> void:
	if score.max() == WINS:
		score = [0, 0]
		straw = Duel.new_bales()
	var next := Duel.new(first, straw)
	first = 1 - first
	_boss = (_boss + 1) % Duel.BOSSES.size()
	next.enter(Duel.BOSSES[_boss])
	next.drop()
	place(next)
	next_turn()


func place(there: Duel) -> void:
	clear_round()
	duel = there
	board.reset(duel)
	boss.follow(duel)
	for i in 2:
		chickens[i].stand(Board.at(duel.pos[i]))
	_note = ""
	show_gear()
	face_off()


## The powers that the chickens hold.
func show_gear() -> void:
	for i in 2:
		chickens[i].hold(duel.wings[i], duel.shield[i])


func _on_next() -> void:
	if mode == "bot":
		start_round()
	elif mode == "friend":
		show_menu()
	else:
		var again := mode
		show_menu()
		menu.seek(again)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		if versus.visible and not mode:
			versus.hide()
		elif versus.visible and online():
			return # five seconds, and leaving would lose the match
		elif mode:
			_on_back()
		elif not menu.back():
			get_tree().quit()


func _on_back() -> void:
	if talk.back():
		return
	if online() and latest.phase != "finished" and Time.get_ticks_msec() > leaving_until:
		leaving_until = Time.get_ticks_msec() + 3000
		%Message.text = "Çıkarsan maçı kaybedersin. Çıkmak için bir daha dokun."
		return
	if online():
		Online.leave()
	show_menu()


# ---- talk ----

func _on_emote(id: String) -> void:
	if online():
		Online.tell("say", {"emote": id})
	else:
		talk.pop({"seat": 0, "emote": id})
	var against_bot: bool = not online() or in_seats(latest.players)[1].has("bot")
	if against_bot and randf() < .6:
		var here := mode
		await get_tree().create_timer(randf_range(.8, 1.8)).timeout
		if mode == here and not versus.visible:
			talk.pop({"seat": 1, "emote": Talk.EMOTES.keys().pick_random()})


func _shun(calls: Array) -> void:
	for call: String in calls:
		var wrong := await Online.tell(call)
		if wrong:
			talk.say(Menu.PROBLEMS.get(wrong, Menu.PROBLEMS.offline))
			return
	talk.back()
	%Message.text = "Oyuncu engellendi." if calls.size() == 1 else "Şikâyetin bize ulaştı, oyuncu engellendi."


# ---- online ----

func online() -> bool:
	return mode != "" and mode != "bot"


## Seats are the server's; on the screen the player is always 0.
func seat(server_seat: float) -> int:
	return int(server_seat) if latest.you == 0 else 1 - int(server_seat)


func in_seats(pair: Array) -> Array:
	return pair if latest.you == 0 else [pair[1], pair[0]]


func _on_snapshot(s: Dictionary) -> void:
	var only_talk: bool = online() and s.code == latest.code and s.seq == latest.seq
	latest = s
	if only_talk:
		take_talk()
		return
	if s.phase == "waiting":
		menu.waiting(s)
		return
	turn_ends = Time.get_ticks_msec() + int(s.ms_left)
	var players := in_seats(s.players)
	if not online():
		shown_round = 0
		sent_seq = 0
		leaving_until = 0
		enter_match(s.mode, [players[0].name, players[1].name], players.map(func(p: Dictionary) -> Dictionary: return p.loadout))
		place(Duel.from_server(s.blocked, [8, 27] as Array[int], 0, {}, [], [0, 0], [false, false], s.bales)) # until the first round, which never comes if the rival leaves
	take_talk()
	if s.phase == "starting":
		versus.open(players, s.mode == "ranked", int(s.ms_left))
		return
	versus.hide()
	if not busy:
		follow()


func take_talk() -> void:
	var lines: Array = latest.talk.map(func(l: Dictionary) -> Dictionary: return l.merged({"seat": seat(l.seat)}, true))
	talk.take(lines, latest.chat, latest.get("quiet", false), latest.phase == "finished")


## Moves the board towards the server's newest state: plays the last move when
## that is all that is missing, and otherwise jumps there.
func follow() -> void:
	var s := latest
	if s.seq <= sent_seq:
		return
	var there := Duel.from_server(s.blocked, [int(in_seats(s.pos)[0]), int(in_seats(s.pos)[1])] as Array[int], seat(s.turn), s.get("boss", {}), s.items, in_seats(s.shield), in_seats(s.wings), s.bales)
	var last: Variant = s.get("last")
	if s.round != shown_round:
		shown_round = s.round
		place(there)
	elif last and not duel.reason and duel.turn == seat(last.seat) and duel.pos[duel.turn] == int(last.from) and duel.moves(duel.turn).has(int(last.to)):
		play(int(last.to))
		return
	elif s.round and (duel.pos != there.pos or duel.blocked != there.blocked or duel.boss_at != there.boss_at):
		place(there)
	elif duel.danger != there.danger: # the boss has chosen
		duel.goal = there.goal
		duel.danger = there.danger
		duel.boss_wait = there.boss_wait
		boss.aim(duel)
	duel.items = there.items
	board.serve(duel.items)
	score.assign(in_seats(s.score))
	if s.get("result") and not duel.reason:
		duel.reason = s.result.reason
		duel.winner = seat(s.result.winner)
		pose_end()
	show_state()


func _on_room_closed() -> void:
	if not mode:
		menu.room_closed()
	elif latest.phase != "finished":
		show_menu()
		menu.say("Maç kapandı.")


## Each chicken looks at its rival, but turned enough for its face to be seen.
func face_off() -> void:
	for i in 2:
		var d := (Board.at(duel.pos[1 - i]) - Board.at(duel.pos[i])).normalized()
		chickens[i].facing = atan2(d.x * .7, d.z * .5 + .9)
		chickens[i].calm(duel.moves(i).size() < 3)


func next_turn() -> void:
	show_state()
	if mode == "bot" and not duel.reason and duel.turn == 1:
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
	var lair := duel.boss_at
	var end := duel.goal
	var aimed := duel.danger
	var got: String = duel.items.get(to, "")
	if busy or not duel.play(to):
		return
	busy = true
	_note = ""
	show_state()
	var chicken := chickens[me]
	var a := Board.at(from)
	var b := Board.at(to)
	var fly := Duel.is_fly(from, to)
	var walk := not fly and duel.reason != "hit" # it jumps on a rival
	var time := .85 if fly else .62 if walk else .42
	var leaves := time * .6 if walk else .18 # when it is off the tile, after the crouch
	if duel.shield[me] != Duel.RAISED: # moving used it up
		chicken.lower()
	chicken.facing = atan2(b.x - a.x, b.z - a.z)
	chicken.act("fly" if fly else "walk" if walk else "hop")
	Sound.play("fly" if fly else "cluck%d" % randi_range(1, 3), .08)
	chicken.travel(b, .12, time, 1.55 if fly else 0.0 if walk else .45)
	if not await wait(.12, id):
		return
	board.push(from, -.5 if walk else -1.6)
	if fly:
		board.burst(chicken.new_plumes(), a + Vector3.UP * .5)
	if not await wait(leaves, id):
		return
	board.lay(from)
	Sound.play("lay", .06)
	board.shock(a, .2 if walk else .5)
	if not await wait(time - leaves, id):
		return
	if walk:
		chicken.calm()
	else:
		chicken.act("land")
	board.push(to, -2.6 if fly else -.6 if walk else -1.5)
	board.shock(b, 1.0 if fly else .25 if walk else .6)
	board.wave(b, 1.0 if fly else .5)
	Sound.play("land" if fly else "step", .08)
	if fly:
		board.dust(b)
	if got:
		board.take(to)
		Sound.play(got)
		_note = TAKEN[got][0] if me == 0 else TAKEN[got][1] % names[1]
	show_gear()
	if duel.reason == "hit":
		if not await knock_off(chickens[1 - me], b, b - a, id):
			return
	elif not await wait(.3, id):
		return
	if duel.danger == aimed:
		boss.aim(duel)
	elif not await boss_strikes(lair, end, Duel.cells(aimed), id):
		return
	busy = false
	if duel.reason:
		if mode == "bot":
			score[duel.winner] += 1
		pose_end()
	else:
		face_off()
		if mode == "bot": # online the server aims
			duel.aim()
			boss.aim(duel)
			duel.drop()
			board.serve(duel.items)
	next_turn()
	if online():
		follow()


## The boss strikes `cells`: tiles break, and whoever it catches is thrown off. A
## shield throws it back when it would land on one.
func boss_strikes(from: int, end: int, cells: PackedInt32Array, id: int) -> bool:
	var a := Boss.home(from)
	var b := Boss.home(end)
	var thrown := end != duel.boss_at
	if thrown:
		b = b.move_toward(a, .8) if duel.boss == "bull" else b + Vector3.UP * 1.05
	var hurt: Chicken = chickens[1 - duel.winner] if duel.reason == "boss" else null
	var where := Board.at(duel.pos[1 - duel.winner]) if hurt else b
	boss.aim(duel) # takes the old marks away
	boss.strike(b, cells)
	if duel.boss in ["frog", "mole"] and not thrown:
		board.push(from, -2)
		board.drop(from)
	if from != Duel.NONE:
		board.dust(a)
		board.shock(a, .9)
	if hurt and cells.has(duel.pos[duel.winner]) and not duel.saved.has(duel.winner): # both are in its way, but the winner jumps clear
		var lucky := duel.pos[duel.winner]
		chickens[duel.winner].act("fly")
		chickens[duel.winner].travel(Board.at(lucky), .1, Boss.TIME, 1.4, .75 if lucky == duel.boss_at else 0.0)
	# The boss reaches a loser on its way before the end of it.
	if not await wait(Boss.TIME * (minf(1, a.distance_to(where) / a.distance_to(b)) if hurt and duel.boss in ["bull", "frog"] else 1.0), id):
		return false
	Sound.play("stone" if duel.boss == "crow" else "land")
	for i in duel.saved:
		chickens[i].block()
	if thrown:
		boss.bounce(Boss.home(duel.boss_at))
	board.wave(b if from != Duel.NONE else Board.at(cells[0]), 1)
	for cell in cells if duel.boss == "crow" else PackedInt32Array([end]):
		board.push(cell, -3)
		board.shock(Board.at(cell), 1.2)
		if duel.boss != "crow":
			board.dust(Board.at(cell))
		elif duel.broken >> cell & 1 and (not hurt or cell != duel.pos[duel.winner]):
			board.drop(cell)
	if hurt:
		return await knock_off(hurt, where, where - a, id)
	return await wait(.25, id)


## The loser tumbles off the board, head first into the lawn.
func knock_off(chicken: Chicken, from: Vector3, push: Vector3, id: int) -> bool:
	# In front of the board or behind it: the sides are out of the picture.
	var side := Vector3(clampf(from.x + signf(push.x) * .7, -2.6, 2.6), Board.GROUND, 3.95 if from.z > -1 else -3.95)
	chicken.hold(false, 0)
	chicken.act("fall")
	chicken.travel(side, 0, .95, 2)
	board.burst(chicken.new_plumes(18), from + Vector3.UP * .6)
	pop_hit()
	Sound.play("hit")
	Input.vibrate_handheld(60)
	if not _still:
		shake = .14
		Engine.time_scale = .3
		await get_tree().create_timer(.35, true, false, true).timeout
		if id != game:
			return false
		Engine.time_scale = 1
	Sound.play("fall")
	if not await wait(.85, id):
		return false
	chicken.soak()
	board.burst(chicken.new_splash(), side)
	if not _still:
		shake = .12
	return await wait(.6, id)


func pop_hit() -> void:
	var hit: Label = %Hit
	hit.pivot_offset = hit.size / 2
	hit.modulate.a = 1
	hit.scale = Vector2.ONE * (1.0 if _still else .2)
	var t := create_tween()
	t.tween_property(hit, "scale", Vector2.ONE, .4).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	t.tween_property(hit, "modulate:a", 0, .3).set_delay(.7)


## False if another round started meanwhile, and the caller must stop.
func wait(time: float, id: int) -> bool:
	await get_tree().create_timer(time).timeout
	return id == game


func pose_end() -> void:
	chickens[duel.winner].facing = 0
	chickens[duel.winner].act("win")
	if not duel.reason in ["hit", "boss"]:
		chickens[1 - duel.winner].act("sad")
	# After the last round the egg waits for the stage.
	if latest.phase == "finished" if online() else score.max() == WINS:
		return
	if not duel.reason in ["hit", "boss"]:
		chickens[1 - duel.winner].egg(.4)


## A won match ends on the stage, a moment after its last move.
func celebrate() -> void:
	if _party == game:
		return
	_party = game
	var id := game
	if not await wait(1.7, id):
		return
	var veil: ColorRect = $Vignette/Veil
	veil.color = $Air.environment.background_color
	veil.modulate.a = 0
	veil.show()
	var t := create_tween()
	t.tween_property(veil, "modulate:a", 1, .22)
	t.tween_callback(func() -> void:
		if id == game:
			set_stage(true)
			stage.open(chickens, duel.winner, names, _still)
			if duel.winner == 0: # an egg breaks on a loser's head
				Sound.play("won")
			fit()
			show_state())
	t.tween_property(veil, "modulate:a", 0, .4)
	t.tween_callback(veil.hide)


## Shows the stage in place of the board, or the board again.
func set_stage(on: bool) -> void:
	for n: Node3D in [board, $Garden, $Extra]:
		n.visible = not on
	$Shafts.visible = not on and _slow < 1
	_you.visible = _alike and not on
	low.get_node("Key").visible = not on
	%Picker.visible = mode == "bot" and not on
	if on:
		boss.hide()
	elif stage.visible:
		stage.close()
		fit()


# ---- panels ----

func show_state() -> void:
	var over := duel.reason != "" and not busy
	var mine := duel.moves(0) if my_turn() else PackedInt32Array()
	board.mark(duel.pos[0], duel.pos[1], mine, duel.danger)
	%Score.text = "%d – %d" % score
	%Title.text = "Raunt %d" % maxi(1, shown_round if online() else score[0] + score[1] + int(not over))
	if duel.boss:
		%Title.text += ": " + Boss.WORDS[duel.boss].name
	for i in 2:
		var panel: PanelContainer = [%Me, %Rival][i]
		Look.light_up(panel, not duel.reason and duel.turn == i)
		panel.get_node("Row/Box/Moves").text = "%d hamle" % duel.moves(i).size()
	if over and score.max() == WINS:
		celebrate()
		if stage.visible:
			%Title.text = "Kazandın!" if duel.winner == 0 else "Kaybettin"
	show_clock()
	%Next.visible = over and (mode == "bot" or latest.phase == "finished")
	%Next.text = "Menüye dön" if mode == "friend" else "Tekrar oyna" if online() else "Yeni maç" if score.max() == WINS else "Sonraki raunt"
	if over:
		%Message.text = ending()
	elif my_turn():
		%Message.text = "Rakibe dokun: GÜM!" if mine.has(duel.pos[1]) else _note if _note == TAKEN.corn[0] else Boss.WORDS[duel.boss].warn if duel.danger else _note if _note else "Altın kanadın var: her yöne 3 kareye kadar uçabilirsin" if duel.wings[0] else "Sıra sende: ışıklı bir kareye dokun"
	elif duel.reason:
		%Message.text = "GÜM!" if duel.reason == "hit" else Boss.WORDS[duel.boss].now if duel.reason == "boss" else ""
	elif duel.turn == 1:
		%Message.text = _note if _note else "%s düşünüyor…" % names[1]


func ending() -> String:
	var won := duel.winner == 0
	var why: String
	match duel.reason:
		"hit":
			why = "Rakibini tahtadan düşürdün." if won else "Rakibin üstüne kondu."
		"stuck":
			why = "Rakibinin gidecek karesi kalmadı." if won else "Gidecek karen kalmadı."
		"boss":
			why = Boss.WORDS[duel.boss]["won" if won else "lost"]
		"forfeit":
			why = "Rakibin maçı bıraktı." if won else "Üç kez süren doldu."
	var text := "%s %s %s" % [why, "Maçı" if score.max() == WINS else "Raundu", "kazandın!" if won else "kaybettin."]
	if mode == "ranked" and latest.phase == "finished":
		text += "\n" + ladder()
	if online() and latest.phase == "finished" and latest.result.get("earned"):
		var earned: int = in_seats(latest.result.earned)[0]
		if earned:
			text += "\n+%d Ekmek kırıntısı" % earned
		elif won or duel.reason != "forfeit":
			text += "\nBugünkü Ekmek kırıntısı sınırına ulaştın."
	return text


## What the match did to the player's place in the league.
func ladder() -> String:
	if not latest.result.get("ranks"):
		return "Lig puanın hesaplanıyor…"
	var was: Dictionary = in_seats(latest.players)[0].rank
	var now: Dictionary = in_seats(latest.result.ranks)[0]
	if now.league != was.league:
		return ("%s ligine çıktın! Puanın %d." if duel.winner == 0 else "%s ligine düştün. Puanın %d.") % [Online.league_name(now), now.points]
	return "%s: %d puan (%+d)" % [Online.league_name(now), now.points, now.points - was.points]


## Online every move has a time limit; it runs on the seat whose turn it is.
func show_clock() -> void:
	if not online() or busy or duel.reason:
		return
	var left := maxi(0, ceili((turn_ends - Time.get_ticks_msec()) / 1000.0))
	var label: Label = [%Me, %Rival][duel.turn].get_node("Row/Box/Moves")
	label.text = "%d hamle · %d sn" % [duel.moves(duel.turn).size(), left]


func my_turn() -> bool:
	return mode != "" and not versus.visible and not busy and not duel.reason and duel.turn == 0


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and my_turn()):
		return
	var cell_px := camera.unproject_position(Vector3(.5, 0, 0)).distance_to(camera.unproject_position(Vector3(-.5, 0, 0)))
	var pick := -1
	var near := maxf(26, cell_px * .6)
	for to in duel.moves(0):
		var d := camera.unproject_position(Board.at(to) + Vector3.UP * (.35 if to == duel.pos[1] else .1)).distance_to(event.position)
		if d < near:
			near = d
			pick = to
	if pick < 0:
		return
	if online():
		var seq: int = latest.seq
		sent_seq = seq
		send(seq, pick)
	play(pick)


## The move is already on the screen; if the server refuses it, go back.
func send(seq: int, to: int) -> void:
	if not await Online.move(seq, to) and online() and sent_seq == seq:
		sent_seq = 0
		if not busy:
			follow()


# ---- camera ----

## Turns effects off one by one while the picture stays under 40 frames a second.
func keep_up(dt: float) -> void:
	if _slow == 2 or dt > .15: # a scene being loaded says nothing
		return
	_frames += 1
	_took += dt
	if _frames < 120:
		return
	if _took / _frames > 1 / 40.0:
		_slow += 1
		match _slow:
			1:
				$Air.environment.ssao_enabled = false
				$Air.environment.glow_enabled = false
				$Shafts.hide()
				$Motes.hide()
			2:
				get_viewport().scaling_3d_scale *= .7
	_frames = 0
	_took = 0


func _process(dt: float) -> void:
	keep_up(dt)
	_you.position = chickens[0].position + Vector3.UP * 1.5
	show_clock()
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
	menu.offset_top = top.offset_top
	menu.offset_bottom = low.offset_bottom
	var half := minf(view.x - 24, MAX_WIDTH) / 2
	for panel in [top, low, menu]:
		panel.offset_left = -half
		panel.offset_right = half
	talk.fit(half, low.offset_bottom, low.position.y - view.y)

	if not mode: # the player's chicken above the menu
		camera.fov = 42
		var look := Board.at(MENU_CELL) + Vector3(0, .3, 0)
		_rest = Transform3D(Basis.looking_at(Vector3(0, -1.7, -5.2)), look + Vector3(0, 1.7, 5.2) * maxf(1, 480 / view.y))
		return
	if stage.visible: # both stands, with the arch behind them
		camera.fov = 42
		var away := Vector3(0, .16, 1) * maxf(7, 2.05 / tan(deg_to_rad(21)) / view.aspect())
		_rest = Transform3D(Basis.looking_at(-away), Vector3(.12, 1.1, 0) + away)
		return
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
		for p in [Vector3(3.15, 0, 2.6), Vector3(-3.45, .1, 3.45), Vector3(3.45, .1, 3.45), Vector3(3, .9, -3)]:
			box = box.expand(camera.unproject_position(p))
		if box.size.x < view.x - 8 and box.size.y < lower - upper:
			# Slide the picture so the board sits midway between the panels.
			var unit := 2 * at.length() * tan(deg_to_rad(camera.fov) / 2) / view.y
			_rest.origin += _rest.basis.y * ((upper + lower) / 2 - box.get_center().y) * unit
			return
