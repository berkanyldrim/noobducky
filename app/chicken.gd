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
var _tone := Color.WHITE ## of its feathers
var _path: Tween
var _hat: Node3D ## null without one
var _comb: Node3D
var _wings: Node3D ## golden ones, while it holds them
var _dome: MeshInstance3D ## its shield
var _turns: Label3D ## how long the shield lasts
var _egg: Node3D ## the one that broke on its head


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
	_hat = null
	_egg = null
	for c in get_children():
		c.free()
	var on := outfit(loadout)
	var model: Node3D = load(scene_path("chicken", on.chicken)).instantiate()
	add_child(model)
	_anim = model.find_child("AnimationPlayer")
	_anim.playback_default_blend_time = .1
	_comb = model.find_child("comb")
	for slot in ["hat", "neck"]:
		if on[slot] != "none":
			var item: Node3D = load(scene_path(slot, on[slot])).instantiate()
			model.find_child("socket_" + slot).add_child(item)
			if slot == "hat":
				_hat = item
	_stars = load("res://models/stars.scn").instantiate()
	_stars.position.y = .75
	add_child(_stars)
	_splash = load(scene_path("splash", on.splash))
	_wings = load("res://models/wings.scn").instantiate()
	_wings.position = Vector3(0, .5, -.26)
	_wings.scale = Vector3.ONE * 1.8
	add_child(_wings)
	_dome = MeshInstance3D.new()
	_dome.mesh = SphereMesh.new()
	_dome.mesh.radius = .62
	_dome.mesh.height = 1.24
	_dome.position.y = .42
	_dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_dome.material_override = ShaderMaterial.new()
	_dome.material_override.shader = preload("res://shaders/dome.gdshader")
	add_child(_dome)
	_turns = Label3D.new()
	_turns.font = ThemeDB.get_project_theme().default_font
	_turns.font_size = 80
	_turns.outline_size = 26
	_turns.pixel_size = .005
	_turns.outline_modulate = Color("0f3f7a")
	_turns.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_turns.modulate = Color("9fe4ff")
	_turns.position.y = .95
	_dome.add_child(_turns)
	hold(false, 0)
	for item in catalog().items:
		if item.slot == "color" and item.id == on.color:
			_tone = Color(item.body)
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


## Shows the powers it has: wings, and how many turns its shield still lasts.
func hold(wings: bool, shield: int) -> void:
	_wings.visible = wings
	if shield and not _dome.visible:
		create_tween().tween_property(_dome, "scale", Vector3.ONE, .4).from(Vector3.ONE * .2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_dome.visible = shield > 0
	_dome.material_override.set_shader_parameter("flash", 0.0)
	_turns.text = str(shield)


## The shield takes a blow and is gone.
func lose_shield() -> void:
	Sound.play("shield")
	Sound.play("crack")
	_turns.text = ""
	var t := create_tween()
	t.tween_method(func(k: float) -> void: _dome.material_override.set_shader_parameter("flash", k), 1.0, 0.0, .3)
	t.parallel().tween_property(_dome, "scale", Vector3.ONE * 1.5, .3).set_ease(Tween.EASE_OUT)
	t.tween_callback(_dome.hide)


func _process(dt: float) -> void:
	for i in 2 if _wings and _wings.visible else 0:
		_wings.get_child(i).rotation.y = (1 - 2 * i) * (.35 + .35 * sin(Time.get_ticks_msec() * .012))
	rotation.y = lerp_angle(rotation.y, facing, minf(1, dt * 11))


## Drops whatever it was doing and rests at `at`.
func stand(at: Vector3) -> void:
	if _path:
		_path.kill()
	position = at + Vector3.UP * REST
	_stars.hide()
	hold(false, 0)
	_clean()
	_anim.stop() # no blending: it may have been upside down
	calm()


func calm(worried := false) -> void:
	_anim.play("idle", .2, 2.5 if worried else 1.0)


func act(anim: String) -> void:
	_anim.play(anim)


## Travels in an arc that starts after `wait` seconds, then lands.
func travel(to: Vector3, wait: float, time: float, height: float, up := 0.0) -> void:
	var from := position
	to.y = REST + up
	_path = create_tween()
	_path.tween_method(func(k: float) -> void:
		position = from.lerp(to, k) + Vector3.UP * 4 * height * k * (1 - k), 0.0, 1.0, time).set_delay(wait)


## Off the board, stuck in the lawn head down: it plunges, then wobbles.
func soak() -> void:
	_stars.show()
	act("wet")
	Sound.play("thump")
	_path = create_tween()
	_path.tween_property(self, "position:y", Board.GROUND - .3, .16).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	_path.tween_property(self, "position:y", Board.GROUND + .12, .9).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_ELASTIC)


## An egg falls on its head and breaks there; it stays until the chicken stands
## somewhere again. A hat flies off first.
func egg(wait: float) -> void:
	_clean()
	_egg = load("res://models/splat.scn").instantiate()
	_comb.get_parent().find_child("socket_hat").add_child(_egg)
	var whole: Node3D = _egg.get_node("egg")
	var mess: Node3D = _egg.get_node("mess")
	whole.hide()
	mess.hide()
	var t := _egg.create_tween() # ends with the egg
	t.tween_interval(wait)
	if _hat:
		t.tween_property(_hat, "position", Vector3(.5, 1.1, -.4), .3).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
		t.parallel().tween_property(_hat, "scale", Vector3.ONE * .01, .3)
		t.tween_callback(_hat.hide)
	t.tween_callback(whole.show)
	t.tween_property(whole, "position:y", .1, .4).from(2.6).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	t.tween_callback(func() -> void:
		whole.hide()
		mess.show()
		_comb.hide()
		_egg.get_node("shards").emitting = true
		Sound.play("egg"))
	t.tween_property(mess, "scale", Vector3.ONE, .5).from(Vector3(1.5, .2, 1.5)).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_ELASTIC)
	t.parallel().tween_property(mess.get_node("drips"), "scale:y", 1.0, 2.5).from(.3)


func _clean() -> void:
	if _egg:
		_egg.free()
		_egg = null
	if _hat:
		_hat.position = Vector3.ZERO
		_hat.scale = Vector3.ONE
		_hat.show()
	_comb.visible = _hat == null # a hat covers it


func new_splash() -> CPUParticles3D:
	return _splash.instantiate()


## Feathers that come loose and drift down.
func new_plumes(amount := 7) -> CPUParticles3D:
	var p: CPUParticles3D = preload("res://models/plumes.scn").instantiate()
	p.amount = amount
	p.color = _tone
	return p
