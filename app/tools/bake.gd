extends SceneTree
## The source of every model in the game: builds them from code and saves them.
## godot --path app -s tools/bake.gd
## Not with --headless: without a renderer the MultiMeshes are saved empty.

const HALF := 3.72 ## half the pond's width, as in water.gdshader
const FPS := 30.0
const UPSIDE_DOWN := 3 * PI ## a turn and a half, so that fall ends where wet begins
const HIP := -.15 ## height of the classic duck's legs in its body

var ball: Mesh
var tex := {} ## the textures, by name


func _init() -> void:
	seed(7)
	for d in ["cosmetics/duck", "cosmetics/hat", "cosmetics/neck", "cosmetics/splash", "models"]:
		DirAccess.make_dir_recursive_absolute("res://" + d)
	bake_textures()
	ball = sphere(1, 24, 12)
	bake_duck()
	bake_hats()
	for s in [["scarf_blue", "2673d9"], ["scarf_red", "ee3f3f"]]:
		bake_scarf(s[0], s[1])
	bake_water()
	bake_stars()
	bake_leaf()
	bake_lotus()
	bake_garden()
	bake_shafts()
	quit()


# ---- textures: small, seamless, made from noise ----

const PIXELS := 256


func bake_textures() -> void:
	var rough := noise(FastNoiseLite.TYPE_SIMPLEX, .02, 4)
	var fine := noise(FastNoiseLite.TYPE_SIMPLEX, .06, 3)
	keep("rock_n", bumps(rough, 7))
	keep("waves_n", bumps(noise(FastNoiseLite.TYPE_SIMPLEX, .012, 2), 10))
	keep("grain", draw(func(x: int, y: int) -> float: return .76 + .24 * fine.get_pixel(x, y).r))
	# Rows of rounded feathers, each row shifted by half a feather.
	keep("feathers_n", bumps(draw(func(x: int, y: int) -> float: return scales(x, y, 8, 8) * .8 + .2 * fine.get_pixel(x, y).r), 5))
	keep("shingles_n", bumps(draw(func(x: int, y: int) -> float: return scales(x, y, 4, 4)), 9))
	keep("shingles", draw(func(x: int, y: int) -> float: return .55 + .45 * smoothstep(0, .6, scales(x, y, 4, 4)) - .1 * fine.get_pixel(x, y).r))
	var planks := draw(func(x: int, y: int) -> float:
		return smoothstep(0, .07, 1 - absf(2 * fmod(y / 64.0, 1) - 1)) * (.72 + .28 * fine.get_pixel(x / 8, y).r))
	keep("planks", draw(func(x: int, y: int) -> float: return .45 + .55 * planks.get_pixel(x, y).r))
	keep("planks_n", bumps(planks, 6))
	# Light through water: thin bright lines where the borders of random cells meet.
	var slow := noise(FastNoiseLite.TYPE_SIMPLEX, .012, 1)
	var seeds := []
	for i in 34:
		seeds.append(Vector2(randf(), randf()))
	keep("caustics", draw(func(x: int, y: int) -> float:
		var a := 9.0
		var b := 9.0
		var bend := Vector2(slow.get_pixel(x, y).r, slow.get_pixel(y, x).r)
		for s: Vector2 in seeds:
			var d := (Vector2(x, y) / PIXELS + bend * .12 - s).posmod(1)
			var l := Vector2(minf(d.x, 1 - d.x), minf(d.y, 1 - d.y)).length()
			b = clampf(l, a, b)
			a = minf(a, l)
		return pow(1 - smoothstep(0, .045, b - a), 2)))


func noise(type: FastNoiseLite.NoiseType, frequency: float, octaves: int) -> Image:
	var n := FastNoiseLite.new()
	n.noise_type = type
	n.frequency = frequency
	n.fractal_octaves = octaves
	return n.get_seamless_image(PIXELS, PIXELS)


func draw(height: Callable) -> Image:
	var image := Image.create_empty(PIXELS, PIXELS, false, Image.FORMAT_L8)
	for y in PIXELS:
		for x in PIXELS:
			var v: float = height.call(x, y)
			image.set_pixel(x, y, Color(v, v, v))
	return image


## Height of overlapping round scales, highest at the free end of each.
func scales(x: int, y: int, across: int, down: int) -> float:
	var v := float(y) * down / PIXELS
	var row := floori(v)
	v -= row
	var u := fposmod(float(x) * across / PIXELS + .5 * posmod(row, 2), 1) * 2 - 1
	# The round end of the row above lies over the start of this one.
	return (1 + v) / 2 if v < sqrt(1 - u * u) else v / 2


func bumps(height: Image, strength: float) -> Image:
	var image: Image = height.duplicate()
	image.convert(Image.FORMAT_RGBA8)
	image.bump_map_to_normal_map(strength)
	image.convert(Image.FORMAT_RGB8)
	return image


func keep(called: String, image: Image) -> void:
	image.generate_mipmaps(called.ends_with("_n"))
	var t := ImageTexture.create_from_image(image)
	store(t, "models/%s.res" % called)
	t.take_over_path("res://models/%s.res" % called)
	tex[called] = t


## Gives a material a surface: how often the texture repeats, how deep the bumps are.
func textured(m: StandardMaterial3D, repeat: Vector2, bump: String, depth: float, color := "") -> StandardMaterial3D:
	m.uv1_scale = Vector3(repeat.x, repeat.y, 1)
	m.normal_enabled = true
	m.normal_texture = tex[bump]
	m.normal_scale = depth
	if color:
		m.albedo_texture = tex[color]
	return m


