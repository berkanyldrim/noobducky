class_name Versus
extends Control
## The two chickens face each other while the server counts down to the match.
## Each half shows the background its player chose, so the rival sees it too.

var _ends := 0
var _brief := false ## closes by itself or at a tap: no server waits behind it
var _shown := -1


func _ready() -> void:
	resized.connect(_slope)
	$Slope.draw.connect(func() -> void: # what is drawn here is where the player's half shows
		var s: Vector2 = $Slope.size
		$Slope.draw_colored_polygon([Vector2(0, size.y * .12), Vector2(s.x, 0), s, Vector2(0, s.y)], Color.WHITE))
	_slope()


func _slope() -> void:
	$Edge.points = [Vector2(-10, size.y * .56), Vector2(size.x + 10, size.y * .44)]
	$Slope.queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if _brief and event is InputEventMouseButton and event.pressed:
		hide()


## Without a server: before a match with the bot, and to show a background.
func open_briefly(loadout: Dictionary, bot: Dictionary) -> void:
	hide()
	open([{"name": Online.profile.username if Online.profile.username else "Sen", "loadout": loadout}, {"name": "Bot", "loadout": bot}], false, 3000)
	_brief = true


## players: the player first, as in a snapshot; ms: until the match starts.
func open(players: Array, ranked: bool, ms: int) -> void:
	_brief = false
	_ends = Time.get_ticks_msec() + ms
	if visible:
		return # reconnected: only the clock changed
	for i in 2:
		var box: Control = [$Me, $Rival][i]
		var p: Dictionary = players[i]
		var item := Look.versus(p.loadout)
		Look.backdrop([$Slope/Mine, $Theirs][i], item, i == 1)
		for l in ["Name", "Place", "Rank"]:
			box.get_node(l).add_theme_color_override("font_color", Color(item.ink))
			box.get_node(l).add_theme_color_override("font_outline_color", Color(0, 0, 0, .45) if Color(item.ink).v > .9 else Color(1, 1, 1, .6))
		box.get_node("Face").draw_chicken(p.loadout)
		box.get_node("Name").text = p.name
		box.get_node("Place").text = "Dünya sıralaması: %d." % p.place if p.has("place") else ""
		box.get_node("Rank").visible = ranked and p.has("rank")
		if p.has("rank"):
			box.get_node("Rank").text = "%s · %d puan" % [Online.league_name(p.rank), p.rank.points]
	_shown = -1
	show()


func _process(_dt: float) -> void:
	if not visible:
		return
	if DisplayServer.accessibility_should_reduce_animation() != 1:
		for rect: ColorRect in [$Slope/Mine, $Theirs]:
			Look.flow(rect, Time.get_ticks_msec() / 1000.0)
	var left := maxi(0, ceili((_ends - Time.get_ticks_msec()) / 1000.0))
	if _brief and left == 0:
		hide()
	if left == _shown:
		return
	_shown = left
	Sound.play("tick" if left else "go")
	var count: Label = $Count
	count.text = str(left)
	if DisplayServer.accessibility_should_reduce_animation() != 1:
		count.pivot_offset = count.size / 2
		count.scale = Vector2.ONE * 1.5
		create_tween().tween_property(count, "scale", Vector2.ONE, .35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
