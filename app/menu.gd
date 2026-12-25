class_name Menu
extends Control
## Everything outside a match: the ways to play, the profile with its wardrobe,
## the account, the leaderboard and the wait for a rival. One sheet is open at a time.

signal play_bot
signal look_changed(loadout: Dictionary)

const SLOTS := {"duck": "Ördek", "color": "Renk", "hat": "Şapka", "neck": "Boyun", "splash": "CUP!"} ## what the duck wears
const PROBLEMS := {
	"offline": "Sunucuya ulaşılamadı. Bota karşı internetsiz oynayabilirsin.",
	"signed_out": "Oturumun kapandı, yeniden giriş yap.",
	"too_many": "Çok fazla deneme oldu, biraz bekleyip tekrar dene.",
	"no_mail": "Şu an e-posta gönderemiyoruz, sonra tekrar dene.",
	"bad_email": "E-posta adresini kontrol et.",
	"bad_code": "Kod yanlış ya da süresi dolmuş.",
	"bad_login": "E-posta ya da şifre yanlış.",
	"bad_password": "Şifre en az 8 karakter olmalı.",
	"bad_username": "Ördeğinin adı 3-16 harf, rakam ya da _ olmalı.",
	"username_taken": "Bu ördek adı alınmış, başka bir ad dene.",
	"bad_name": "Profil ismini yaz (en fazla 16 karakter).",
	"no_room": "Bu kodla açık bir oda yok.",
	"room_full": "Bu oda dolu.",
	"no_chat": "Bu maçta sohbet kapalı.",
	"bad_text": "Mesajın gönderilemedi, kısaltıp tekrar dene.",
	"stale": "Artık yapılamıyor, maç ilerledi.",
	"wrong_name": "Ördeğinin adı bu değil.",
	"in_match": "Önce süren maçını bitir.",
	"server_full": "Sunucu şu an dolu, birazdan tekrar dene.",
}

## What the account sheet asks for at each step, and what it does then.
const STEPS := {
	"signup": {"title": "Kayıt ol", "hint": "Online oynamak için bir hesap aç. E-postana bir kod göndereceğiz.", "fields": ["Email"], "go": "Kod gönder", "left": ["Hesabım var", "login"]},
	"register": {"title": "Kaydı tamamla", "hint": "%s adresine gelen kodu yaz. Rakiplerin ördeğinin adını görür.", "fields": ["MailCode", "Username", "ProfileName", "Password"], "go": "Hesabı aç"},
	"login": {"title": "Giriş yap", "hint": "", "fields": ["Email", "Password"], "go": "Giriş yap", "left": ["Kayıt ol", "signup"], "right": ["Şifremi unuttum", "forgot"]},
	"forgot": {"title": "Şifremi unuttum", "hint": "Hesabının e-postasını yaz, yeni şifre için kod gönderelim.", "fields": ["Email"], "go": "Kod gönder", "left": ["Giriş yap", "login"]},
	"reset": {"title": "Yeni şifre", "hint": "%s adresinde bir hesap varsa kod gönderdik. Kodu ve yeni şifreni yaz.", "fields": ["MailCode", "Password"], "go": "Şifreyi değiştir"},
	"delete": {"title": "Hesabı sil", "hint": "Hesabın, puanların ve eşyaların kalıcı olarak silinir, geri alınamaz. Onaylamak için ördeğinin adını yaz: %s", "fields": ["Username"], "go": "Hesabı kalıcı olarak sil"},
}
const RESEND_MS := 60_000 ## the server sends no second code before

var _wearing := {}
var _step := ""
var _then := Callable() ## what the player wanted before having to sign in
var _code_sent := 0
var _waiting_since := 0
var _seeking := "" ## the mode being looked for
var _asking := 0 ## goes up when a request is given up, so its answer is ignored