## Light that shines through thin or soft things. The real thing, subsurface
## scattering, is not in the Compatibility renderer.
func soft(m: StandardMaterial3D, through: String, rim := .0) -> StandardMaterial3D:
	m.backlight_enabled = true
	m.backlight = Color(through)
	if rim:
		m.rim_enabled = true
		m.rim = rim
		m.rim_tint = .7
	return m


# ---- helpers ----

func save_scene(root: Node3D, path: String) -> void:
	for n in root.find_children("*", "", true, false):
		n.owner = root
	var scene := PackedScene.new()
	scene.pack(root)
	store(scene, path + ".scn")
	root.free()


func store(res: Resource, path: String) -> void:
	var err := ResourceSaver.save(res, "res://" + path, ResourceSaver.FLAG_COMPRESS)
	assert(err == OK, path)
	print(path)


func group(parent: Node3D, called: String, at := Vector3.ZERO) -> Node3D:
	var n := Node3D.new()
	n.name = called
	n.position = at
	if parent:
		parent.add_child(n)
	return n


func add(parent: Node3D, mesh: Mesh, mat: Material, at := Vector3.ZERO, size := Vector3.ONE, turn := Vector3.ZERO, called := "") -> MeshInstance3D:
	mesh = mesh.duplicate()
	mesh.surface_set_material(0, mat)
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.rotation_order = EULER_ORDER_XYZ
	m.position = at
	m.rotation = turn
	m.scale = size
	if called:
		m.name = called
	parent.add_child(m)
	return m


func mat(color: String, rough := .6, called := "") -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(color)
	m.roughness = rough
	m.resource_name = called
	return m


func flat(color: String) -> StandardMaterial3D:
	var m := mat(color)
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m


func tinted(rough: float) -> StandardMaterial3D:
	var m := mat("ffffff", rough)
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	return m


func sphere(r: float, seg := 24, rings := 12) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2
	m.radial_segments = seg
	m.rings = rings
	return m


func torus(r: float, tube: float, rings := 40, sides := 12) -> TorusMesh:
	var m := TorusMesh.new()
	m.inner_radius = r - tube
	m.outer_radius = r + tube
	m.rings = rings
	m.ring_segments = sides
	return m


func cylinder(top: float, bottom: float, height: float, seg := 16) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = top
	m.bottom_radius = bottom
	m.height = height
	m.radial_segments = seg
	return m


func box(x: float, y: float, z: float) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = Vector3(x, y, z)
	return m


func place(at: Vector3, turn := Vector3.ZERO, size := Vector3.ONE) -> Transform3D:
	return Transform3D(Basis.from_euler(turn, EULER_ORDER_XYZ) * Basis.from_scale(size), at)


## Layer 2 is what the water reflects, see mirror.gd.
func reflected(root: Node3D) -> void:
	for n: VisualInstance3D in root.find_children("*", "VisualInstance3D", true, false):
		if not n.name in ["grass", "flowers", "flower_hearts", "ground"]:
			n.layers = 3


## One mesh from many copies, so they cost one draw call.
func merge(mesh: Mesh, spots: Array) -> ArrayMesh:
	var st := SurfaceTool.new()
	for s: Transform3D in spots:
		st.append_from(mesh, 0, s)
	return st.commit()


func scatter(parent: Node3D, called: String, mesh: Mesh, mat_: Material, spots: Array, colors: Array, shadows := true) -> void:
	mesh = mesh.duplicate()
	mesh.surface_set_material(0, mat_)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = spots.size()
	for i in spots.size():
		mm.set_instance_transform(i, spots[i])
		mm.set_instance_color(i, Color(colors[i % colors.size()]))
	var node := MultiMeshInstance3D.new()
	node.name = called
	node.multimesh = mm
	if not shadows:
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(node)


## Turns a profile (radius, height) from the bottom outside up round the Y axis.
func lathe(points: Array, seg := 40) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for p: Vector2 in points:
		for s in seg + 1:
			var a := TAU * s / seg
			st.add_vertex(Vector3(cos(a) * p.x, p.y, sin(a) * p.x))
	grid(st, points.size() - 1, seg)
	st.generate_normals()
	return st.commit()


func grid(st: SurfaceTool, rows: int, cols: int) -> void:
	for r in rows:
		for s in cols:
			var q := r * (cols + 1) + s
			for i in [q, q + cols + 1, q + 1, q + 1, q + cols + 1, q + cols + 2]:
				st.add_index(i)


# ---- soft shapes: a surface from a distance function ----

func smin(a: float, b: float, k: float) -> float:
	var h := maxf(k - absf(a - b), 0) / k
	return minf(a, b) - h * h * k / 4


func ell(p: Vector3, c: Vector3, r: Vector3) -> float:
	return (((p - c) / r).length() - 1) * minf(r.x, minf(r.y, r.z))


## A capsule with two different ends.
func cone(p: Vector3, a: Vector3, b: Vector3, r1: float, r2: float) -> float:
	var d := b - a
	var h := clampf((p - a).dot(d) / d.length_squared(), 0, 1)
	return (p - a - d * h).length() - lerpf(r1, r2, h)


