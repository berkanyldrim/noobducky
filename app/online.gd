extends Node
## The player's account and the live match on the server (autoload "Online").
## Without a server the profile is kept on the phone and sent later.

signal profile_changed
signal snapshot(s: Dictionary) ## every state of the match being watched
signal room_closed ## the watched match is gone

const ACCOUNT := "user://account.json"
const NOBODY := {"username": "", "name": "Tavuk", "loadout": {}, "owned": [], "rank": {"league": "bronze", "points": 0, "goal": 100}, "played": 0, "won": 0, "place": 0, "crumbs": 0, "pearls": 0}
const LEAGUES := {
	"bronze": ["Bronz", Color("c98a4b")],
	"silver": ["Gümüş", Color("9fb0bd")],
	"gold": ["Altın", Color("f2b705")],
	"platinum": ["Platin", Color("3fb8a9")],
	"diamond": ["Elmas", Color("5b9df0")],
}

var url: String = OS.get_environment("ORDEK_SERVER") if OS.has_environment("ORDEK_SERVER") else ProjectSettings.get_setting("noobducky/server_url", "")
var token := "" ## of the session; empty when nobody is signed in
var profile := NOBODY.duplicate(true)
var agreed := false ## to the rules of the chat
var unsent := false ## the player changed the profile and the server does not know
var connected := false ## the last call reached the server
var room := "" ## the match being watched

var _opened := "" ## the last invite link taken
var _http := HTTPClient.new()
var _step := 0 ## 0 waits to connect, 1 connects, 2 asks, 3 reads
var _retry_at := 0
var _buf := PackedByteArray()


func _ready() -> void:
	if OS.has_environment("ORDEK_FRESH"): # tests: two players on one machine
		return
	var saved: Variant = JSON.parse_string(FileAccess.get_file_as_string(ACCOUNT)) if FileAccess.file_exists(ACCOUNT) else null
	if saved is Dictionary:
		token = saved.token
		profile.merge(saved.profile, true)
		profile.loadout = Chicken.outfit(profile.loadout)
		if not token and profile.name == "Ördek": # the default until 0.9.0
			profile.name = NOBODY.name
		unsent = saved.unsent
		agreed = saved.get("agreed", false)


func _save() -> void:
	if OS.has_environment("ORDEK_FRESH"):
		return
	var f := FileAccess.open(ACCOUNT, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({"token": token, "profile": profile, "unsent": unsent, "agreed": agreed}))


static func league_name(rank: Dictionary) -> String:
	return LEAGUES[rank.league][0] if LEAGUES.has(rank.league) else rank.league


static func league_color(rank: Dictionary) -> Color:
	return LEAGUES[rank.league][1] if LEAGUES.has(rank.league) else Color.WHITE


# ---- calls ----

## status 0 means that the server was not reached.
func ask(method: HTTPClient.Method, path: String, body: Variant = null) -> Dictionary:
	if not url:
		return {"status": 0, "body": {"error": "not_open"}}
	var http := HTTPRequest.new()
	http.timeout = 10
	add_child(http)
	var headers := PackedStringArray(["Content-Type: application/json", "Authorization: Bearer " + token])
	var out := {"status": 0, "body": {}}
	if http.request(url + path, headers, method, JSON.stringify(body) if body != null else "") == OK:
		var res: Array = await http.request_completed
		if res[0] == HTTPRequest.RESULT_SUCCESS:
			out.status = res[1]
			var parsed: Variant = JSON.parse_string(res[3].get_string_from_utf8()) if res[3].size() else null
			if parsed is Dictionary:
				out.body = parsed
	http.queue_free()
	connected = out.status != 0
	return out


## Brings the profile up to date. False when nobody is signed in or the
## server cannot be reached.
func sync() -> bool:
	if not token:
		return false
	var used := token
	var res: Dictionary
	if unsent:
		var sent := {"name": profile.name, "loadout": profile.loadout}
		res = await ask(HTTPClient.METHOD_PUT, "/v1/me", sent)
		if res.status == 422 or res.status == 200 and sent == {"name": profile.name, "loadout": profile.loadout}:
			unsent = false # taken, or never will be
	if res.get("status") != 200:
		res = await ask(HTTPClient.METHOD_GET, "/v1/me")
	if used != token: # signed out or in again meanwhile
		return false
	if res.status == 401: # the session ended
		_forget()
		return false
	if res.status != 200:
		return false
	if not unsent:
		profile = res.body
	_save()
	profile_changed.emit()
	return true