func _ready() -> void:
	for tab: Button in [%Dress, %Themes, %Backdrops]:
		tab.pressed.connect(_draw_wardrobe)
	%Done.pressed.connect(_save_profile)
	%Host.pressed.connect(func() -> void: enter("friend", "/v1/rooms", {"mode": "friend"}))
	%Join.pressed.connect(_join)
	%Code.text_submitted.connect(func(_t: String) -> void: _join())
	%FriendBack.pressed.connect(back)
	%Copy.pressed.connect(func() -> void:
		DisplayServer.clipboard_set(Online.invite_link(%WaitCode.text))
		%Copy.text = "Link kopyalandı")
	%BoardBack.pressed.connect(back)
	%Account.pressed.connect(func() -> void:
		if Online.token:
			Online.sign_out()
			show_sheet(%Home)
		else:
			sign_in_first(Callable()))
	%Blocks.pressed.connect(open_blocks)
	%Delete.pressed.connect(func() -> void:
		show_sheet(%AccountSheet)
		_account_step("delete"))
	%AccountGo.pressed.connect(_account_go)
	%Left.pressed.connect(func() -> void: _account_step(STEPS[_step].left[1]))
	%Right.pressed.connect(_account_right)
	%AccountBack.pressed.connect(back)
	for field in ["Email", "MailCode", "Username", "ProfileName", "Password"]:
		get_node("%" + field).text_submitted.connect(func(_t: String) -> void: _account_go())
	%Cancel.pressed.connect(back)
	Online.profile_changed.connect(_draw_card)


## Puts up the home screen of the current theme. Its buttons say where they go
## in their metadata, see docs/DESIGN.md.
func build_home() -> void:
	for old in %Home.get_children():
		old.free()
	var home := Look.home().instantiate()
	%Home.add_child(home)
	for b: Button in home.find_children("*", "Button"):
		if b.has_meta("go"):
			b.pressed.connect(func() -> void: _go(b.get_meta("go")))
	_draw_card()


func _go(where: String) -> void:
	match where:
		"ranked", "online":
			seek(where)
		"friend":
			show_sheet(%FriendSheet)
		"bot":
			play_bot.emit()
		"board":
			open_leaderboard()
		"profile":
			open_profile()


## The player is trying looks on.
func dressing() -> bool:
	return %ProfileSheet.visible


func open() -> void:
	show()
	show_sheet(%Home)
	say("")
	_draw_card()
	Online.sync()
	open_invite()


## A link brought the player here: straight to the friend's room.
func open_invite() -> void:
	var code := Online.opened_with()
	if code:
		join(code)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_IN and is_node_ready() and visible:
		open_invite()


func close() -> void:
	_asking += 1
	_seeking = ""
	hide()


func say(text: String) -> void:
	%Say.text = text
	%Say.visible = text != ""


func show_sheet(sheet: Control) -> void:
	for s in [%Home, %ProfileSheet, %FriendSheet, %WaitSheet, %AccountSheet, %Board]:
		s.visible = s == sheet
	say("")


## False when there is nothing to go back from.
func back() -> bool:
	if %Home.visible:
		return false
	if %ProfileSheet.visible:
		_save_profile()
		return true
	if %AccountSheet.visible or %Board.visible:
		show_sheet(%Home)
		return true
	_asking += 1
	_seeking = ""
	Online.leave()
	show_sheet(%Home)
	return true


func _process(_dt: float) -> void:
	if %WaitSheet.visible and _seeking != "friend":
		%WaitTitle.text = "Rakip aranıyor… %d sn" % ((Time.get_ticks_msec() - _waiting_since) / 1000)
	if %AccountSheet.visible and _step in ["register", "reset"]:
		var left := _code_sent + RESEND_MS - Time.get_ticks_msec()
		%Right.disabled = left > 0
		%Right.text = "Yeniden gönder (%d)" % ceili(left / 1000.0) if left > 0 else "Kodu yeniden gönder"
	# Keeps the text fields above the phone's keyboard.
	if not DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		return
	var px := get_viewport_rect().size.y / DisplayServer.window_get_size().y
	%Sheets.position.y = -DisplayServer.virtual_keyboard_get_height() * px


# ---- finding a match ----

func seek(mode: String) -> void:
	enter(mode, "/v1/rooms", {"mode": mode})