## Shoots rays out of the origin, so the shape must be star-shaped around it.
func blob(f: Callable, seg := 48) -> ArrayMesh:
	var rings := int(seg * .7)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for r in rings + 1:
		for s in seg + 1:
			var a := PI * r / rings
			var b := TAU * s / seg
			var dir := Vector3(cos(b) * sin(a), cos(a), sin(b) * sin(a))
			var lo := 0.0
			var hi := 1.4
			for n in 22:
				var m := (lo + hi) / 2
				if f.call(dir * m) < 0:
					lo = m
				else:
					hi = m
			var p := dir * lo
			var e := .002
			st.set_normal(Vector3(
				f.call(p + Vector3(e, 0, 0)) - f.call(p - Vector3(e, 0, 0)),
				f.call(p + Vector3(0, e, 0)) - f.call(p - Vector3(0, e, 0)),
				f.call(p + Vector3(0, 0, e)) - f.call(p - Vector3(0, 0, e))).normalized())
			st.set_uv(Vector2(float(s) / seg, float(r) / rings))
			st.add_vertex(p)
	grid(st, rings, seg)
	st.generate_tangents()
	return st.commit()


# ---- the classic duck ----

func bake_duck() -> void:
	var skin := soft(textured(mat("ffc91f", .5, "body"), Vector2(3, 2), "feathers_n", .28), "3a2204", .22)
	var wing_mat := soft(textured(mat("ffb300", .5, "wing"), Vector2(1, 1), "feathers_n", .6), "3a1c02", .22)
	var orange := soft(mat("ff8a1c", .3), "3a1002", .15)
	var pink := mat("ff9a9a", .8)
	pink.albedo_color.a = .75
	pink.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var body_mesh := blob(func(p: Vector3) -> float: return smin(
		smin(ell(p, Vector3.ZERO, Vector3(.35, .29, .42)), ell(p, Vector3(0, .05, .17), Vector3(.3, .28, .27)), .15),
		cone(p, Vector3(0, .08, -.3), Vector3(0, .33, -.58), .16, .035), .2))
	var head_mesh := blob(func(p: Vector3) -> float: return smin(
		smin(ell(p, Vector3(0, .02, 0), Vector3(.31, .3, .3)), ell(p, Vector3(0, -.09, .05), Vector3(.3, .2, .25)), .1),
		cone(p, Vector3(0, .25, -.05), Vector3(0, .4, -.14), .07, .025), .08))
	var bill_mesh := blob(func(p: Vector3) -> float: return smin(
		ell(p, Vector3(0, 0, .02), Vector3(.135, .05, .13)), ell(p, Vector3(0, .022, .11), Vector3(.125, .03, .07)), .06), 32)
	var wing_mesh := blob(func(p: Vector3) -> float: return smin(smin(
		ell(p, Vector3(0, -.02, -.02), Vector3(.055, .15, .2)),
		cone(p, Vector3(0, -.03, -.12), Vector3(0, .05, -.33), .07, .03), .1),
		cone(p, Vector3(0, -.08, -.1), Vector3(0, -.07, -.27), .06, .03), .06), 36)
	var foot_mesh := blob(func(p: Vector3) -> float: return smin(ell(p, Vector3(0, 0, .02), Vector3(.05, .025, .07)), smin(
		cone(p, Vector3.ZERO, Vector3(.07, 0, .1), .03, .02), cone(p, Vector3.ZERO, Vector3(-.07, 0, .1), .03, .02), .04), .04), 24)

	var root := group(null, "classic")
	root.scale = Vector3.ONE * 1.12
	var body := group(root, "body", Vector3(0, .29, 0))
	add(body, body_mesh, skin)
	group(body, "socket_neck", Vector3(0, .255, .17))
	var head := group(body, "head", Vector3(0, .5, .17))
	add(head, head_mesh, skin)
	add(head, bill_mesh, orange, Vector3(0, -.055, .33))
	add(head, ball, mat("e06a08", .4), Vector3(0, -.1, .3), Vector3(.1, .03, .11), Vector3.ZERO, "jaw")
	group(head, "socket_hat", Vector3(0, .24, 0))
	for s: int in [-1, 1]:
		var side := "l" if s < 0 else "r"
		var wing := group(body, "wing_" + side, Vector3(s * .31, .08, .06))
		add(wing, wing_mesh, wing_mat, Vector3(s * .03, -.03, -.05), Vector3.ONE, Vector3(0, 0, s * .22))
		# Turns at the hip; the leg stays inside the body until a pose pushes it out.
		var foot := group(body, "foot_" + side, Vector3(s * .13, HIP, .1))
		add(foot, foot_mesh, orange, Vector3(0, -.12, 0))
		add(foot, cylinder(.022, .022, .16, 10), orange, Vector3(0, -.05, 0))
		var eye := group(head, "eye_" + side, Vector3(s * .155, .06, .243))
		eye.rotation.y = s * .5
		add(eye, ball, mat("15191f", .12), Vector3.ZERO, Vector3(.066, .09, .036))
		add(eye, ball, flat("ffffff"), Vector3(.02, .036, .031), Vector3.ONE * .023)
		add(eye, ball, flat("ffffff"), Vector3(-.016, -.022, .031), Vector3.ONE * .009)
		add(head, ball, pink, Vector3(s * .235, -.055, .185), Vector3(.05, .034, .02), Vector3(0, s * .85, 0))

	var player := AnimationPlayer.new()
	player.name = "AnimationPlayer"
	root.add_child(player)
	var lib := AnimationLibrary.new()
	player.add_animation_library("", lib)
	# Each pose is a function of time; loops repeat a whole number of waves.
	# hop and fly start with a .12 s crouch, while the duck is still on its leaf.
	lib.add_animation("idle", animate(4, true, func(t: float) -> Dictionary:
		var b := sin(TAU * t / 2)
		return {"q": .018 * b, "wing": .03 * b, "eye": .12 if fmod(t + .6, 2.7) < .13 else 1.0,
			"head": Vector3(-.2 + .04 * sin(TAU * t / 4), .26 * sin(TAU * t / 4) * absf(sin(TAU * t / 4)), .05 * sin(TAU * t / 4 + 1))}))
	lib.add_animation("hop", animate(.54, false, func(t: float) -> Dictionary:
		var k := maxf(0, (t - .12) / .42)
		return {"q": -.2 * sin(PI * t / .24) if t < .12 else lerpf(-.2, .16, minf(1, k * 4)), "tilt": Vector3(-.15 * cos(k * PI) if k else 0.0, 0, .14 * sin(k * TAU)),
			"wing": .3 * sin(k * PI), "kick": .7 * sin(k * TAU * 1.5)}))
	lib.add_animation("fly", animate(.97, false, func(t: float) -> Dictionary:
		var k := maxf(0, (t - .12) / .85)
		var air := clampf((t - .1) * 10, 0, 1)
		return {"q": -.24 * sin(PI * t / .24) if t < .12 else lerpf(-.24, .1, minf(1, k * 6)), "tilt": Vector3(.35 * cos(k * PI) * air, 0, 0),
			"wing": air * (.95 + .75 * sin(t * 34)), "feet": .9 * air}))
	lib.add_animation("land", animate(.6, false, func(t: float) -> Dictionary:
		return {"q": -.3 * exp(-6 * t) * cos(14 * t), "wing": .5 * exp(-8 * t)}))
	lib.add_animation("fall", animate(.95, false, func(t: float) -> Dictionary:
		var k := t / .95
		return {"tilt": Vector3(-k * UPSIDE_DOWN, 0, .5 * sin(k * PI)), "wing": .95 + .75 * sin(t * 34), "jaw": .35 + .25 * sin(t * 18), "eye": 1.25, "feet": .9 * (1 - k), "legs": k}))
	lib.add_animation("wet", animate(2, true, func(t: float) -> Dictionary:
		return {"y": -.45 + .035 * sin(TAU * t), "tilt": Vector3(-UPSIDE_DOWN + .08 * sin(TAU * t / 2), 0, .12 * cos(TAU * t / 2)),
			"wing": 1.1 + .2 * sin(TAU * t * 2), "legs": 1.0, "kick": .5 * sin(TAU * t * 2)}))
	lib.add_animation("win", animate(1.2, true, func(t: float) -> Dictionary:
		return {"y": .27 * absf(sin(TAU * t / 1.2)), "q": .12 * absf(sin(TAU * t / 1.2)) - .05, "wing": .8 + .6 * sin(TAU * t * 5), "jaw": .35 + .25 * sin(TAU * t * 2.5), "feet": .6}))
	lib.add_animation("sad", animate(4, true, func(t: float) -> Dictionary:
		return {"q": -.05 + .015 * sin(TAU * t / 2), "eye": .35, "head": Vector3(.3, .12 * sin(TAU * t / 4), 0)}))
	save_scene(root, "cosmetics/duck/classic")


