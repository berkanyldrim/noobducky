class_name Board
extends Node3D
## The wooden board, its tiles, the eggs left on them and the marks.

const FALL_TIME := .9
const GROUND := -.35 ## height of the lawn around it
const EGG := 1.25 ## size
var now := 0.0
static var _tiles: Array[Tile] = [] ## by cell
var _skins: Array[StandardMaterial3D] = [] ## light and dark
var _marks: Array[Mark] = []
var _shown := []
var _bales: Array[Node3D] = []
var _items := {} ## what lies on the tiles, by cell
var _wave := ShaderMaterial.new()
var _target := Sprite3D.new() ## over a rival that can be hit: its body hides the mark


class Tile:
	var node: MeshInstance3D
	var egg: Node3D
	var speed := 0.0
	var gone := false
	var going := 1.0 ## how far it has fallen, 0 to 1
	var lean := Vector2(randf_range(-1, 1), randf_range(-1, 1))


static func at(cell: int) -> Vector3:
	return Vector3(cell % Duel.SIZE - 2.5, 0, cell / Duel.SIZE - 2.5)


## How far a tile is from its rest, after a landing for one.
static func height(cell: int) -> float:
	return _tiles[cell].node.position.y if not _tiles[cell].gone else 0.0


func _ready() -> void:
	_tiles.clear()
	var mesh: Mesh = load("res://models/tile.res")
	for i in 2:
		_skins.append(mesh.surface_get_material(0).duplicate())
	for cell in Duel.CELLS:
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
		_tiles.append(tile)
	for i in 4:
		_bales.append(load("res://models/bale.scn").instantiate())
		_tiles[i].node.add_child(_bales[i])
		_bales[i].position.y = .05
	for i in 24: # the most moves a chicken can have, with wings
		_marks.append(Mark.new())
		add_child(_marks[i])
	_target.texture = load("res://icons/hit.svg")
	_target.pixel_size = .0045
	_target.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_target.no_depth_test = true
	_target.hide()
	add_child(_target)
	var whole := MeshInstance3D.new()
	whole.mesh = PlaneMesh.new()
	whole.mesh.size = Vector2(Duel.SIZE, Duel.SIZE)
	whole.position.y = .08
	whole.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_wave.shader = preload("res://shaders/wave.gdshader")
	_wave.set_shader_parameter("strength", 0.0)
	_wave.set_shader_parameter("far", 0.0)
	whole.material_override = _wave
	add_child(whole)


## The colours of the light and the dark tiles.
func tint(colors: Array) -> void:
	for i in 2:
		_skins[i].albedo_color = Color(colors[i])


## Shows a round.
func reset(duel: Duel) -> void:
	for cell in Duel.CELLS:
		_tiles[cell].gone = duel.broken >> cell & 1
		_tiles[cell].egg.visible = duel.is_blocked(cell) and not duel.bales >> cell & 1
		_tiles[cell].egg.scale = Vector3.ONE * EGG
		_tiles[cell].going = 1.0
		_tiles[cell].speed = randf_range(.2, .6)
	var straw := Duel.cells(duel.bales)
	for i in _bales.size():
		_bales[i].visible = i < straw.size()
		if _bales[i].visible:
			_bales[i].reparent(_tiles[straw[i]].node, false)
			_bales[i].rotation.y = straw[i] * 1.7
	for cell in _items.keys():
		_items[cell].queue_free()
	_items.clear()
	serve(duel.items)


## Shows the items that lie on the board: new ones drop in, others go.
func serve(items: Dictionary) -> void:
	for cell: int in _items.keys():
		if not items.has(cell):
			_items[cell].queue_free()
			_items.erase(cell)
	for cell: int in items:
		if not _items.has(cell):
			var it: Node3D = load("res://models/%s.scn" % items[cell]).instantiate()
			_tiles[cell].node.add_child(it)
			_items[cell] = it
			it.set_meta("up", 1.6)
			it.create_tween().tween_method(func(up: float) -> void: it.set_meta("up", up), 1.6, 0.0, .6).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
			it.scale = Vector3.ONE * .01
			it.create_tween().tween_property(it, "scale", Vector3.ONE * 1.6, .25)
			dust(at(cell))


## The chicken that lands on an item takes it.
func take(cell: int) -> void:
	var it: Node3D = _items.get(cell)
	if not it:
		return
	_items.erase(cell)
	it.reparent(self)
	var t := it.create_tween()
	t.tween_property(it, "position:y", 1.5, .3).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
	t.tween_property(it, "scale", Vector3.ONE * .01, .2)
	t.tween_callback(it.queue_free)


## The chicken that leaves lays an egg, and nobody can go there any more.
func lay(cell: int) -> void:
	var egg := _tiles[cell].egg
	egg.show()
	egg.scale = Vector3.ONE * .1
	create_tween().tween_property(egg, "scale", Vector3.ONE * EGG, .5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_tiles[cell].speed = -1.2


## The tile breaks loose and falls into the dark.
func drop(cell: int) -> void:
	Sound.play("crack", .08)
	_tiles[cell].gone = true
	_tiles[cell].going = 0.0
	dust(at(cell))


func push(cell: int, speed: float) -> void:
	_tiles[cell].speed = speed


## Shakes the tiles around a landing.
func shock(where: Vector3, strength := 1.0) -> void:
	for tile in _tiles:
		var d := Vector2(tile.node.position.x - where.x, tile.node.position.z - where.z).length()
		if d > .5:
			tile.speed -= 1.6 * strength * exp(-d)


## Marks where the chicken can go. An empty list hides the marks. `danger` is the
## mask of the cells that the boss strikes next.
func mark(from: int, rival: int, cells: PackedInt32Array, danger := 0) -> void:
	var shown := [from, rival, cells, danger]
	if shown == _shown:
		return
	_shown = shown
	_target.visible = cells.has(rival)
	_target.position = at(rival) + Vector3.UP * 1.55
	for i in _marks.size():
		if i >= cells.size():
			_marks[i].hide()
			continue
		var c := cells[i]
		var way := at(c) - at(from)
		_marks[i].put(c, Mark.HIT if c == rival else Mark.FLY if Duel.is_fly(from, c) else Mark.WALK, way, way.length() * .06, danger >> c & 1)


## The edges of the tiles around a landing light up, further and further out.
func wave(where: Vector3, strength: float) -> void:
	_wave.set_shader_parameter("from", Vector2(where.x, where.z))
	var t := create_tween()
	t.tween_property(_wave, "shader_parameter/far", 2.2 + 2 * strength, .6).from(0.0)
	t.parallel().tween_property(_wave, "shader_parameter/strength", 0.0, .6).from(strength)


func burst(bits: CPUParticles3D, where: Vector3) -> void:
	add_child(bits)
	bits.position = where + Vector3.UP * .08
	bits.finished.connect(bits.queue_free)
	bits.emitting = true


func dust(where: Vector3) -> void:
	burst(preload("res://models/dust.scn").instantiate(), where)


func _process(dt: float) -> void:
	now += dt
	_target.scale = Vector3.ONE * (1 + .12 * sin(now * 8))
	for cell: int in _items: # they sway, so that their front stays in sight
		_items[cell].position.y = .5 + .05 * sin(now * 3 + cell) + _items[cell].get_meta("up")
		_items[cell].rotation.y = .7 * sin(now * 1.6 + cell)
	for tile in _tiles:
		_settle(tile, dt)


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
