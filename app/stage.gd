class_name Stage
extends Node3D
## Where a won match is celebrated: the winner on the high stand, the loser on
## the low one.

const WINNER := Vector3(-.95, .57, .1)
const LOSER := Vector3(1.2, .27, .1)

var _names: Array[Label3D] = []
var _winner: Chicken
var _now := 0.0


func _ready() -> void:
	for at in [WINNER, LOSER]:
		var l := Label3D.new()
		l.font_size = 72
		l.outline_size = 20
		l.pixel_size = .003
		l.outline_modulate = Color("12444b")
		l.position = Vector3(at.x, at.y / 2 + .04, .92 if at == WINNER else .74)
		add_child(l)
		_names.append(l)
	hide()


func use_font(font: Font) -> void:
	for l in _names:
		l.font = font


func open(chickens: Array[Chicken], winner: int, names: Array[String], still: bool) -> void:
	show()
	_winner = chickens[winner]
	for i in 2:
		var chicken := chickens[winner if i == 0 else 1 - winner]
		chicken.stand([WINNER, LOSER][i])
		chicken.facing = [.2, -.35][i]
		chicken.act("win" if i == 0 else "sad")
		_names[i].text = names[winner if i == 0 else 1 - winner]
	chickens[1 - winner].egg(1)
	$Model/confetti.emitting = not still
	_now = 0


func close() -> void:
	hide()
	$Model/confetti.emitting = false


func _process(dt: float) -> void:
	if not visible:
		return
	_now += dt
	$Model/beams.rotation.z = _now * .25
	# The prize floats above the winner, whatever hat that one wears.
	$Model/prize.position = WINNER + Vector3(0, 1.78 + .06 * sin(_now * 2) + 1.5 * exp(-4 * _now), 0)
	$Model/prize.rotation.y = _now * 1.2
	$Model/prize.scale = Vector3.ONE * 1.5