## legs (0 to 1) pushes the feet out and makes them big, kick swings them in turn, q is squash and stretch; the rest names a part and how far it has moved.
func animate(length: float, loop: bool, pose: Callable) -> Animation:
	var a := Animation.new()
	a.length = length
	a.loop_mode = Animation.LOOP_LINEAR if loop else Animation.LOOP_NONE
	var tracks := {}
	var steps := roundi(length * FPS)
	for i in steps + 1:
		var t := length * i / steps
		var p := {"q": 0.0, "y": 0.0, "tilt": Vector3.ZERO, "head": Vector3(-.2, 0, 0), "wing": 0.0, "eye": 1.0, "jaw": 0.0, "feet": 0.0, "legs": 0.0, "kick": 0.0}
		p.merge(pose.call(t), true)
		var values := {
			"body:position": Vector3(0, .29 + p.y, 0), "body:rotation": p.tilt, "body:scale": Vector3(1 - p.q / 2, 1 + p.q, 1 - p.q / 2),
			"body/head:rotation": p.head, "body/head/jaw:rotation": Vector3(p.jaw, 0, 0),
			"body/wing_l:rotation": Vector3(0, 0, -p.wing), "body/wing_r:rotation": Vector3(0, 0, p.wing),
			"body/foot_l:rotation": Vector3(p.feet + p.kick, 0, 0), "body/foot_r:rotation": Vector3(p.feet - p.kick, 0, 0),
			"body/foot_l:position": Vector3(-.13, HIP - .2 * p.legs, .1), "body/foot_r:position": Vector3(.13, HIP - .2 * p.legs, .1),
			"body/foot_l:scale": Vector3.ONE * (1 + .8 * p.legs), "body/foot_r:scale": Vector3.ONE * (1 + .8 * p.legs),
			"body/head/eye_l:scale": Vector3(1, p.eye, 1), "body/head/eye_r:scale": Vector3(1, p.eye, 1),
		}
		for path in values:
			if not tracks.has(path):
				tracks[path] = a.add_track(Animation.TYPE_VALUE)
				a.track_set_path(tracks[path], path)
			a.track_insert_key(tracks[path], t, values[path])
	return a


