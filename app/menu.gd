class_name Menu
extends Control
## Everything outside a match: the ways to play, the profile with its wardrobe,
## the account, the leaderboard and the wait for a rival. One sheet is open at a time.

signal play_bot
signal look_changed(loadout: Dictionary)
signal preview(loadout: Dictionary) ## of the VS screen

const SLOTS := {"chicken": "Tavuk", "color": "Renk", "hat": "Şapka", "neck": "Boyun", "splash": "GÜM!"} ## what the chicken wears
const PROBLEMS := {
	"offline": "Sunucuya ulaşılamadı. Bota karşı internetsiz oynayabilirsin.",
	"not_open": "Online oyun henüz açılmadı. Şimdilik bota karşı oynayabilirsin.",
	"no_provider": "Google ve Apple ile giriş henüz açılmadı, yakında buradan girebileceksin.",
	"no_google": "Telefonunda Google hesabı bulunamadı.",
	"google_failed": "Google ile giriş olmadı, tekrar dene.",
	"bad_sign_in": "Giriş doğrulanamadı, tekrar dene.",
	"signed_out": "Oturumun kapandı, yeniden giriş yap.",
	"too_many": "Çok fazla deneme oldu, biraz bekleyip tekrar dene.",
	"no_mail": "Şu an e-posta gönderemiyoruz, sonra tekrar dene.",
	"bad_email": "E-posta adresini kontrol et.",
	"bad_code": "Kod yanlış ya da süresi dolmuş.",
	"bad_login": "E-posta ya da şifre yanlış.",
	"bad_password": "Şifre en az 8 karakter olmalı.",
	"bad_username": "Tavuğunun adı 3-16 harf, rakam ya da _ olmalı.",
	"username_taken": "Bu tavuk adı alınmış, başka bir ad dene.",
	"bad_name": "Profil ismini yaz (en fazla 16 karakter).",
	"no_room": "Bu kodla açık bir oda yok.",
	"room_full": "Bu oda dolu.",
	"no_chat": "Bu maçta sohbet kapalı.",
	"bad_text": "Mesajın gönderilemedi, kısaltıp tekrar dene.",
	"stale": "Artık yapılamıyor, maç ilerledi.",
	"wrong_name": "Tavuğunun adı bu değil.",
	"in_match": "Önce süren maçını bitir.",
	"poor": "Paran bu eşyaya yetmiyor.",
	"server_full": "Sunucu şu an dolu, birazdan tekrar dene.",
}

## What the account sheet asks for at each step, and what it does then.
const STEPS := {
	"signup": {"title": "Kayıt ol", "hint": "Online oynamak için bir hesap aç.", "fields": ["Email"], "go": "Kod gönder", "left": ["Hesabım var", "login"]},
	"register": {"title": "Kaydı tamamla", "hint": "%s adresine gelen kodu yaz. Rakiplerin tavuğunun adını görür.", "fields": ["MailCode", "Username", "ProfileName", "Password"], "go": "Hesabı aç"},
	"names": {"title": "Kaydı tamamla", "hint": "Rakiplerin tavuğunun adını görür.", "fields": ["Username", "ProfileName"], "go": "Hesabı aç"},
	"login": {"title": "Giriş yap", "hint": "", "fields": ["Email", "Password"], "go": "Giriş yap", "left": ["Kayıt ol", "signup"], "right": ["Şifremi unuttum", "forgot"]},
	"forgot": {"title": "Şifremi unuttum", "hint": "Hesabının e-postasını yaz, yeni şifre için kod gönderelim.", "fields": ["Email"], "go": "Kod gönder", "left": ["Giriş yap", "login"]},
	"reset": {"title": "Yeni şifre", "hint": "%s adresinde bir hesap varsa kod gönderdik. Kodu ve yeni şifreni yaz.", "fields": ["MailCode", "Password"], "go": "Şifreyi değiştir"},
	"delete": {"title": "Hesabı sil", "hint": "Hesabın, puanların ve eşyaların kalıcı olarak silinir, geri alınamaz. Onaylamak için tavuğunun adını yaz: %s", "fields": ["Username"], "go": "Hesabı kalıcı olarak sil"},
}
const RESEND_MS := 60_000 ## the server sends no second code before