func _join() -> void:
	var code := Online.room_in(%Code.text)
	if code:
		join(code)
	else:
		say("Arkadaşının linkini ya da 6 harflik kodu yaz.")


func join(code: String) -> void:
	enter("friend", "/v1/rooms/%s/join" % code.uri_encode(), {})


func enter(mode: String, path: String, body: Dictionary) -> void:
	if Online.url and not Online.token:
		sign_in_first(enter.bind(mode, path, body))
		return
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
	if wrong == "signed_out":
		_seeking = ""
		sign_in_first(enter.bind(mode, path, body))
		_account_step("login")
		say(PROBLEMS[wrong])
	elif wrong:
		_seeking = ""
		show_sheet(%FriendSheet if mode == "friend" else %Home)
		say(PROBLEMS.get(wrong, "Bir sorun oldu, tekrar dene."))


## The room is open and nobody has come yet.
func waiting(s: Dictionary) -> void:
	if s.mode != "friend":
		return
	%WaitTitle.text = "Arkadaşın bekleniyor"
	%WaitHint.text = "Linki arkadaşına gönder, dokununca odana girer. Kodu yazarak da girebilir."
	%WaitCode.text = s.code
	%WaitCode.show()
	%Copy.text = "Linki kopyala"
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

## A home screen shows as much of the player as it has places for.
func _draw_card() -> void:
	var p := Online.profile
	var home: Node = %Home.get_child(0)
	var face: Face = home.find_child("Face")
	if face:
		face.draw_duck(p.loadout)
	var called: Label = home.find_child("Name")
	if not called.has_meta("fixed"):
		called.text = p.username if p.username else p.name
	var rank: Label = home.find_child("Rank")
	_draw_rank(rank, home.find_child("Bar"))
	if p.place and not rank.has_meta("short"):
		rank.text += " · Dünya %d." % p.place


func _draw_rank(label: Label, bar: ProgressBar) -> void:
	var rank: Dictionary = Online.profile.rank
	label.text = "%s · %d puan" % [Online.league_name(rank), rank.points]
	if not bar:
		return
	bar.visible = rank.has("goal")
	bar.max_value = rank.get("goal", 1)
	bar.value = rank.points
	var fill := StyleBoxFlat.new()
	fill.set_corner_radius_all(5)
	fill.bg_color = Online.league_color(rank)
	bar.add_theme_stylebox_override("fill", fill)


func open_profile() -> void:
	show_sheet(%ProfileSheet)
	var p := Online.profile
	%NameEdit.text = p.name
	_draw_rank(%BigRank, %BigBar)
	%Duck.text = "Ördeğinin adı: " + p.username
	%Duck.visible = p.username != ""
	%Account.text = "Çıkış yap" if Online.token else "Giriş yap ya da kayıt ol"
	%Account.visible = Online.url != ""
	%Blocks.visible = Online.token != ""
	%Delete.visible = Online.token != ""
	%Stats.text = "%d maç · %d galibiyet" % [p.played, p.won]
	_wearing = Duck.catalog()["default"].merged(p.loadout, true)
	%Dress.button_pressed = true
	_draw_wardrobe()


func _owns(item: Dictionary) -> bool:
	return item.get("starter", false) or Online.profile.owned.any(func(o: Dictionary) -> bool: return o.slot == item.slot and o.id == item.id)


func _draw_wardrobe() -> void:
	for c in %Wardrobe.get_children():
		%Wardrobe.remove_child(c)
		c.queue_free() # not at once: one of them may have been tapped just now
	%Wardrobe.columns = 2 if %Dress.button_pressed else 3
	if %Dress.button_pressed:
		_draw_clothes()
		return
	var one := ButtonGroup.new()
	for item in Duck.catalog().items:
		if item.slot == ("theme" if %Themes.button_pressed else "versus"):
			_add_tile(item, one)


func _draw_clothes() -> void:
	for slot in SLOTS:
		var mine: Array = Duck.catalog().items.filter(func(i: Dictionary) -> bool: return i.slot == slot and _owns(i))
		if mine.size() < 2:
			continue # nothing to choose
		var title := Label.new()
		title.text = SLOTS[slot]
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
			b.pressed.connect(_try_on.bind(item))
			row.add_child(b)


