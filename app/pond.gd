class_name Pond
extends Node3D
## The water, its leaves and everything that only moves to look alive.

const RIPPLES := 10
const SINK_TIME := 1.1
const SWIM := Color(1.7, 1.7, 1.7) ## above 1 it glows
const FLY := Color(2.0, 1.4, .1)
const HIT := Color(2.2, .25, .16)
const SKINS := ["ffffff", "e6ffd8", "fff7cf"] ## three shades of leaf

var now := 0.0
var _leaves: Array[Leaf] = [] ## by cell; null in the corners
var _skins: Array[StandardMaterial3D] = []
var _lotus: Array[Node3D] = []
var _fish: Array[Node3D] = []
var _marks: Array[Node3D] = []
var _ripples := PackedVector4Array()
var _next_ripple := 0
@onready var _water: ShaderMaterial = $Water.material_override


class Leaf:
	var node: MeshInstance3D
	var speed := 0.0
	var sunk := false
	var going := 1.0 ## how far it has gone down, 0 to 1
	var phase := randf() * 9


static func at(cell: int) -> Vector3:
	return Vector3(cell % Duel.SIZE - 2.5, 0, cell / Duel.SIZE - 2.5)


func _ready() -> void:
	_ripples.resize(RIPPLES)
	_ripples.fill(Vector4(0, 0, -99, 0))
	var mesh: Mesh = load("res://models/leaf.res")
	for i in SKINS.size():
		_skins.append(mesh.surface_get_material(0).duplicate())
	for cell in Duel.CELLS:
		_leaves.append(null)
		if cell in Duel.CORNERS:
			var flower: Node3D = load("res://models/lotus_%s.scn" % ("pink" if cell in [0, 35] else "white")).instantiate()
			flower.position = at(cell) * .98
			add_child(flower)
			_lotus.append(flower)
			continue
		var leaf := Leaf.new()
		leaf.node = MeshInstance3D.new()
		leaf.node.mesh = mesh
		leaf.node.material_override = _skins[cell % 3]
		leaf.node.position = at(cell)
		leaf.node.rotation.y = cell * 2.4
		add_child(leaf.node)
		_leaves[cell] = leaf
	_make_fish()
	_make_marks()


func tint(color: Color) -> void:
	for i in SKINS.size():
		_skins[i].albedo_color = Color(SKINS[i]) * color


func _make_fish() -> void:
	var shade := StandardMaterial3D.new()
	shade.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shade.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shade.albedo_color = Color("0a4f744d")
	for i in 3:
		var fish := Node3D.new()
		add_child(fish)
		_fish.append(fish)
		_part(fish, SphereMesh.new(), shade, Vector3(0, .01, 0), Vector3(.18, .002, .44))
		var tail := _part(fish, PrismMesh.new(), shade, Vector3(0, .01, -.27), Vector3(.18, .16, .002))
		tail.rotation.x = PI / 2


func _make_marks() -> void:
	for i in 10: # the most moves a duck can have
		var mark := Node3D.new()
		mark.hide()
		add_child(mark)
		_marks.append(mark)
		var ring := TorusMesh.new()
		ring.inner_radius = .298
		ring.outer_radius = .362
		var dot := CylinderMesh.new()
		dot.top_radius = .13
		dot.bottom_radius = .13
		dot.height = .02
		var paint := StandardMaterial3D.new()
		paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		var ghost := paint.duplicate() # shows through a duck standing in front
		ghost.albedo_color = Color(1, 1, 1, .4)
		ghost.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		ghost.no_depth_test = true
		_part(mark, ring, paint)
		_part(mark, dot, paint)
		_part(mark, ring, ghost)


func _part(parent: Node3D, mesh: Mesh, mat: Material, pos := Vector3.ZERO, size := Vector3.ONE) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.material_override = mat
	m.position = pos
	m.scale = size
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(m)
	return m


## Shows a new round.
func reset(duel: Duel) -> void:
	for cell in Duel.CELLS:
		if _leaves[cell]:
			_leaves[cell].sunk = duel.is_sunk(cell)
			_leaves[cell].going = 1.0
			_leaves[cell].speed = randf_range(.2, .6)


