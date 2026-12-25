class_name Menu
extends Control
## Everything outside a match: the ways to play, the profile with its wardrobe,
## and the wait for a rival. One of the three sheets is open at a time.

signal play_bot
signal look_changed(loadout: Dictionary)

const SLOTS := {"duck": "Ördek", "color": "Renk", "hat": "Şapka", "neck": "Boyun", "splash": "CUP!"}
const PROBLEMS := {
	"offline": "Sunucuya ulaşılamadı. Bota karşı internetsiz oynayabilirsin.",
	"no_room": "Bu kodla açık bir oda yok.",
	"room_full": "Bu oda dolu.",
	"server_full": "Sunucu şu an dolu, birazdan tekrar dene.",
}

var _wearing := {}
var _waiting_since := 0
var _seeking := "" ## the mode being looked for
var _asking := 0 ## goes up when a request is given up, so its answer is ignored


func _ready() -> void:
	%Ranked.pressed.connect(seek.bind("ranked"))
	%Stranger.pressed.connect(seek.bind("online"))
	%Friend.pressed.connect(func() -> void: show_sheet(%FriendSheet))
	%Bot.pressed.connect(play_bot.emit)
	%Card.pressed.connect(open_profile)
	%Done.pressed.connect(_save_profile)
	%Host.pressed.connect(func() -> void: enter("friend", "/v1/rooms", {"mode": "friend"}))
	%Join.pressed.connect(_join)
	%Code.text_submitted.connect(func(_t: String) -> void: _join())
	%FriendBack.pressed.connect(back)
	%Copy.pressed.connect(func() -> void:
		DisplayServer.clipboard_set(%WaitCode.text)
		%Copy.text = "Kopyalandı")
	%Cancel.pressed.connect(back)
	Online.profile_changed.connect(_draw_card)


func open() -> void:
	show()
	show_sheet(%Home)
	say("")
	_draw_card()
	Online.sync()


func close() -> void:
	_asking += 1
	_seeking = ""
	hide()


func say(text: String) -> void:
	%Say.text = text
	%Say.visible = text != ""


func show_sheet(sheet: Control) -> void:
	for s in [%Home, %ProfileSheet, %FriendSheet, %WaitSheet]:
		s.visible = s == sheet
	%Card.visible = sheet != %ProfileSheet
	say("")


## False when there is nothing to go back from.
func back() -> bool:
	if %Home.visible:
		return false
	if %ProfileSheet.visible:
		_save_profile()
		return true
	_asking += 1
	_seeking = ""
	Online.leave()
	show_sheet(%Home)
	return true


func _process(_dt: float) -> void:
	if %WaitSheet.visible and _seeking != "friend":
		%WaitTitle.text = "Rakip aranıyor… %d sn" % ((Time.get_ticks_msec() - _waiting_since) / 1000)
	# Keeps the text fields above the phone's keyboard.
	if not DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		return
	var px := get_viewport_rect().size.y / DisplayServer.window_get_size().y
	%Sheets.position.y = -DisplayServer.virtual_keyboard_get_height() * px


# ---- finding a match ----

func seek(mode: String) -> void:
	enter(mode, "/v1/rooms", {"mode": mode})


func _join() -> void:
	var code: String = %Code.text.strip_edges().to_upper()
	if code.length() != 6:
		say("Kod 6 harf ve rakamdan oluşur.")
		return
	enter("friend", "/v1/rooms/%s/join" % code.uri_encode(), {})


func enter(mode: String, path: String, body: Dictionary) -> void:
	_asking += 1
	var id := _asking
	_seeking = mode
	_waiting_since = Time.get_ticks_msec()
	show_sheet(%WaitSheet)
	%WaitCode.hide()
	%Copy.hide()
	%WaitTitle.text = "Bağlanıyor…"
	%WaitHint.text = {"ranked": "Kazanınca lig puanı alırsın, kaybedince verirsin.", "online": "10 saniyede kimse gelmezse karşına bot çıkar.", "friend": ""}[mode]
	var wrong := await Online.enter(path, body)
	if id != _asking: # given up meanwhile
		if not wrong and not _seeking:
			Online.leave()
		return
	if wrong:
		_seeking = ""
		show_sheet(%FriendSheet if mode == "friend" else %Home)
		say(PROBLEMS.get(wrong, "Bir sorun oldu, tekrar dene."))


## The room is open and nobody has come yet.
func waiting(s: Dictionary) -> void:
	if s.mode != "friend":
		return
	%WaitTitle.text = "Arkadaşın bekleniyor"
	%WaitHint.text = "Bu kodu arkadaşına gönder. Oyunda \"Arkadaşınla oyna\" deyip kodu yazsın."
	%WaitCode.text = s.code
	%WaitCode.show()
	%Copy.text = "Kodu kopyala"
	%Copy.show()


func room_closed() -> void:
	if not %WaitSheet.visible:
		return
	if _seeking == "friend":
		show_sheet(%FriendSheet)
		say("Odanın süresi doldu, yeni bir oda kur.")
	else: # the connection dropped while waiting: get back in line
		seek(_seeking)


# ---- profile ----

func _draw_card() -> void:
	var p := Online.profile
	%Card/Row/Face.draw_duck(p.loadout)
	%Name.text = p.name
	_draw_rank(%Rank, %Bar)


func _draw_rank(label: Label, bar: ProgressBar) -> void:
	var rank: Dictionary = Online.profile.rank
	label.text = "%s · %d puan" % [Online.league_name(rank), rank.points]
	bar.visible = rank.has("goal")
	bar.max_value = rank.get("goal", 1)
	bar.value = rank.points
	var fill: StyleBoxFlat = bar.get_theme_stylebox("fill").duplicate()
	fill.bg_color = Online.league_color(rank)
	bar.add_theme_stylebox_override("fill", fill)


func open_profile() -> void:
	show_sheet(%ProfileSheet)
	var p := Online.profile
	%NameEdit.text = p.name
	_draw_rank(%BigRank, %BigBar)
	%Stats.text = "%d maç · %d galibiyet" % [p.played, p.won]
	_wearing = Duck.catalog()["default"].merged(p.loadout, true)
	for c in %Wardrobe.get_children():
		c.free()
	for slot in Duck.catalog().slots:
		var mine: Array = Duck.catalog().items.filter(func(i: Dictionary) -> bool:
			return i.slot == slot and (i.get("starter", false) or p.owned.any(func(o: Dictionary) -> bool: return o.slot == slot and o.id == i.id)))
		if mine.size() < 2:
			continue # nothing to choose
		var title := Label.new()
		title.text = SLOTS.get(slot, slot)
		%Wardrobe.add_child(title)
		var row := HFlowContainer.new()
		row.size_flags_horizontal = SIZE_EXPAND_FILL
		%Wardrobe.add_child(row)
		var one := ButtonGroup.new()
		for item in mine:
			var b := Button.new()
			b.theme_type_variation = "Chip"
			b.toggle_mode = true
			b.button_group = one
			b.button_pressed = item.id == _wearing[slot]
			b.text = item.name.tr
			b.custom_minimum_size.y = 44
			b.pressed.connect(func() -> void:
				_wearing[slot] = item.id
				look_changed.emit(_wearing))
			row.add_child(b)


func _save_profile() -> void:
	var called: String = %NameEdit.text.strip_edges()
	if called.is_empty():
		say("Bir isim yaz.")
		return
	if called != Online.profile.name or _wearing != Duck.catalog()["default"].merged(Online.profile.loadout, true):
		Online.edit(called, _wearing.duplicate())
	show_sheet(%Home)
