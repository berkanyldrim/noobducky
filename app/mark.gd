class_name Mark
extends MeshInstance3D
## A light on one tile: a place to go to, or one that the boss strikes next.

enum { WALK, FLY, HIT, LANE, BLAST }
const HEIGHT := .085 ## just above the tiles
const LOOKS := [ # colour, icon, kind in the shader, beat
	["19b8ff", "foot", 0, 1.0],
	["ffa800", "wing", 0, 1.0],
	["ff2a1f", "burst", 0, 2.0],
	["d61cff", "", 1, 1.0],
	["d61cff", "", 2, 1.0],
]
static var _quad: PlaneMesh

var _paint := ShaderMaterial.new()
var _cell := 0
var _lift := 0.0
var _size := 1.0
var _age := 0.0 ## below 0 it waits to appear


func _init() -> void:
	if not _quad:
		_quad = PlaneMesh.new()
		_quad.size = Vector2(.98, .98)
	mesh = _quad
	_paint.shader = preload("res://shaders/mark.gdshader")
	material_override = _paint
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	hide()


## `way` is where the footprint or the arrows point. A move into danger is drawn
## smaller, so that the danger around it stays in sight.
func put(cell: int, look: int, way := Vector3.BACK, wait := 0.0, small := false) -> void:
	var l: Array = LOOKS[look]
	var yaw := atan2(way.x, way.z)
	_paint.set_shader_parameter("color", Color(l[0]))
	_paint.set_shader_parameter("kind", l[2])
	_paint.set_shader_parameter("beat", l[3])
	if l[1]:
		_paint.set_shader_parameter("icon", load("res://icons/%s.svg" % l[1]))
	_paint.set_shader_parameter("turn", PI + yaw if look == WALK else 0.0)
	_paint.render_priority = 0 if look >= LANE else 1
	_paint.set_shader_parameter("way", Vector2(way.x, way.z).normalized())
	_cell = cell
	_lift = HEIGHT if look >= LANE else HEIGHT + .012
	position = Board.at(cell) + Vector3.UP * _lift
	_size = .7 if small else 1.0
	_age = -wait
	scale = Vector3.ONE * .01
	show()


func _process(dt: float) -> void:
	if not visible:
		return
	position.y = _lift + Board.height(_cell)
	if _age < .3:
		_age += dt
		var k := clampf(_age / .3, 0, 1) - 1
		scale = Vector3.ONE * maxf(.01, _size * (1 + 2.7 * k * k * k + 1.7 * k * k)) # goes a little past its size and back