func _try_on(item: Dictionary) -> void:
	_wearing[item.slot] = item.id
	look_changed.emit(_wearing)


## A theme or a background of the VS screen, as a small picture of itself.
func _add_tile(item: Dictionary, one: ButtonGroup) -> void:
	var tile: Button = preload("res://tile.tscn").instantiate()
	%Wardrobe.add_child(tile)
	var called: Label = tile.get_node("Box/Name")
	called.text = item.name.tr
	tile.accessibility_name = item.name.tr
	if item.slot == "versus":
		Look.backdrop(tile.get_node("Box/Picture"), item)
	else:
		for color in Look.THEMES[item.id].swatch:
			var stripe := ColorRect.new()
			stripe.color = Color(color)
			stripe.size_flags_horizontal = SIZE_EXPAND_FILL
			stripe.mouse_filter = MOUSE_FILTER_IGNORE
			tile.get_node("Box/Picture/Stripes").add_child(stripe)
	if not _owns(item):
		tile.get_node("Box/Picture/Lock").show()
		tile.accessibility_name += ", kilitli"
		tile.pressed.connect(func() -> void: say("%s yakında mağazada." % item.name.tr))
		return
	tile.toggle_mode = true
	tile.button_group = one
	tile.toggled.connect(func(on: bool) -> void: called.add_theme_color_override("font_color", Look.ink(on)))
	tile.button_pressed = item.id == _wearing[item.slot]
	tile.pressed.connect(func() -> void:
		say("")
		_try_on(item)
		_draw_wardrobe())


func _save_profile() -> void:
	var called: String = %NameEdit.text.strip_edges()
	if called.is_empty():
		say("Bir isim yaz.")
		return
	if called != Online.profile.name or _wearing != Duck.catalog()["default"].merged(Online.profile.loadout, true):
		Online.edit(called, _wearing.duplicate())
	show_sheet(%Home)


# ---- account ----

## Asks for an account, then does what the player wanted.
func sign_in_first(then: Callable) -> void:
	_then = then
	show_sheet(%AccountSheet)
	_account_step("signup")


func _account_step(step: String) -> void:
	_step = step
	var s: Dictionary = STEPS[step]
	say("")
	%AccountTitle.text = s.title
	%AccountHint.text = s.hint % (Online.profile.username if step == "delete" else %Email.text) if "%s" in s.hint else s.hint
	%AccountHint.visible = s.hint != ""
	%Password.text = ""
	%Password.placeholder_text = "Şifre" if step == "login" else "Şifre (en az 8 karakter)"
	%MailCode.text = ""
	if step == "delete":
		%Username.text = ""
	for field in ["Email", "MailCode", "Username", "ProfileName", "Password"]:
		get_node("%" + field).visible = field in s.fields
	%AccountGo.text = s.go
	%Left.visible = s.has("left")
	%Left.text = s.left[0] if s.has("left") else ""
	%Right.visible = s.has("right") or "MailCode" in s.fields
	%Right.disabled = false
	%Right.text = s.right[0] if s.has("right") else ""


func _account_right() -> void:
	if STEPS[_step].has("right"):
		_account_step(STEPS[_step].right[1])
	else:
		_send_code("signup" if _step == "register" else "reset", _step)


func _account_go() -> void:
	var email: String = %Email.text.strip_edges()
	match _step:
		"signup":
			_send_code("signup", "register")
		"forgot":
			_send_code("reset", "reset")
		"login":
			_sign_in("login", {"email": email, "password": %Password.text})
		"register":
			_sign_in("register", {"email": email, "code": %MailCode.text, "password": %Password.text, "username": %Username.text.strip_edges(), "name": %ProfileName.text.strip_edges()})
		"delete":
			_erase()
		"reset":
			_sign_in("reset", {"email": email, "code": %MailCode.text, "password": %Password.text})


