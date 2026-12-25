class_name Sound
extends Node
## Everything the game plays. tools/sounds.py makes the files.

const SAVED := "user://sound.cfg"
static var effects := true
static var _me: Sound

var _effects := AudioStreamPlayer.new()


func _ready() -> void:
	_me = self
	var saved := ConfigFile.new()
	if not OS.has_environment("ORDEK_FRESH") and saved.load(SAVED) == OK:
		effects = saved.get_value("sound", "effects", true)
	var many := AudioStreamPolyphonic.new()
	many.polyphony = 16
	_effects.stream = many
	add_child(_effects)
	_effects.play()
	# Every button there is, and every one that a screen adds later.
	get_tree().node_added.connect(_listen)
	for b in get_tree().root.find_children("*", "BaseButton", true, false):
		_listen(b)


func _listen(node: Node) -> void:
	if node is BaseButton and not node.pressed.is_connected(_tap):
		node.pressed.connect(_tap)


func _tap() -> void:
	play("tap")


## vary: how much the pitch may differ, so that steps do not all sound the same.
static func play(called: String, vary := 0.0) -> void:
	if effects and _me:
		_me._effects.get_stream_playback().play_stream(load("res://sounds/%s.ogg" % called), 0, 0, 1 + randf_range(-vary, vary))


static func turn(on: bool) -> void:
	effects = on
	var saved := ConfigFile.new()
	saved.set_value("sound", "effects", on)
	saved.save(SAVED)