var _wearing := {}
var _step := ""
var _proof := {} ## who Google says a new player is, until the names are chosen
var _offer := {} ## the item chosen in the shop
var _then := Callable() ## what the player wanted before having to sign in
var _code_sent := 0
var _waiting_since := 0
var _seeking := "" ## the mode being looked for
var _asking := 0 ## goes up when a request is given up, so its answer is ignored


func _ready() -> void:
	for tab: Button in [%Dress, %Themes, %Backdrops, %Options]:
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
	%Effects.pressed.connect(func() -> void:
		Sound.choose(not Sound.effects, Sound.music)
		_draw_sounds())
	%Music.pressed.connect(func() -> void:
		Sound.choose(Sound.effects, not Sound.music)
		_draw_sounds())
	%Blocks.pressed.connect(open_blocks)
	%Delete.pressed.connect(func() -> void:
		show_sheet(%AccountSheet)
		_account_step("delete"))
	%AccountGo.pressed.connect(_account_go)
	%Left.pressed.connect(func() -> void: _account_step(STEPS[_step].left[1]))
	%Right.pressed.connect(_account_right)
	%AccountBack.pressed.connect(back)
	%Google.pressed.connect(_google)
	%Apple.pressed.connect(func() -> void: say(PROBLEMS.no_provider)) # shortcut: needs Apple's IDs, and on Android a web page of ours
	for field in ["Email", "MailCode", "Username", "ProfileName", "Password"]:
		get_node("%" + field).text_submitted.connect(func(_t: String) -> void: _account_go())
	%Cancel.pressed.connect(back)
	%Buy.pressed.connect(_buy)
	%ShopBack.pressed.connect(back)
	Online.profile_changed.connect(func() -> void:
		_draw_card()
		if %Shop.visible:
			_draw_offer())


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
		"shop":
			open_shop()


## The player is trying looks on.
func dressing() -> bool:
	return %ProfileSheet.visible or %Shop.visible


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
	for s in [%Home, %ProfileSheet, %FriendSheet, %WaitSheet, %AccountSheet, %Board, %Shop]:
		s.visible = s == sheet
	say("")


## False when there is nothing to go back from.
func back() -> bool:
	if %Home.visible:
		return false
	if %ProfileSheet.visible:
		_save_profile()
		return true
	if %Shop.visible:
		look_changed.emit(Online.profile.loadout) # what was only tried on comes off
	if %AccountSheet.visible or %Board.visible or %Shop.visible:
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
	if not Online.token:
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
		face.draw_chicken(p.loadout)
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
	%Chicken.text = "Tavuğunun adı: " + p.username
	%Chicken.visible = p.username != ""
	%Account.text = "Çıkış yap" if Online.token else "Giriş yap ya da kayıt ol"
	%Blocks.visible = Online.token != ""
	%Delete.visible = Online.token != ""
	%Stats.text = "%d maç · %d galibiyet" % [p.played, p.won]
	_draw_sounds()
	_wearing = Chicken.catalog()["default"].merged(p.loadout, true)
	%Dress.button_pressed = true
	_draw_wardrobe()


func _draw_sounds() -> void:
	for b: Array in [[%Effects, "Sesler", Sound.effects], [%Music, "Müzik", Sound.music]]:
		b[0].text = "%s: %s" % [b[1], "açık" if b[2] else "kapalı"]
		b[0].icon = load("res://icons/sound.svg" if b[2] else "res://icons/sound_off.svg")


func _owns(item: Dictionary) -> bool:
	return item.get("starter", false) or Online.profile.owned.any(func(o: Dictionary) -> bool: return o.slot == item.slot and o.id == item.id)


func _draw_wardrobe() -> void:
	for c in %Wardrobe.get_children():
		%Wardrobe.remove_child(c)
		c.queue_free() # not at once: one of them may have been tapped just now
	%Settings.visible = %Options.button_pressed
	%Wardrobe.visible = not %Options.button_pressed
	if %Options.button_pressed:
		return
	%Wardrobe.columns = 2 if %Dress.button_pressed else 3
	if %Dress.button_pressed:
		_draw_clothes()
		return
	var one := ButtonGroup.new()
	for item in Chicken.catalog().items:
		if item.slot == ("theme" if %Themes.button_pressed else "versus"):
			_add_tile(item, one)


