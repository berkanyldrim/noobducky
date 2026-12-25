class_name Boss
extends Node3D
## The boss that gets in the way of both chickens, and the marks that show the
## tiles it strikes next. The rules are in duel.gd.

const TIME := .75 ## seconds until a strike lands
const DANGER := Color(2.0, .3, 2.0) ## above 1 it glows
const PERCH := Vector3(0, .12, -3.2) ## the crow's place, on the far side of the frame
const WORDS := {
	"frog": {"name": "Kurbağa Kral", "warn": "Mor halkadan uzak dur, kral oraya atlayacak", "now": "Kral geliyor!", "won": "Kral rakibinin üstüne atladı.", "lost": "Kral senin üstüne atladı."},
	"bull": {"name": "Kızgın Boğa", "warn": "Mor yoldan çekil, boğa oradan koşacak", "now": "Boğa koşuyor!", "won": "Boğa rakibini savurdu.", "lost": "Boğa seni savurdu."},
	"mole": {"name": "Köstebek", "warn": "Mor karelerden uzak dur, köstebek orada çıkacak", "now": "Köstebek kazıyor!", "won": "Köstebek rakibini havaya fırlattı.", "lost": "Köstebek seni havaya fırlattı."},
	"crow": {"name": "Kara Karga", "warn": "Mor karelerden uzak dur, oraya taş düşecek", "now": "Taşlar düşüyor!", "won": "Karganın taşı rakibine geldi.", "lost": "Karganın taşı sana geldi."},
}

var kind := ""
var facing := 0.0
var _now := 0.0
var _busy := false ## in the middle of a strike
var _path: Tween
var _models := {}
var _body: Node3D
var _limbs := {} ## the parts that move: the bull's legs, the crow's wings
var _dots: Array[MeshInstance3D] = []
var _rings: Array[MeshInstance3D] = [] ## one for each tile a strike can hit
var _counts: Array[Label3D] = [] ## on the rings: how many moves are left
var _stones: Array[Node3D] = []


func _ready() -> void:
	var paint := StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.albedo_color = DANGER
	var ring := TorusMesh.new()
	ring.inner_radius = .3
	ring.outer_radius = .4
	for i in 5:
		_rings.append(_mark(ring, paint))
		var count := Label3D.new()
		count.font_size = 96
		count.outline_size = 30
		count.pixel_size = .005
		count.outline_modulate = Color("4a1266")
		count.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		count.no_depth_test = true
		count.position.y = .26
		_rings[i].add_child(count)
		_counts.append(count)
	var dot := SphereMesh.new()
	dot.radius = .07
	dot.height = .07
	for i in 5:
		_dots.append(_mark(dot, paint))
	for id in Duel.BOSSES:
		_models[id] = load("res://models/%s.scn" % id).instantiate()
		add_child(_models[id])
		_limbs[id] = _models[id].find_children("limb*", "", true, false)
	for i in 2:
		_stones.append(load("res://models/stone.scn").instantiate())
		_stones[i].top_level = true
		add_child(_stones[i])
	hide()


func use_font(font: Font) -> void:
	for count in _counts:
		count.font = font


func _mark(mesh: Mesh, paint: Material) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.material_override = paint
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.top_level = true # stays on its tile while the boss moves
	add_child(m)
	return m


## Where a boss stands: the crow is not on the board.
static func home(cell: int) -> Vector3:
	return Board.at(cell) + Vector3.UP * Chicken.REST if cell else PERCH


## Shows the boss of a round where it stands, and what it aims at.
func follow(duel: Duel) -> void:
	kind = duel.boss
	visible = kind != ""
	if _path:
		_path.kill()
	_busy = false
	for stone in _stones:
		stone.hide()
	if not visible:
		return
	for id in _models:
		_models[id].visible = id == kind
	_body = _models[kind].get_node("body")
	position = home(duel.boss_at)
	scale = Vector3.ONE
	facing = 0
	aim(duel)