# ---- things to wear ----

func bake_hats() -> void:
	var root := group(null, "propeller")
	var dome := sphere(.235, 32, 12)
	dome.is_hemisphere = true
	dome.height = .235
	add(root, dome, mat("2f7de0", .5), Vector3(0, -.03, 0), Vector3(1, .72, 1))
	add(root, torus(.232, .024), mat("ffffff", .5), Vector3(0, -.025, 0))
	add(root, cylinder(.014, .014, .1, 8), mat("ffffff"), Vector3(0, .17, 0))
	var spin := group(root, "spin", Vector3(0, .22, 0))
	add(spin, ball, mat("ff5147", .4), Vector3(.1, 0, 0), Vector3(.105, .012, .04), Vector3(.35, 0, 0))
	add(spin, ball, mat("ffce2e", .4), Vector3(-.1, 0, 0), Vector3(.105, .012, .04), Vector3(-.35, 0, 0))
	add(spin, ball, mat("ff5147", .4), Vector3.ZERO, Vector3.ONE * .03)
	add_spin(root, "spin", 1.2)
	save_scene(root, "cosmetics/hat/propeller")

	root = group(null, "straw")
	var hat := group(root, "hat", Vector3(0, 0, -.05))
	hat.rotation_order = EULER_ORDER_XYZ
	hat.rotation = Vector3(-.3, 0, .1)
	hat.scale = Vector3.ONE * .88
	var straw := soft(mat("f0c766", .85), "6a4a10")
	straw.cull_mode = BaseMaterial3D.CULL_DISABLED
	add(hat, lathe([[.0, .2], [.09, .2], [.15, .17], [.175, .08], [.18, 0], [.27, -.02], [.36, .015], [.36, 0], [.27, -.045], [.17, -.03]].map(
		func(p: Array) -> Vector2: return Vector2(p[0], p[1]))), straw)
	add(hat, cylinder(.183, .189, .05, 36), mat("ee3f3f", .6), Vector3(0, .03, 0))
	save_scene(root, "cosmetics/hat/straw")


func bake_scarf(id: String, color: String) -> void:
	var cloth := soft(textured(mat(color, .8), Vector2(5, 1), "rock_n", .5), Color(color).darkened(.6).to_html(false), .3)
	var root := group(null, id)
	add(root, torus(.215, .062), cloth, Vector3.ZERO, Vector3.ONE, Vector3(-.18 + .36, 0, 0))
	add(root, ball, cloth, Vector3(.17, -.105, .19), Vector3(.05, .1, .035), Vector3(0, 0, .35))
	add(root, ball, cloth, Vector3(.09, -.115, .23), Vector3(.045, .085, .035))
	save_scene(root, "cosmetics/neck/" + id)


func add_spin(root: Node3D, path: String, time: float) -> void:
	var a := Animation.new()
	a.length = time
	a.loop_mode = Animation.LOOP_LINEAR
	a.add_track(Animation.TYPE_VALUE)
	a.track_set_path(0, path + ":rotation:y")
	a.track_insert_key(0, 0, 0.0)
	a.track_insert_key(0, time, TAU)
	var lib := AnimationLibrary.new()
	lib.add_animation("spin", a)
	var player := AnimationPlayer.new()
	root.add_child(player)
	player.add_animation_library("", lib)
	player.autoplay = "spin"


# ---- effects ----

func bake_water() -> void:
	drops("cosmetics/splash/water", 44, .1, 3.0, 5.2, 32)
	drops("models/spray", 8, .04, 1.2, 2.0, 60)
	drops("models/bubbles", 14, .05, .5, 1.1, 25, .55)


func drops(path: String, amount: int, size: float, slow: float, fast: float, spread: float, spacing := 0.0) -> void:
	var p := CPUParticles3D.new()
	p.name = path.get_file()
	var drop := sphere(size, 10, 6)
	drop.material = mat("c9f6ff", .1)
	p.mesh = drop
	p.emitting = false
	p.one_shot = true
	p.amount = amount
	p.lifetime = 1.2
	p.explosiveness = 1 - spacing
	if spacing: # they come up one by one, from all over where a leaf was
		p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		p.emission_sphere_radius = .3
	p.direction = Vector3.UP
	p.spread = spread
	p.initial_velocity_min = slow
	p.initial_velocity_max = fast
	p.gravity = Vector3(0, -3 if spacing else -9, 0)
	p.scale_amount_min = .4
	var shrink := Curve.new()
	shrink.add_point(Vector2(0, 1))
	shrink.add_point(Vector2(.7, .8))
	shrink.add_point(Vector2(1, 0))
	p.scale_amount_curve = shrink
	save_scene(p, path)


func bake_stars() -> void:
	var root := group(null, "stars", Vector3(0, .26, 0))
	var spin := group(root, "spin")
	var star := sphere(.055, 4, 1)
	for i in 4:
		add(spin, star, flat("ffe14d"), Vector3(cos(i * PI / 2), 0, sin(i * PI / 2)) * .33)
	add_spin(root, "spin", 1.6)
	save_scene(root, "models/stars")


# ---- the pond ----

