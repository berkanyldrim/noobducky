class_name Talk
extends Control
## What the players say to each other in a match: emotes and texts pop up over
## their chickens, and the chat sheet lists the texts. Nothing of it is kept.

signal emote(id: String)
signal text(line: String)
signal block
signal report ## also blocks

const EMOTES := {"hi": "Selam", "laugh": "Gülmek", "love": "Bayıldım", "wow": "Vay canına", "cool": "Havalı", "sleepy": "Uykum geldi", "cry": "Ağlamak", "angry": "Kızgın"} ## as on the server
const SHOWN_MS := 3500

var chickens: Array[Chicken] = []
var _seen := -1 ## the last line shown; -1 before the first state of a match
var _until: Array[int] = [0, 0]
var _unread := false
var _heard := false ## the rival wrote something
var _over := false
var _low := 0.0
var _emote_button: Button
var _chat_button: Button
var _sure: Button ## tapped once, and asks to be tapped again

@onready var _bubbles: Array[PanelContainer] = [%Mine, %Theirs]


func _ready() -> void:
	for id: String in EMOTES:
		var b := Button.new()
		b.theme_type_variation = "Chip"
		b.icon = load("res://emotes/%s.svg" % id)
		b.add_theme_constant_override("icon_max_width", 46)
		b.accessibility_name = EMOTES[id]
		b.custom_minimum_size = Vector2(0, 72)
		b.size_flags_horizontal = SIZE_EXPAND_FILL
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		for state in ["normal", "hover", "pressed"]: # the faces keep their own colours
			b.add_theme_color_override("icon_%s_color" % state, Color.WHITE)
		b.pressed.connect(func() -> void:
			%Emotes.hide()
			emote.emit(id))
		%Faces.add_child(b)
	%Close.pressed.connect(back)
	%Agree.pressed.connect(func() -> void:
		Online.agree()
		_open(%Chat, true))
	%Send.pressed.connect(_send)
	%Line.text_submitted.connect(func(_t: String) -> void: _send())
	%Block.pressed.connect(func() -> void: _ask_twice(%Block, block))
	%Report.pressed.connect(func() -> void: _ask_twice(%Report, report))


## The two buttons that open the sheets stand in the panel below the board.
func use(for_emotes: Button, for_chat: Button) -> void:
	_emote_button = for_emotes
	_chat_button = for_chat
	for_emotes.pressed.connect(func() -> void: _open(%Emotes, not %Emotes.visible))
	for_chat.pressed.connect(func() -> void: _open(%Chat, not %Chat.visible))


## A new match. against_bot: there is nobody to write to.
func begin(against_bot: bool) -> void:
	_seen = 0 if against_bot else -1
	_heard = false
	_over = false
	_unread = false
	_until = [0, 0]
	%Block.disabled = false
	%Report.disabled = false
	_emote_button.show()
	_chat_button.visible = not against_bot
	for c in %Lines.get_children():
		c.free()
	back()


## False when nothing was open.
func back() -> bool:
	var was: bool = %Emotes.visible or %Chat.visible
	_open(%Emotes, false)
	return was


func _open(sheet: Control, on: bool) -> void:
	%Emotes.visible = on and sheet == %Emotes
	%Chat.visible = on and sheet == %Chat
	%Line.release_focus()
	_calm()
	if %Chat.visible:
		_unread = false
		%Rules.visible = not Online.agreed
		%Room.visible = Online.agreed
		_scroll()
	_draw_button()


## lines: the talk of a snapshot, with "seat" 0 for the player.
func take(lines: Array, chat: bool, quiet: bool, over: bool) -> void:
	var news := lines.filter(func(l: Dictionary) -> bool: return l.n > _seen)
	for l: Dictionary in news:
		if _seen >= 0: # what was said before a reconnect is not news
			pop(l)
		if l.has("text"):
			_heard = _heard or l.seat == 1
			_unread = _unread or l.seat == 1 and not %Chat.visible and _seen >= 0
			_add_line(l)
	_seen = maxi(_seen, 0)
	if news:
		_seen = news[-1].n
	if over or quiet:
		_until = [0, 0]
		%Emotes.hide()
		for c in %Lines.get_children():
			c.queue_free()
	_emote_button.visible = not over and not quiet
	_chat_button.visible = chat or _heard and not quiet
	if not _chat_button.visible or over and not _over:
		%Chat.hide()
	_over = over
	%Write.visible = chat
	%Report.visible = _heard
	%Gone.visible = over
	_draw_button()