func aim(duel: Duel) -> void:
	var cells := Duel.cells(0 if duel.reason else duel.danger)
	for i in _rings.size():
		_rings[i].visible = i < cells.size()
		if _rings[i].visible:
			_rings[i].position = Board.at(cells[i]) + Vector3.UP * .14
			_counts[i].visible = not duel.goal or cells[i] == duel.goal
			_counts[i].text = str(duel.boss_wait)
	var path := cells and kind in ["frog", "bull"]
	for dot in _dots:
		dot.visible = path
	if not path:
		return
	var a := Board.at(duel.boss_at)
	var b := Board.at(duel.goal)
	facing = atan2(b.x - a.x, b.z - a.z)
	for i in _dots.size():
		var k := (i + 1.0) / (_dots.size() + 1)
		_dots[i].position = a.lerp(b, k) + Vector3.UP * (.12 + (3.2 * k * (1 - k) if kind == "frog" else 0.0))


## Goes to its new place and lands there after TIME. `cells` are the tiles it strikes.
func strike(to: Vector3, cells: PackedInt32Array) -> void:
	var from := position
	_busy = true
	_path = create_tween()
	match kind:
		"frog":
			_path.tween_method(func(k: float) -> void:
				position = from.lerp(to, k) + Vector3.UP * 5.2 * k * (1 - k), 0.0, 1.0, TIME)
		"bull":
			_path.tween_property(self, "position", to, TIME).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_SINE)
		"mole": # digs itself in, and comes up somewhere else
			_path.tween_property(self, "scale", Vector3(.7, .01, .7), .25).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_BACK)
			_path.tween_callback(func() -> void: position = to).set_delay(TIME - .3)
			_path.tween_property(self, "scale", Vector3.ONE, .05)
			facing = 0
		"crow": # flies over the board and back
			_path.tween_method(func(k: float) -> void:
				var a := TAU * k
				facing = sin(a) * 1.6
				position = PERCH + Vector3(sin(a) * 1.7, 1.9 * sin(PI * k), 1.8 * (1 - cos(a))), 0.0, 1.0, TIME * 1.7)
			for i in cells.size():
				var stone := _stones[i]
				var down := Board.at(cells[i]) + Vector3.UP * .2
				stone.position = down + Vector3.UP * 5
				stone.show()
				var fall := stone.create_tween()
				fall.tween_property(stone, "position", down, TIME).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
				fall.parallel().tween_property(stone, "rotation", Vector3(3, 1, 2), TIME)
				fall.tween_property(stone, "position:y", -1.2, .4).set_ease(Tween.EASE_IN)
				fall.tween_callback(stone.hide)
	_path.tween_callback(func() -> void: # lands flat and springs back
		_now = 0
		_busy = false
		position = to)


func _process(dt: float) -> void:
	if not visible:
		return
	_now += dt
	# The frog turns less than it should: its face stays in sight.
	rotation.y = lerp_angle(rotation.y, facing * (.75 if kind == "frog" else 1.0), minf(1, dt * 12))
	var squash := .035 * sin(_now * 3) - .4 * exp(-6 * _now) * cos(13 * _now)
	_body.scale = Vector3(1 - squash / 2, 1 + squash, 1 - squash / 2)
	var limbs: Array = _limbs[kind]
	for i in limbs.size():
		if kind == "bull": # gallops, or paws the ground before it runs
			limbs[i].rotation.x = sin(_now * 38 + PI * (i % 2)) * .9 if _busy else -.7 * maxf(0, sin(_now * 7)) if i == 0 and _dots[0].visible else 0.0
		else:
			limbs[i].rotation.z = (1 - 2 * i) * (.9 * sin(_now * 26) - .7 if _busy else .06 * sin(_now * 3))
	for ring in _rings:
		ring.scale = Vector3.ONE * (1 + .1 * sin(_now * 6))
	for i in _dots.size():
		_dots[i].scale = Vector3.ONE * (1 + .45 * sin(_now * 7 - i))