func bake_leaf() -> void:
	const RINGS := 8
	const SEG := 54
	const GAP := .3
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for r in RINGS + 2:
		for s in SEG + 1:
			var f := minf(r, RINGS) / RINGS
			var a := GAP / 2 + (TAU - GAP) * s / SEG
			var edge := minf(s, SEG - s) / SEG
			var rad := .455 * f * (1 + .018 * sin(a * 9)) * (.93 + edge * 2.3 if edge < .03 else 1.0)
			var vein := pow(maxf(0, cos(a * 5.5)), 40) if f > .12 else 0.0
			var under := r > RINGS
			var c := Color("6fbf3a").lerp(Color("2f8f36"), f * .85).lerp(Color("a8dd62"), vein * .75)
			if f > .93:
				c = c.lerp(Color("a8dd62"), .4)
			st.set_color(Color("2c7d3a") if under else c)
			var y := .015 if under else .035 + .055 * pow(f, 5) + .012 * sin(a * 4) * f * f + vein * .008
			st.set_uv(Vector2(cos(a), sin(a)) * rad)
			st.add_vertex(Vector3(cos(a) * rad * (.97 if under else 1.0), y, sin(a) * rad * (.97 if under else 1.0)))
	grid(st, RINGS + 1, SEG)
	st.generate_normals()
	st.generate_tangents()
	var m := st.commit()
	var skin := soft(textured(tinted(.42), Vector2(1.6, 1.6), "rock_n", .35, "grain"), "16300a", .1)
	skin.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.surface_set_material(0, skin)
	store(m, "models/leaf.res")


func bake_lotus() -> void:
	var petal := blob(func(p: Vector3) -> float: return ell(p, Vector3.ZERO, Vector3(.075, .17, .03)), 10)
	var spots := []
	for layer in [[8, 1.02, 0], [7, .62, .4], [5, .28, .8]]:
		for k in layer[0]:
			spots.append(Transform3D(Basis(Vector3.UP, TAU * k / layer[0] + layer[2])) * place(Vector3(0, 0, .05), Vector3(layer[1], 0, 0)) * place(Vector3(0, .16, 0)))
	for c in [["pink", "ff9fcb"], ["white", "fff3fa"]]:
		var root := group(null, "lotus_" + c[0])
		add(root, merge(petal, spots), soft(mat(c[1], .5), "8a3a5a" if c[0] == "pink" else "7a6a72", .25))
		add(root, ball, mat("ffd23f"), Vector3(0, .09, 0), Vector3.ONE * .055)
		reflected(root)
		save_scene(root, "models/lotus_" + c[0])


# ---- the garden ----

func bake_garden() -> void:
	var root := group(null, "garden")
	bake_ground(root)
	var stone := blob(func(p: Vector3) -> float: return ell(p, Vector3.ZERO, Vector3(.3, .21, .25)) + .018 * sin(p.x * 13) * cos(p.z * 11), 16)
	var spots := []
	var last := Vector2(99, 99)
	for i in 136:
		var u := TAU * i / 136
		var p := Vector2(cos(u), sin(u))
		p *= pow(pow(absf(p.x), 5.2) + pow(absf(p.y), 5.2), -1 / 5.2) * (HALF + .13)
		if p.distance_to(last) > .46 and (spots.size() < 9 or p.distance_to(Vector2(HALF + .13, 0)) > .4):
			last = p
			spots.append(place(Vector3(p.x, .1, p.y), Vector3(randf() * .2, randf() * TAU, randf() * .2), Vector3.ONE * randf_range(.85, 1.2)))
	scatter(root, "stones", stone, textured(tinted(.8), Vector2(2, 1), "rock_n", 1.1, "grain"), spots, ["c4b9a2", "9da3a3", "d6c7a4", "aca698"])

	var blades := []
	for p in around(420, .45):
		for j in 3:
			blades.append(place(p + Vector3(randf_range(-.09, .09), .1, randf_range(-.09, .09)), Vector3(randf_range(-.4, .4), randf() * TAU, randf_range(-.4, .4)), Vector3.ONE * randf_range(.6, 1.2)))
	scatter(root, "grass", blade(), soft(foliage(tinted(.9)), "3a5a10"), blades, ["7ccb48", "8ad657", "6fbd3f"], false)
	var petals := blob(func(p: Vector3) -> float:
		return maxf(Vector2(p.x, p.z).length() - .1 * (.72 + .28 * absf(cos(atan2(p.z, p.x) * 2.5))), absf(p.y) - .02) * .7, 16)
	var flowers := around(70, .6).map(func(p: Vector3) -> Transform3D: return place(p + Vector3(0, .24, 0), Vector3(randf() * .4, randf() * TAU, randf() * .3), Vector3.ONE * randf_range(.8, 1.3)))
	scatter(root, "flowers", petals, tinted(.7), flowers, ["ffffff", "ff8fc0", "ffe25a", "b99bff"], false)
	scatter(root, "flower_hearts", sphere(.035, 8, 4), tinted(.6), flowers.map(func(t: Transform3D) -> Transform3D: return t.translated_local(Vector3(0, .02, 0))), ["ffc61a"], false)

	const GREENS := ["4fae3c", "66c246", "3f9c40", "7fd050"]
	var puffs := []
	var tones := []
	var trunks := []
	for t in [[-5.3, -6.6, 1.15, 0], [5.4, -6.9, 1.2, 2], [-2.4, -9.2, 1.3, 1], [2.9, -9.8, 1.4, 0], [-7.5, -3, 1.2, 2], [7.6, -3.4, 1.2, 1], [-7.6, -11, 1.5, 3], [7.4, -11, 1.5, 0], [0, -13, 1.6, 2]]:
		trunks.append(place(Vector3(t[0], .7 * t[2], t[1]), Vector3.ZERO, Vector3.ONE * t[2]))
		for b in [[0, 2.1, 0, 1], [.7, 1.65, .25, .68], [-.7, 1.75, .2, .7], [.1, 1.5, .65, .62], [0, 2.8, -.1, .62]]:
			puffs.append(place(Vector3(t[0] + b[0] * t[2], b[1] * t[2], t[1] + b[2] * t[2]), Vector3.ZERO, Vector3.ONE * b[3] * t[2]))
			tones.append(GREENS[(t[3] + int(b[1] > 1.9)) % 4])
	for t in [[-3.2, -5.5, .8, 1], [3.6, -5.6, .85, 0], [-5.6, -.5, .8, 2], [5.7, .3, .8, 3], [-5.2, 4.6, .9, 0], [5.3, 4.9, .9, 1], [-2.2, 6.4, .8, 3], [2.6, 6.6, .85, 2]]:
		for b in [[0, .45, 0, .7], [.55, .3, .2, .5], [-.55, .32, .1, .52], [.1, .25, .5, .45]]:
			puffs.append(place(Vector3(t[0] + b[0] * t[2], b[1] * t[2], t[1] + b[2] * t[2]), Vector3.ZERO, Vector3.ONE * b[3] * t[2]))
			tones.append(GREENS[(t[3] + int(b[3] > .6)) % 4])
	scatter(root, "leaves", bush(), soft(foliage(tinted(.7)), "4a5a18"), puffs, tones)
	add(root, merge(cylinder(.16, .26, 1.5, 12), trunks), textured(mat("9a6238", .9), Vector2(3, 1), "rock_n", 1.4, "grain"))
	bake_house(root)

	var stems := []
	var tips := []
	for p in [[-3.55, -3.35], [-3.3, -3.6], [-3.75, -3.0], [3.6, -3.3], [3.35, -3.6], [3.8, -2.95], [-3.7, 3.3], [3.72, 3.25]]:
		for j in 2:
			var reed := place(Vector3(p[0] + randf_range(-.16, .16), 0, p[1] + randf_range(-.16, .16)), Vector3(randf_range(-.14, .14), 0, randf_range(-.14, .14)), Vector3.ONE * randf_range(.75, 1.1))
			stems.append(reed * place(Vector3(0, .5, 0)))
			tips.append(reed * place(Vector3(0, 1.02, 0), Vector3.ZERO, Vector3(.055, .15, .055)))
	add(root, merge(cylinder(.018, .026, 1, 6), stems), mat("58a83c", .8, "reed"))
	add(root, merge(sphere(1, 12, 8), tips), mat("8a5128", .8))
	reflected(root)
	save_scene(root, "models/garden")