func _draw_clothes() -> void:
	for slot in SLOTS:
		var mine: Array = Chicken.catalog().items.filter(func(i: Dictionary) -> bool: return i.slot == slot and _owns(i))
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


## Shows an item on a tile. Returns the label with its name.
func _picture(tile: Button, item: Dictionary) -> Label:
	var called: Label = tile.get_node("Box/Name")
	called.text = item.name.tr
	tile.accessibility_name = item.name.tr
	if item.slot == "versus":
		Look.backdrop(tile.get_node("Box/Picture"), item)
	elif item.slot != "theme":
		tile.get_node("Box/Picture").color = Color.TRANSPARENT
		var face: Face = tile.get_node("Box/Picture/Face")
		face.show()
		face.draw_chicken(Online.profile.loadout.merged({item.slot: item.id}, true))
	return called


## A theme or a background of the VS screen, as a small picture of itself.
func _add_tile(item: Dictionary, one: ButtonGroup) -> void:
	var tile: Button = preload("res://tile.tscn").instantiate()
	%Wardrobe.add_child(tile)
	var called := _picture(tile, item)
	if item.slot == "theme":
		for color in Look.THEMES[item.id].swatch:
			var stripe := ColorRect.new()
			stripe.color = Color(color)
			stripe.size_flags_horizontal = SIZE_EXPAND_FILL
			stripe.mouse_filter = MOUSE_FILTER_IGNORE
			tile.get_node("Box/Picture/Stripes").add_child(stripe)
	if not _owns(item):
		tile.get_node("Box/Picture/Lock").show()
		tile.accessibility_name += ", kilitli"
		tile.pressed.connect(func() -> void:
			_save_profile()
			if %Home.visible: # saved
				open_shop(item))
		return
	tile.toggle_mode = true
	tile.button_group = one
	tile.toggled.connect(func(on: bool) -> void: called.add_theme_color_override("font_color", Look.ink(on)))
	tile.button_pressed = item.id == _wearing[item.slot]
	tile.pressed.connect(func() -> void:
		say("")
		_try_on(item)
		_draw_wardrobe()
		_preview(item))


func _save_profile() -> void:
	var called: String = %NameEdit.text.strip_edges()
	if called.is_empty():
		say("Bir isim yaz.")
		return
	if called != Online.profile.name or _wearing != Chicken.catalog()["default"].merged(Online.profile.loadout, true):
		Online.edit(called, _wearing.duplicate())
	show_sheet(%Home)


# ---- shop ----

## first: the item to show, or nothing for the first one that is not owned.
func open_shop(first := {}) -> void:
	show_sheet(%Shop)
	for c in %Shelf.get_children():
		%Shelf.remove_child(c)
		c.queue_free()
	var items: Array = Chicken.catalog().items.filter(func(i: Dictionary) -> bool: return i.has("price"))
	if not first:
		var news := items.filter(func(i: Dictionary) -> bool: return not _owns(i))
		first = news[0] if news else items[0]
	var one := ButtonGroup.new()
	for item: Dictionary in items:
		var tile: Button = preload("res://tile.tscn").instantiate()
		%Shelf.add_child(tile)
		var called := _picture(tile, item)
		var amount: Label = tile.get_node("Box/Price/Amount")
		tile.get_node("Box/Price").show()
		tile.set_meta("item", item)
		tile.toggle_mode = true
		tile.button_group = one
		tile.toggled.connect(func(on: bool) -> void:
			for l: Label in [called, amount]:
				l.add_theme_color_override("font_color", Look.ink(on)))
		tile.button_pressed = item == first
		tile.pressed.connect(func() -> void:
			say("")
			_choose(item))
	_choose(first)


func _choose(item: Dictionary) -> void:
	_offer = item
	look_changed.emit(Online.profile.loadout.merged({item.slot: item.id}, true))
	_draw_offer()
	_preview(item)


func _preview(item: Dictionary) -> void:
	if item.slot == "versus":
		preview.emit(Online.profile.loadout.merged({"versus": item.id}, true))