func _erase() -> void:
	if %AccountGo.disabled:
		return
	%AccountGo.disabled = true
	var wrong := await Online.erase(%Username.text.strip_edges())
	%AccountGo.disabled = false
	if wrong:
		say(PROBLEMS.get(wrong, "Bir sorun oldu, tekrar dene."))
		return
	%Username.text = ""
	show_sheet(%Home)
	look_changed.emit(Duck.catalog()["default"])
	say("Hesabın silindi.")


func _send_code(purpose: String, next: String) -> void:
	if %AccountGo.disabled:
		return
	%AccountGo.disabled = true
	var wrong := await Online.send_code(%Email.text, purpose)
	%AccountGo.disabled = false
	if not %AccountSheet.visible:
		return
	if wrong:
		say(PROBLEMS.get(wrong, "Bir sorun oldu, tekrar dene."))
		return
	_code_sent = Time.get_ticks_msec()
	_account_step(next)


func _sign_in(how: String, body: Dictionary) -> void:
	if %AccountGo.disabled:
		return
	%AccountGo.disabled = true
	var wrong := await Online.sign_in(how, body)
	%AccountGo.disabled = false
	if wrong:
		if %AccountSheet.visible:
			say(PROBLEMS.get(wrong, "Bir sorun oldu, tekrar dene."))
		return
	%Password.text = ""
	if not %AccountSheet.visible: # walked away meanwhile
		return
	show_sheet(%Home)
	look_changed.emit(Duck.catalog()["default"].merged(Online.profile.loadout, true))
	if _then:
		_then.call()


# ---- leaderboard ----

func open_leaderboard() -> void:
	if Online.url and not Online.token:
		sign_in_first(open_leaderboard)
		return
	_open_board("Dünya sıralaması")
	var id := _asking
	var res := await Online.leaderboard()
	if not %Board.visible or id != _asking:
		return
	if res.status != 200:
		%BoardNote.text = PROBLEMS.offline
		return
	%BoardNote.text = "Henüz kimse maç yapmadı. İlk sen ol!"
	%BoardNote.visible = res.body.players.is_empty()
	var listed := false
	for p: Dictionary in res.body.players:
		listed = listed or p.get("you", false)
		_add_row(p)
	if not listed and Online.profile.place and Online.profile.played:
		_add_row(Online.profile.merged({"you": true}))


func _open_board(title: String) -> void:
	show_sheet(%Board)
	_asking += 1
	%BoardTitle.text = title
	for c in %Rows.get_children():
		c.queue_free() # not at once: one of them may have been tapped just now
	%BoardNote.text = "Yükleniyor…"
	%BoardNote.show()


## The players this one has blocked; a tap lets one back.
func open_blocks() -> void:
	_open_board("Engellediklerin")
	var id := _asking
	var res := await Online.blocks()
	if not %Board.visible or id != _asking:
		return
	if res.status != 200:
		%BoardNote.text = PROBLEMS.offline
		return
	%BoardNote.text = "Engeli kaldırmak için ada dokun." if res.body.blocks else "Kimseyi engellemedin."
	for called: String in res.body.blocks:
		var b := Button.new()
		b.theme_type_variation = "Chip"
		b.text = called
		b.custom_minimum_size.y = 46
		b.pressed.connect(func() -> void:
			b.disabled = true
			await Online.unblock(called)
			if %Board.visible and id == _asking:
				open_blocks())
		%Rows.add_child(b)


func _add_row(p: Dictionary) -> void:
	var row: PanelContainer = preload("res://board_row.tscn").instantiate()
	%Rows.add_child(row)
	Look.light_up(row, p.get("you", false))
	row.get_node("Row/Place").text = "%d." % p.place
	row.get_node("Row/Name").text = p.username
	row.get_node("Row/Points").text = "%s · %d" % [Online.league_name(p.rank), p.rank.points]
	if %Rows.get_child_count() <= 10: # every picture is a scene of its own, too heavy for a hundred
		row.get_node("Row/Face").draw_duck(p.loadout)
	else:
		row.get_node("Row/Face").hide()