## Beams of light that come down over the pond from where the sun stands.
func bake_shafts() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for b in [[-3.4, -4.2, 1.1], [-1.6, -4.8, .7], [.4, -4.4, 1.5], [2.7, -4.9, .8], [-2.3, -2.2, .9], [1.6, -1.8, 1.2]]:
		var foot := Vector3(b[0], -.1, b[1])
		var top := foot + Vector3(-2.6, 6, 0)
		var wide := Vector3(b[2], 0, 0)
		for k: int in [0, 1, 2, 2, 1, 3]:
			st.set_color(Color(fposmod(b[0] * .37, 1), 0, 0))
			st.set_uv(Vector2(k % 2, 1 - k / 2))
			st.add_vertex([foot, foot + wide, top, top + wide * .7][k])
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/shafts.gdshader")
	var mesh := st.commit()
	mesh.surface_set_material(0, m)
	store(mesh, "models/shafts.res")


## n spots on the grass, at least d from the water.
func around(n: int, d: float) -> Array:
	var out := []
	while out.size() < n:
		var p := Vector3(randf_range(-9, 9), 0, randf_range(-13, 9))
		if maxf(absf(p.x), absf(p.z)) > HALF + d:
			out.append(p)
	return out


## A clump of leaves round a dark heart. Their normals point away from the
## middle, so the whole clump is lit like one soft shape.
func bush() -> ArrayMesh:
	const LEAVES := 170
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var heart := sphere(.8, 12, 6).get_mesh_arrays()
	for i: int in heart[Mesh.ARRAY_INDEX]:
		var p: Vector3 = heart[Mesh.ARRAY_VERTEX][i]
		st.set_color(Color.WHITE * lerpf(.35, .6, p.y / 1.6 + .5))
		st.set_normal(p.normalized())
		st.add_vertex(p)
	for i in LEAVES:
		var y := 1 - 2 * (i + .5) / LEAVES
		var out := Vector3(cos(i * 2.39996) * sqrt(1 - y * y), y, sin(i * 2.39996) * sqrt(1 - y * y))
		var side := out.cross(Vector3(randf() - .5, randf() * .6 - .9, randf() - .5)).normalized()
		var tip := side.cross(out).normalized() # hangs down a little, like shingles
		if tip.y > 0:
			tip = -tip
		var size := randf_range(.2, .3)
		var base := out * randf_range(.78, .92) - tip * size * .5
		var shade := lerpf(.55, 1.0, y * .5 + .5) * randf_range(.86, 1.08)
		var points := [base, base + tip * size * .55 + side * size * .42 + out * .05, base + tip * size * 1.25 + out * .1, base + tip * size * .55 - side * size * .42 + out * .05]
		for k: int in [0, 1, 2, 0, 2, 3]:
			st.set_color(Color.WHITE * shade * (.72 if k == 0 else 1.0))
			st.set_normal((out + side * (.35 if k == 1 else -.35 if k == 3 else 0.0)).normalized())
			st.add_vertex(points[k])
	return st.commit()