## Balances, prices, and what the button does for the chosen item.
func _draw_offer() -> void:
	var p := Online.profile
	%Crumbs.text = str(int(p.crumbs))
	%Crumbs.accessibility_name = "%d Ekmek kırıntısı" % p.crumbs
	%Pearls.text = str(int(p.pearls))
	%Pearls.accessibility_name = "%d İnci" % p.pearls
	for tile in %Shelf.get_children():
		var item: Dictionary = tile.get_meta("item")
		var mine := _owns(item)
		tile.get_node("Box/Price/Icon").visible = not mine
		tile.get_node("Box/Price/Icon").texture = load("res://icons/%s.svg" % item.currency)
		tile.get_node("Box/Price/Amount").text = "Senin" if mine else str(int(item.price))
	var earn: Dictionary = Chicken.catalog().earn
	var how := "Online maçı kazanan %d, kaybeden %d Ekmek kırıntısı alır. Günde en çok %d." % [earn.win, earn.loss, earn.day]
	var worn: bool = Chicken.catalog()["default"].merged(p.loadout, true)[_offer.slot] == _offer.id
	var short := int(_offer.price - p[_offer.currency])
	%ShopNote.text = "%s: maç başlarken VS ekranında senin yarında görünür." % _offer.name.tr if _offer.slot == "versus" else how
	%Buy.disabled = false
	if _owns(_offer):
		%Buy.text = "Kullanıyorsun" if worn else "Kullan"
		%Buy.disabled = worn
	elif not Online.url:
		%Buy.text = "Mağaza yakında açılıyor"
		%Buy.disabled = true
	elif not Online.token:
		%Buy.text = "Almak için giriş yap"
	elif short > 0:
		%Buy.text = "İnci satışı yakında" if _offer.currency == "pearls" else "%d kırıntı daha gerek" % short
		%Buy.disabled = true
	else:
		%Buy.text = "%s al: %d %s" % [_offer.name.tr, _offer.price, "İnci" if _offer.currency == "pearls" else "kırıntı"]


func _buy() -> void:
	var item := _offer
	if _owns(item):
		Online.edit(Online.profile.name, Online.profile.loadout.merged({item.slot: item.id}, true))
		return
	if not Online.token:
		look_changed.emit(Online.profile.loadout)
		sign_in_first(open_shop.bind(item))
		return
	%Buy.disabled = true
	var wrong := await Online.buy(item)
	if not %Shop.visible:
		return
	_draw_offer()
	say(PROBLEMS.get(wrong, "Bir sorun oldu, tekrar dene.") if wrong else "%s artık senin!" % item.name.tr)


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
	%Others.visible = step in ["signup", "login"]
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
		"names":
			_sign_in("with/google", _proof.merged({"username": %Username.text.strip_edges(), "name": %ProfileName.text.strip_edges()}))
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
	look_changed.emit(Chicken.catalog()["default"])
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


func _google() -> void:
	if %AccountGo.disabled:
		return
	%AccountGo.disabled = true
	say("")
	var proof := await Online.ask_google()
	%AccountGo.disabled = false
	if not %AccountSheet.visible or proof.get("error") == "cancelled":
		return
	if proof.has("error"):
		say(PROBLEMS[proof.error])
	else:
		_sign_in("with/google", proof)


func _sign_in(how: String, body: Dictionary) -> void:
	if %AccountGo.disabled:
		return
	%AccountGo.disabled = true
	var wrong := await Online.sign_in(how, body)
	%AccountGo.disabled = false
	if wrong == "sign_up_needed" and %AccountSheet.visible:
		_proof = body
		_account_step("names")
		return
	if wrong:
		if %AccountSheet.visible:
			say(PROBLEMS.get(wrong, "Bir sorun oldu, tekrar dene."))
		return
	%Password.text = ""
	if not %AccountSheet.visible: # walked away meanwhile
		return
	show_sheet(%Home)
	look_changed.emit(Chicken.catalog()["default"].merged(Online.profile.loadout, true))
	if _then:
		_then.call()


# ---- leaderboard ----

func open_leaderboard() -> void:
	if not Online.token:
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
		row.get_node("Row/Face").draw_chicken(p.loadout)
	else:
		row.get_node("Row/Face").hide()