func sink(cell: int) -> void:
	_leaves[cell].sunk = true
	_leaves[cell].going = 0.0
	burst(preload("res://models/bubbles.scn").instantiate(), at(cell))
	await get_tree().create_timer(SINK_TIME * .8).timeout
	ripple(at(cell), .7)


func push(cell: int, speed: float) -> void:
	_leaves[cell].speed = speed


## Marks where the duck can go. An empty list hides the marks.
func mark(from: int, rival: int, cells: PackedInt32Array) -> void:
	for i in _marks.size():
		var m := _marks[i]
		m.visible = i < cells.size()
		if not m.visible:
			continue
		var hit := cells[i] == rival
		m.position = at(cells[i]) + Vector3.UP * .13
		m.scale = Vector3.ONE * (1.4 if hit else 1.0)
		m.get_child(0).material_override.albedo_color = HIT if hit else FLY if Duel.is_fly(from, cells[i]) else SWIM
		m.get_child(1).visible = not hit


func ripple(where: Vector3, strength := 1.0) -> void:
	_ripples[_next_ripple] = Vector4(where.x, where.z, now, strength)
	_next_ripple = (_next_ripple + 1) % RIPPLES


func burst(drops: CPUParticles3D, where: Vector3) -> void:
	add_child(drops)
	drops.position = Vector3(where.x, .03, where.z)
	drops.finished.connect(drops.queue_free)
	drops.emitting = true


func spray(where: Vector3) -> void:
	burst(preload("res://models/spray.scn").instantiate(), where)


func _process(dt: float) -> void:
	now += dt
	_water.set_shader_parameter("now", now)
	_water.set_shader_parameter("ripples", _ripples)
	for leaf in _leaves:
		if leaf:
			_float(leaf, dt)
	for i in _lotus.size():
		_lotus[i].position.y = .02 + .015 * sin(now * 1.4 + i)
		_lotus[i].rotation.z = .04 * sin(now + i)
	for i in _fish.size():
		var u := now * (.22 + i * .05) + i * 2.1
		var here := Vector3(3 * sin(u * (1 + i * .3)), 0, 3 * cos(u * 1.3 + i))
		u += .02
		var ahead := Vector3(3 * sin(u * (1 + i * .3)), 0, 3 * cos(u * 1.3 + i))
		_fish[i].position = here
		_fish[i].rotation.y = atan2(ahead.x - here.x, ahead.z - here.z)
		_fish[i].get_child(1).rotation.y = .5 * sin(now * 9 + i)
	for i in _marks.size():
		_marks[i].get_child(0).scale = Vector3.ONE * (1 + .08 * sin(now * 5 + i * .6))


## A spring keeps a leaf afloat.
func _float(leaf: Leaf, dt: float) -> void:
	var n := leaf.node
	if leaf.sunk:
		_go_down(leaf, dt)
		return
	n.show()
	dt = minf(dt, .03) # a long frame would throw the spring out of control
	leaf.speed += (-n.position.y * 120 - leaf.speed * 7) * dt
	n.position.y += leaf.speed * dt
	n.scale = Vector3.ONE * lerpf(n.scale.x, 1, minf(1, dt * 4))
	n.rotation.x = .03 * sin(now * 1.3 + leaf.phase) + leaf.speed * .05
	n.rotation.z = .03 * cos(now * 1.1 + leaf.phase)


## Like a small ship: it shivers, tips up on its edge, then twists away under water.
func _go_down(leaf: Leaf, dt: float) -> void:
	var n := leaf.node
	n.visible = leaf.going < 1
	if not n.visible:
		n.position.y = -.4 # where it comes up from in the next round
		n.scale = Vector3.ONE * .5
		return
	leaf.going = minf(1, leaf.going + dt / SINK_TIME)
	var tip := smoothstep(.1, .6, leaf.going)
	var dive := smoothstep(.4, 1, leaf.going)
	n.rotation.x = 1.15 * tip
	n.rotation.z = .16 * sin(leaf.going * 38) * (1 - tip)
	n.rotation.y += dt * 5 * dive
	n.position.y = .16 * tip - .62 * dive
	n.scale = Vector3.ONE * (1 - .35 * dive)
