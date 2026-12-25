class_name King
extends Node3D
## The frog king who gets in the way of both chickens, and the marks that show
## where it will jump next. Its rules are in duel.gd.

const JUMP := .75 ## seconds in the air
const DANGER := Color(2.0, .3, 2.0) ## above 1 it glows

var facing := 0.0
var _now := 0.0
var _path: Tween
var _dots: Array[MeshInstance3D] = []
var _ring: MeshInstance3D
var _count := Label3D.new() ## how many moves are left until it jumps
@onready var _body: Node3D = $Model/body


func _ready() -> void:
	var paint := StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.albedo_color = DANGER
	var ring := TorusMesh.new()
	ring.inner_radius = .3
	ring.outer_radius = .4
	_ring = _mark(ring, paint)
	var dot := SphereMesh.new()
	dot.radius = .07
	dot.height = .07
	for i in 5:
		_dots.append(_mark(dot, paint))
	_count.font_size = 96
	_count.outline_size = 30
	_count.pixel_size = .005
	_count.outline_modulate = Color("4a1266")
	_count.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_count.no_depth_test = true
	_count.top_level = true
	add_child(_count)
	hide()


func use_font(font: Font) -> void:
	_count.font = font


func _mark(mesh: Mesh, paint: Material) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.material_override = paint
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.top_level = true # stays on its tile while the king moves
	add_child(m)
	return m


## Shows the king of a round where it stands, and what it aims at.
func follow(duel: Duel) -> void:
	visible = duel.king != 0
	if not visible:
		return
	if _path:
		_path.kill()
	position = Board.at(duel.king) + Vector3.UP * Chicken.REST
	aim(duel)


func aim(duel: Duel) -> void:
	var on := duel.target != 0 and not duel.reason
	_ring.visible = on
	_count.visible = on
	for dot in _dots:
		dot.visible = on
	if not on:
		return
	var a := Board.at(duel.king)
	var b := Board.at(duel.target)
	facing = atan2(b.x - a.x, b.z - a.z)
	_count.text = str(duel.king_wait)
	_count.position = b + Vector3.UP * .4
	_ring.position = b + Vector3.UP * .14
	for i in _dots.size():
		var k := (i + 1.0) / (_dots.size() + 1)
		_dots[i].position = a.lerp(b, k) + Vector3.UP * (.12 + 3.2 * k * (1 - k))


func jump(to: Vector3) -> void:
	var from := position
	to.y = Chicken.REST
	_path = create_tween()
	_path.tween_method(func(k: float) -> void:
		position = from.lerp(to, k) + Vector3.UP * 5.2 * k * (1 - k), 0.0, 1.0, JUMP)
	_path.tween_callback(func() -> void: _now = 0) # lands flat and springs back


func _process(dt: float) -> void:
	_now += dt
	rotation.y = lerp_angle(rotation.y, facing * .75, minf(1, dt * 9)) # its face stays in sight
	var squash := .035 * sin(_now * 3) - .4 * exp(-6 * _now) * cos(13 * _now)
	_body.scale = Vector3(1 - squash / 2, 1 + squash, 1 - squash / 2)
	_ring.scale = Vector3.ONE * (1 + .1 * sin(_now * 6))
	for i in _dots.size():
		_dots[i].scale = Vector3.ONE * (1 + .45 * sin(_now * 7 - i))
