class_name Versus
extends Control
## The two ducks face each other while the server counts down to the match.

var _ends := 0
var _shown := -1


## players: the player first, as in a snapshot; ms: until the match starts.
func open(players: Array, ranked: bool, ms: int) -> void:
	_ends = Time.get_ticks_msec() + ms
	if visible:
		return # reconnected: only the clock changed
	for i in 2:
		var box := [$Halves/Me/Box, $Halves/Rival/Box][i] as Control
		var p: Dictionary = players[i]
		box.get_node("Face").draw_duck(p.loadout)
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
	var left := maxi(0, ceili((_ends - Time.get_ticks_msec()) / 1000.0))
	if left == _shown:
		return
	_shown = left
	var count: Label = $Count
	count.text = str(left)
	if DisplayServer.accessibility_should_reduce_animation() != 1:
		count.pivot_offset = count.size / 2
		count.scale = Vector2.ONE * 1.5
		create_tween().tween_property(count, "scale", Vector2.ONE, .35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