## A blade of grass, dark at the root.
func blade() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var points := [Vector3(-.03, 0, 0), Vector3(.03, 0, 0), Vector3(-.022, .14, .02), Vector3(.022, .14, .02), Vector3(0, .28, .075)]
	for k: int in [0, 1, 2, 1, 3, 2, 2, 3, 4]:
		st.set_color(Color.WHITE * lerpf(.6, 1.1, points[k].y / .28))
		st.set_normal(Vector3.UP)
		st.add_vertex(points[k])
	return st.commit()


func foliage(m: StandardMaterial3D) -> StandardMaterial3D:
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.metallic_specular = .05 # no white sheen on leaves
	return m


func bake_ground(root: Node3D) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	var a := HALF - 1.1
	var edge: Array[Vector3] = []
	for corner in [Vector2(a, a), Vector2(-a, a), Vector2(-a, -a), Vector2(a, -a)]:
		var turn := PI / 2 * edge.size() / 13
		for i in 13:
			var u := turn + PI / 2 * i / 12
			edge.append(Vector3(corner.x + 1.12 * cos(u), .1, corner.y + 1.12 * sin(u)))
	edge.append(edge[0])
	for far in [false, true]:
		for p in edge:
			st.add_vertex(Vector3(p.x, 0, p.z).normalized() * 30 + Vector3(0, .1, 0) if far else p)
	grid(st, 1, edge.size() - 1)
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/grass.gdshader")
	m.set_shader_parameter("grain", tex.grain)
	add(root, st.commit(), m, Vector3.ZERO, Vector3.ONE, Vector3.ZERO, "ground").cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func bake_house(root: Node3D) -> void:
	var h := group(root, "house", Vector3(0, .1, -5.35))
	var wood := planked(mat("ffd9a0", .8, "wall"), 1.1)
	var dark := mat("5a3320", 1)
	add(h, box(1.5, .95, 1), wood, Vector3(0, .5, 0))
	var gable := PrismMesh.new()
	gable.size = Vector3(1.5, .62, 1)
	add(h, gable, wood, Vector3(0, 1.28, 0))
	for s: int in [-1, 1]:
		add(h, box(1.14, .1, 1.3), shingled(mat("e03a30", .6, "roof")), Vector3(s * .43, 1.29, .03), Vector3.ONE, Vector3(0, 0, -s * .69))
	add(h, box(.54, .42, .02), dark, Vector3(0, .25, .5))
	add(h, cylinder(.27, .27, .02, 24), dark, Vector3(0, .46, .5), Vector3.ONE, Vector3(PI / 2, 0, 0))
	add(h, cylinder(.12, .12, .02, 20), mat("7fd3ee", .2), Vector3(0, 1.16, .5), Vector3.ONE, Vector3(PI / 2, 0, 0))
	add(h, torus(.13, .035, 24, 10), mat("ffffff"), Vector3(0, 1.16, .51), Vector3.ONE, Vector3(PI / 2, 0, 0))
	add(h, box(.62, .06, 1.15), planked(mat("d99a58", .8), 2), Vector3(0, .03, 1), Vector3.ONE, Vector3(.06, 0, 0))
	var steps := []
	for i in 4:
		steps.append(place(Vector3(0, .085 - i * .015, .62 + i * .26)))
	add(h, merge(box(.62, .035, .05), steps), mat("b67a3e", .8))
	# A low fence on both sides of the house and along the sides of the garden.
	var posts := []
	var rails := []
	for run in [[Vector3(-4.7, 0, -4.7), Vector3(-1.5, 0, -5.3)], [Vector3(4.7, 0, -4.7), Vector3(1.5, 0, -5.3)], [Vector3(-4.75, 0, -4.7), Vector3(-4.85, 0, 1)], [Vector3(4.75, 0, -4.7), Vector3(4.85, 0, 1)]]:
		var along: Vector3 = run[1] - run[0]
		var parts := roundi(along.length() / .8)
		for i in parts + 1:
			posts.append(place(run[0] + along * i / parts + Vector3(0, .36, 0), Vector3(randf_range(-.06, .06), atan2(along.x, along.z), randf_range(-.06, .06))))
		for i in parts:
			for y in [.3, .52]:
				rails.append(place(run[0] + along * (i + .5) / parts + Vector3(0, y, 0), Vector3(randf_range(-.04, .04), atan2(along.x, along.z), 0), Vector3(1, 1, along.length() / parts)))
	add(root, merge(box(.1, .62, .1), posts), planked(mat("c98a52", .85), 1))
	add(root, merge(box(.045, .075, 1.04), rails), planked(mat("dca066", .85), 1))


## Boxes have no useful texture coordinates, so these are laid on from three sides.
func planked(m: StandardMaterial3D, repeat: float) -> StandardMaterial3D:
	textured(m, Vector2(repeat, repeat), "planks_n", .8, "planks")
	m.uv1_scale = Vector3.ONE * repeat
	m.uv1_triplanar = true
	return m


func shingled(m: StandardMaterial3D) -> StandardMaterial3D:
	textured(m, Vector2.ONE, "shingles_n", 1.2, "shingles")
	m.uv1_scale = Vector3.ONE * 1.5
	m.uv1_triplanar = true
	return m
