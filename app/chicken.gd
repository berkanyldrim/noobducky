class_name Chicken
extends Node3D
## A chicken put together from a loadout: one item per slot of cosmetics.json.
## A new item is a scene at res://cosmetics/<slot>/<id>.scn plus its line in the
## catalog; docs/DESIGN.md lists what a chicken model must contain.

const REST := .06 ## height on a leaf

static var _catalog := {}

var facing := 0.0 ## the yaw it turns towards
var _anim: AnimationPlayer
var _stars: Node3D
var _splash: PackedScene
var _path: Tween


static func catalog() -> Dictionary:
	if _catalog.is_empty():
		_catalog = JSON.parse_string(FileAccess.get_file_as_string("res://cosmetics.json"))
	return _catalog


static func scene_path(slot: String, id: String) -> String:
	return "res://cosmetics/%s/%s.scn" % [slot, id]


## A loadout with the default item in every slot that is left out, or that holds
## something this version does not know: an old save, or a rival's newer app.
static func outfit(loadout: Dictionary) -> Dictionary:
	var on: Dictionary = catalog()["default"].duplicate()
	for item in catalog().items:
		if loadout.get(item.slot) == item.id:
			on[item.slot] = item.id
	return on


func wear(loadout: Dictionary) -> void:
	for c in get_children():
		c.free()
	var on := outfit(loadout)
	var model: Node3D = load(scene_path("chicken", on.chicken)).instantiate()
	add_child(model)
	_anim = model.find_child("AnimationPlayer")
	_anim.playback_default_blend_time = .1
	model.find_child("comb").visible = on.hat == "none" # a hat covers it
	for slot in ["hat", "neck"]:
		if on[slot] != "none":
			model.find_child("socket_" + slot).add_child(load(scene_path(slot, on[slot])).instantiate())
	_stars = load("res://models/stars.scn").instantiate()
	_stars.position.y = .75
	add_child(_stars)
	_splash = load(scene_path("splash", on.splash))
	for item in catalog().items:
		if item.slot == "color" and item.id == on.color:
			_paint(model, {"body": Color(item.body), "wing": Color(item.wing)})
	stand(position - Vector3.UP * REST) # stays where it is


func _paint(model: Node, colors: Dictionary) -> void:
	for m: MeshInstance3D in model.find_children("*", "MeshInstance3D"):
		for i in m.mesh.get_surface_count():
			var mat := m.mesh.surface_get_material(i)
			if mat and colors.has(mat.resource_name):
				mat = mat.duplicate()
				mat.albedo_color = colors[mat.resource_name]
				mat.backlight = colors[mat.resource_name].darkened(.8)
				m.set_surface_override_material(i, mat)


func _process(dt: float) -> void:
	rotation.y = lerp_angle(rotation.y, facing, minf(1, dt * 11))


## Drops whatever it was doing and rests at `at`.
func stand(at: Vector3) -> void:
	if _path:
		_path.kill()
	position = at + Vector3.UP * REST
	_stars.hide()
	_anim.stop() # no blending: it may have been upside down
	calm()


func calm(worried := false) -> void:
	_anim.play("idle", .2, 2.5 if worried else 1.0)


func act(anim: String) -> void:
	_anim.play(anim)


## Travels in an arc that starts after `wait` seconds, then lands.
func travel(to: Vector3, wait: float, time: float, height: float) -> void:
	var from := position
	to.y = REST
	_path = create_tween()
	_path.tween_method(func(k: float) -> void:
		position = from.lerp(to, k) + Vector3.UP * 4 * height * k * (1 - k), 0.0, 1.0, time).set_delay(wait)


## Off the board, stuck in the lawn head down: it plunges, then wobbles.
func soak() -> void:
	_stars.show()
	act("wet")
	_path = create_tween()
	_path.tween_property(self, "position:y", Board.GROUND - .3, .16).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	_path.tween_property(self, "position:y", Board.GROUND + .12, .9).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_ELASTIC)


func new_splash() -> CPUParticles3D:
	return _splash.instantiate()