## Signs in with one of the /v1/auth calls. Returns "" or what went wrong.
func sign_in(how: String, body: Dictionary) -> String:
	var res := await ask(HTTPClient.METHOD_POST, "/v1/auth/" + how, body)
	if res.status != 200:
		return res.body.get("error", "offline")
	token = res.body.token
	if body.has("name"): # a new account keeps the look chosen before it
		profile.name = body.name
		unsent = true
	else:
		unsent = false
	_save()
	await sync()
	return ""


## Opens Google's window. Returns what the server needs to know the player by,
## or what went wrong.
func ask_google() -> Dictionary:
	var client: String = ProjectSettings.get_setting("noobducky/google_client_id", "")
	if not client or not Engine.has_singleton("AndroidRuntime"):
		return {"error": "no_provider"} # shortcut: the iPhone needs a plugin of its own, add it with the iOS build
	var nonce := Crypto.new().generate_random_bytes(16).hex_encode()
	var google: JavaClass = Engine.get_singleton("JavaClassWrapper").wrap("com.berkanyldrim.noobducky.GoogleSignIn")
	google.start(Engine.get_singleton("AndroidRuntime").getActivity(), client, nonce.sha256_text())
	while google.answer() == "":
		await get_tree().process_frame
	var answer: String = google.answer()
	return {"id_token": answer.trim_prefix("ok:"), "nonce": nonce} if answer.begins_with("ok:") else {"error": answer}


func send_code(email: String, purpose: String) -> String:
	var res := await ask(HTTPClient.METHOD_POST, "/v1/auth/code", {"email": email, "purpose": purpose})
	return "" if res.status == 204 else res.body.get("error", "offline")


func sign_out() -> void:
	ask(HTTPClient.METHOD_POST, "/v1/auth/logout")
	_forget()


func _forget() -> void:
	token = ""
	unsent = false
	profile = NOBODY.duplicate(true)
	_save()
	profile_changed.emit()


## Buys an item and puts it on. Returns "" or what went wrong.
func buy(item: Dictionary) -> String:
	var res := await ask(HTTPClient.METHOD_POST, "/v1/shop", {"slot": item.slot, "id": item.id})
	if res.status != 200:
		return res.body.get("error", "offline")
	for key in ["owned", "crumbs", "pearls"]:
		profile[key] = res.body[key]
	edit(profile.name, profile.loadout.merged({item.slot: item.id}, true))
	return ""


func agree() -> void:
	agreed = true
	_save()


## Deletes the account for good. Returns "" or what went wrong.
func erase(username: String) -> String:
	var res := await ask(HTTPClient.METHOD_DELETE, "/v1/me", {"username": username})
	if res.status != 204:
		return res.body.get("error", "offline")
	_forget()
	return ""


func blocks() -> Dictionary:
	return await ask(HTTPClient.METHOD_GET, "/v1/blocks")


func unblock(username: String) -> bool:
	return (await ask(HTTPClient.METHOD_DELETE, "/v1/blocks/" + username.uri_encode())).status == 204


func leaderboard() -> Dictionary:
	return await ask(HTTPClient.METHOD_GET, "/v1/leaderboard")


# ---- invite links ----

func invite_link(code: String) -> String:
	return url + "/j/" + code


## The room code in a link, or in what a friend typed. "" when there is none.
static func room_in(text: String) -> String:
	var code := text.strip_edges().get_file().to_upper()
	return code if code.length() == 6 else ""


## The room of the link that opened the app, once.
func opened_with() -> String:
	if not Engine.has_singleton("AndroidRuntime"):
		return "" # shortcut: the iPhone needs a deep link plugin for this, add it with the iOS build
	var intent: Variant = Engine.get_singleton("AndroidRuntime").getActivity().getIntent()
	var link: Variant = intent.getDataString() if intent else null
	if not link or link == _opened:
		return ""
	_opened = link
	intent.setData(null) # or a restart from the recent apps would find it again
	return room_in(link)