func pop(l: Dictionary) -> void:
	Sound.play("cluck1", .15)
	var b := _bubbles[l.seat]
	b.get_node("Text").visible = l.has("text")
	b.get_node("Face").visible = l.has("emote")
	if l.has("text"):
		var words: Label = b.get_node("Text")
		words.text = l.text
		var font := words.get_theme_font("font")
		words.custom_minimum_size.x = minf(200, font.get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, words.get_theme_font_size("font_size")).x + 2)
	elif EMOTES.has(l.emote):
		b.get_node("Face").texture = load("res://emotes/%s.svg" % l.emote)
	else:
		return # from a newer app
	b.size = Vector2.ZERO
	_until[l.seat] = Time.get_ticks_msec() + SHOWN_MS
	b.pivot_offset = Vector2(b.size.x / 2, b.size.y)
	if DisplayServer.accessibility_should_reduce_animation() != 1:
		b.scale = Vector2.ONE * .3
		create_tween().tween_property(b, "scale", Vector2.ONE, .3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func say(note: String) -> void:
	%Note.text = note
	%Note.visible = note != ""


func _process(_dt: float) -> void:
	for i in 2:
		var b := _bubbles[i]
		b.visible = Time.get_ticks_msec() < _until[i] and not %Chat.visible
		if b.visible:
			var head := get_viewport().get_camera_3d().unproject_position(chickens[i].position + Vector3.UP * 1.25)
			b.position = head - Vector2(b.size.x / 2, b.size.y)
	if _bubbles[0].visible and _bubbles[1].visible and _bubbles[0].get_rect().intersects(_bubbles[1].get_rect()):
		var right := 0 if _bubbles[0].position.x > _bubbles[1].position.x else 1
		var push := (_bubbles[1 - right].get_rect().end.x + 6 - _bubbles[right].position.x) / 2
		_bubbles[right].position.x += push
		_bubbles[1 - right].position.x -= push
	for b in _bubbles:
		b.position = b.position.clamp(Vector2(8, 8), size - b.size - Vector2(8, 8))
	if %Chat.visible and DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		var px := size.y / DisplayServer.window_get_size().y
		%Chat.offset_bottom = minf(_low, -8 - DisplayServer.virtual_keyboard_get_height() * px)
		%Chat.offset_top = %Chat.offset_bottom


## Puts the sheets where the panels are, see main.gd.
func fit(half: float, bottom: float, panels_top: float) -> void:
	_low = bottom
	for sheet: Control in [%Emotes, %Chat]:
		sheet.offset_left = -half
		sheet.offset_right = half
		sheet.offset_bottom = bottom if sheet == %Chat else panels_top - 8
		sheet.offset_top = sheet.offset_bottom


func _add_line(l: Dictionary) -> void:
	var row := Label.new()
	row.text = l.text
	row.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_theme_font_size_override("font_size", 16)
	row.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if l.seat == 0 else HORIZONTAL_ALIGNMENT_LEFT
	var box := PanelContainer.new()
	box.theme_type_variation = "Said"
	box.add_child(row)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left" if l.seat == 0 else "margin_right", 56)
	margin.add_child(box)
	%Lines.add_child(margin)
	_scroll()


func _scroll() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	%Scroll.scroll_vertical = int(%Scroll.get_v_scroll_bar().max_value)


func _send() -> void:
	var line: String = %Line.text.strip_edges()
	if line:
		%Line.text = ""
		say("")
		text.emit(line)


## The server refused a line: the player gets it back to change it.
func refused(line: String, why: String) -> void:
	if not %Line.text:
		%Line.text = line
	say(why)


func _draw_button() -> void:
	_chat_button.get_node("Dot").visible = _unread


func _ask_twice(b: Button, done: Signal) -> void:
	if _sure != b:
		_calm()
		_sure = b
		say("Bu oyuncu engellenir ve yazışma incelememiz için gönderilir. Onaylamak için bir daha dokun." if b == %Report else "Bir daha eşleşmezsiniz. Onaylamak için bir daha dokun.")
		return
	_calm()
	b.disabled = true
	done.emit()


func _calm() -> void:
	_sure = null
	say("")
