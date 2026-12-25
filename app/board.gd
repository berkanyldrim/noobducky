class_name Board
extends Node3D
## The wooden board, its tiles, the eggs left on them and the marks.

const FALL_TIME := .9
const GROUND := -.35 ## height of the lawn around it
const EGG := 1.25 ## size
const STEP := Color(1.7, 1.7, 1.7) ## above 1 it glows
const LEAP := Color(2.0, 1.4, .1)
const HIT := Color(2.2, .25, .16)
var now := 0.0
var _tiles: Array[Tile] = [] ## by cell; null in the corners
var _skins: Array[StandardMaterial3D] = [] ## light and dark
var _marks: Array[Node3D] = []


class Tile:
	var node: MeshInstance3D
	var egg: Node3D
	var speed := 0.0
	var gone := false
	var going := 1.0 ## how far it has fallen, 0 to 1
	var lean := Vector2(randf_range(-1, 1), randf_range(-1, 1))


static func at(cell: int) -> Vector3:
	return Vector3(cell % Duel.SIZE - 2.5, 0, cell / Duel.SIZE - 2.5)


func _ready() -> void:
	var mesh: Mesh = load("res://models/tile.res")
	for i in 2:
		_skins.append(mesh.surface_get_material(0).duplicate())
	for cell in Duel.CELLS:
		_tiles.append(null)
		if cell in Duel.CORNERS:
			continue
		var tile := Tile.new()
		tile.node = MeshInstance3D.new()
		tile.node.mesh = mesh
		tile.node.material_override = _skins[(cell + cell / Duel.SIZE) % 2]
		tile.node.position = at(cell)
		add_child(tile.node)
		tile.egg = load("res://models/egg.scn").instantiate()
		tile.egg.rotation.y = cell * 2.4
		tile.egg.position.y = .06
		tile.node.add_child(tile.egg)
		_tiles[cell] = tile
	_make_marks()


## The colours of the light and the dark tiles.
func tint(colors: Array) -> void:
	for i in 2:
		_skins[i].albedo_color = Color(colors[i])


func _make_marks() -> void:
	for i in 10: # the most moves a chicken can have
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
		var ghost := paint.duplicate() # shows through a chicken standing in front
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
## shortcut: a tile the king broke comes back with an egg when an online match is
## joined again, let the server list the broken ones if that ever confuses anyone.
func reset(duel: Duel) -> void:
	for cell in Duel.CELLS:
		if _tiles[cell]:
			_tiles[cell].gone = false
			_tiles[cell].egg.visible = duel.is_blocked(cell)
			_tiles[cell].egg.scale = Vector3.ONE * EGG
			_tiles[cell].going = 1.0
			_tiles[cell].speed = randf_range(.2, .6)


## The chicken that leaves lays an egg, and nobody can go there any more.
func lay(cell: int) -> void:
	var egg := _tiles[cell].egg
	egg.show()
	egg.scale = Vector3.ONE * .1
	create_tween().tween_property(egg, "scale", Vector3.ONE * EGG, .5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_tiles[cell].speed = -1.2


## The tile breaks loose and falls into the dark.
func drop(cell: int) -> void:
	_tiles[cell].gone = true
	_tiles[cell].going = 0.0
	dust(at(cell))


func push(cell: int, speed: float) -> void:
	_tiles[cell].speed = speed


## Shakes the tiles around a landing.
func shock(where: Vector3, strength := 1.0) -> void:
	for tile in _tiles:
		if tile:
			var d := Vector2(tile.node.position.x - where.x, tile.node.position.z - where.z).length()
			if d > .5:
				tile.speed -= 1.6 * strength * exp(-d)


## Marks where the chicken can go. An empty list hides the marks.
func mark(from: int, rival: int, cells: PackedInt32Array) -> void:
	for i in _marks.size():
		var m := _marks[i]
		m.visible = i < cells.size()
		if not m.visible:
			continue
		var hit := cells[i] == rival
		m.position = at(cells[i]) + Vector3.UP * .13
		m.scale = Vector3.ONE * (1.4 if hit else 1.0)
		m.get_child(0).material_override.albedo_color = HIT if hit else LEAP if Duel.is_fly(from, cells[i]) else STEP
		m.get_child(1).visible = not hit


func burst(bits: CPUParticles3D, where: Vector3) -> void:
	add_child(bits)
	bits.position = where + Vector3.UP * .08
	bits.finished.connect(bits.queue_free)
	bits.emitting = true


func dust(where: Vector3) -> void:
	burst(preload("res://models/dust.scn").instantiate(), where)


func _process(dt: float) -> void:
	now += dt
	for tile in _tiles:
		if tile:
			_settle(tile, dt)
	for i in _marks.size():
		_marks[i].get_child(0).scale = Vector3.ONE * (1 + .08 * sin(now * 5 + i * .6))


## A spring holds each tile in its place.
func _settle(tile: Tile, dt: float) -> void:
	var n := tile.node
	n.visible = not tile.gone or tile.going < 1
	if tile.gone:
		tile.going = minf(1, tile.going + dt / FALL_TIME)
		var k := smoothstep(.25, 1, tile.going)
		var shiver := (1 - k) * .05 * sin(tile.going * 60)
		n.position.y = -1.3 * k * k
		n.rotation = Vector3(tile.lean.x * k + shiver, 0, tile.lean.y * k - shiver)
		n.scale = Vector3.ONE * (1 - .45 * k)
		if tile.going == 1:
			n.position.y = -.5 # where it comes up from in the next round
			n.rotation = Vector3.ZERO
			n.scale = Vector3.ONE * .6
		return
	dt = minf(dt, .03) # a long frame would throw the spring out of control
	tile.speed += (-n.position.y * 160 - tile.speed * 11) * dt
	n.position.y += tile.speed * dt
	n.scale = Vector3.ONE * lerpf(n.scale.x, 1, minf(1, dt * 6))
	n.rotation.x = tile.speed * .03 * tile.lean.x
	n.rotation.z = tile.speed * .03 * tile.lean.y
