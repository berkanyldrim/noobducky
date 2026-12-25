class_name Duck
extends Node3D
## A duck put together from a loadout: one item per slot of cosmetics.json.
## A new item is a scene at res://cosmetics/<slot>/<id>.scn plus its line in the
## catalog; docs/DESIGN.md lists what a duck model must contain.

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


## Slots left out get the default item.
func wear(loadout: Dictionary) -> void:
	for c in get_children():
		c.free()
	var on: Dictionary = catalog()["default"].merged(loadout, true)
	var model: Node3D = load(scene_path("duck", on.duck)).instantiate()
	add_child(model)
	_anim = model.find_child("AnimationPlayer")
	_anim.playback_default_blend_time = .1
	for slot in ["hat", "neck"]:
		if on[slot] != "none":
			model.find_child("socket_" + slot).add_child(load(scene_path(slot, on[slot])).instantiate())
	for m: VisualInstance3D in find_children("*", "VisualInstance3D", true, false):
		m.layers = 3 # the water reflects it, see mirror.gd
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


## In the water, head down: it plunges, then bobs up again.
func soak() -> void:
	_stars.show()
	act("wet")
	_path = create_tween()
	_path.tween_property(self, "position:y", -.45, .16).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	_path.tween_property(self, "position:y", REST, .9).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_ELASTIC)


func new_splash() -> CPUParticles3D:
	return _splash.instantiate()