func edit(called: String, loadout: Dictionary) -> void:
	profile.name = called
	profile.loadout = loadout
	unsent = true
	_save()
	profile_changed.emit()
	sync()


## Opens or joins a room and watches it. Returns "" or what went wrong.
func enter(path: String, body: Dictionary) -> String:
	if not await sync():
		return "offline" if token else "signed_out"
	var res := await ask(HTTPClient.METHOD_POST, path, body)
	if res.status == 409 and res.body.get("error") == "in_match" and res.body.has("room"):
		watch(res.body.room) # back to the match that is still on
		return ""
	if res.status != 200:
		return res.body.get("error", "offline")
	watch(res.body.code)
	return ""


func move(seq: int, to: int) -> bool:
	return (await ask(HTTPClient.METHOD_POST, "/v1/rooms/%s/moves" % room, {"seq": seq, "to": to})).status == 204


## Says, blocks or reports something in the match. Returns "" or what went wrong.
func tell(what: String, body := {}) -> String:
	var res := await ask(HTTPClient.METHOD_POST, "/v1/rooms/%s/%s" % [room, what], body)
	return "" if res.status == 204 else res.body.get("error", "offline")


## Gives up the room, and the match when it has started.
func leave() -> void:
	if room:
		var code := room
		unwatch()
		await ask(HTTPClient.METHOD_POST, "/v1/rooms/%s/leave" % code)
		sync() # a lost match changes the profile


# ---- the live match: server-sent events ----

func watch(code: String) -> void:
	unwatch()
	room = code


func unwatch() -> void:
	room = ""
	_http.close()
	_step = 0
	_retry_at = 0


func _process(_dt: float) -> void:
	if not room:
		return
	if _step == 0:
		if Time.get_ticks_msec() >= _retry_at:
			_connect()
		return
	_http.poll()
	var status := _http.get_status()
	match _step:
		1:
			if status == HTTPClient.STATUS_CONNECTED:
				var path := "/v1/rooms/%s/stream" % room
				_step = 2 if _http.request(HTTPClient.METHOD_GET, path, ["Authorization: Bearer " + token]) == OK else _again()
			elif status != HTTPClient.STATUS_CONNECTING and status != HTTPClient.STATUS_RESOLVING:
				_again()
		2:
			if status == HTTPClient.STATUS_BODY or status == HTTPClient.STATUS_CONNECTED:
				if _http.get_response_code() in [401, 403, 404]:
					unwatch()
					room_closed.emit()
				elif _http.get_response_code() != 200:
					_again()
				else:
					_step = 3
			elif status != HTTPClient.STATUS_REQUESTING:
				_again()
		3:
			if status == HTTPClient.STATUS_BODY:
				var chunk := _http.read_response_body_chunk()
				while chunk.size():
					_buf.append_array(chunk)
					chunk = _http.read_response_body_chunk()
				_read()
			else:
				_again()


func _connect() -> void:
	var tls := url.begins_with("https://")
	var host := url.get_slice("://", 1).get_slice("/", 0)
	var port := int(host.get_slice(":", 1)) if ":" in host else -1
	_buf.clear()
	_step = 1
	if _http.connect_to_host(host.get_slice(":", 0), port, TLSOptions.client() if tls else null) != OK:
		_again()


func _again() -> int:
	_http.close()
	_step = 0
	_retry_at = Time.get_ticks_msec() + 1000
	return 0


## Takes every whole event; the newest state is enough.
func _read() -> void:
	var text := _buf.get_string_from_ascii() # only looks for line ends, so any encoding does
	var end := text.rfind("\n\n")
	if end < 0:
		return
	var events := _buf.slice(0, end).get_string_from_utf8().split("\n\n")
	_buf = _buf.slice(end + 2)
	for i in range(events.size() - 1, -1, -1):
		if events[i].begins_with("data: "):
			var s: Variant = JSON.parse_string(events[i].trim_prefix("data: "))
			if s is Dictionary:
				snapshot.emit(s)
			return
