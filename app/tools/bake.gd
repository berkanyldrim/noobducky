extends SceneTree
## The source of every model in the game: builds them from code and saves them.
## godot --path app -s tools/bake.gd
## Not with --headless: without a renderer the MultiMeshes are saved empty.

const HALF := 3.45 ## half the board's width
const FPS := 30.0
const UPSIDE_DOWN := 3 * PI ## a turn and a half, so that fall ends where wet begins
const HIP := -.15 ## height of the classic chicken's legs in its body

var ball: Mesh
var tex := {} ## the textures, by name


func _init() -> void:
	seed(7)
	for d in ["cosmetics/chicken", "cosmetics/hat", "cosmetics/neck", "cosmetics/splash", "models"]:
		DirAccess.make_dir_recursive_absolute("res://" + d)
	bake_textures()
	ball = sphere(1, 24, 12)
	bake_chicken()
	bake_hats()
	for s in [["scarf_blue", "2673d9"], ["scarf_red", "ee3f3f"]]:
		bake_scarf(s[0], s[1])
	bake_dust()
	bake_stars()
	bake_board()
	bake_egg()
	bake_splat()
	bake_garden()
	bake_shafts()
	bake_frog()
	bake_bull()
	bake_mole()
	bake_crow()
	bake_stage()
	quit()


# ---- textures: small, seamless, made from noise ----

const PIXELS := 256


func bake_textures() -> void:
	var rough := noise(FastNoiseLite.TYPE_SIMPLEX, .02, 4)
	var fine := noise(FastNoiseLite.TYPE_SIMPLEX, .06, 3)
	keep("rock_n", bumps(rough, 7))
	keep("grain", draw(func(x: int, y: int) -> float: return .76 + .24 * fine.get_pixel(x, y).r))
	# Rows of rounded feathers, each row shifted by half a feather.
	keep("feathers_n", bumps(draw(func(x: int, y: int) -> float: return scales(x, y, 8, 8) * .8 + .2 * fine.get_pixel(x, y).r), 5))
	keep("shingles_n", bumps(draw(func(x: int, y: int) -> float: return scales(x, y, 4, 4)), 9))
	keep("shingles", draw(func(x: int, y: int) -> float: return .55 + .45 * smoothstep(0, .6, scales(x, y, 4, 4)) - .1 * fine.get_pixel(x, y).r))
	var planks := draw(func(x: int, y: int) -> float:
		return smoothstep(0, .07, 1 - absf(2 * fmod(y / 64.0, 1) - 1)) * (.72 + .28 * fine.get_pixel(x / 8, y).r))
	keep("planks", draw(func(x: int, y: int) -> float: return .45 + .55 * planks.get_pixel(x, y).r))
	keep("planks_n", bumps(planks, 6))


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


# ---- the classic chicken ----

func bake_chicken() -> void:
	var skin := soft(textured(mat("ffffff", .55, "body"), Vector2(3, 2), "feathers_n", .28), "302a28", .22)
	var wing_mat := soft(textured(mat("e3edf2", .55, "wing"), Vector2(1, 1), "feathers_n", .6), "2a2a30", .22)
	var orange := soft(mat("ff9a1f", .35), "3a1002", .15)
	var red := soft(mat("ea3636", .45), "4a0808", .3)
	var pink := mat("ff9a9a", .8)
	pink.albedo_color.a = .75
	pink.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	# Round in front, with a back that rises into the tail.
	var body_mesh := blob(func(p: Vector3) -> float: return smin(
		smin(ell(p, Vector3.ZERO, Vector3(.35, .3, .38)), ell(p, Vector3(0, .06, .15), Vector3(.31, .29, .28)), .15),
		cone(p, Vector3(0, .06, -.2), Vector3(0, .27, -.42), .2, .1), .2))
	var head_mesh := blob(func(p: Vector3) -> float: return smin(ell(p, Vector3(0, .02, 0), Vector3(.3, .3, .29)), ell(p, Vector3(0, -.09, .04), Vector3(.29, .2, .25)), .1))
	var plume := blob(func(p: Vector3) -> float: return smin(ell(p, Vector3.ZERO, Vector3(.05, .13, .09)), ell(p, Vector3(0, .1, -.03), Vector3(.045, .09, .075)), .05), 28)
	var beak_mesh := blob(func(p: Vector3) -> float: return smin(ell(p, Vector3.ZERO, Vector3(.085, .055, .06)), cone(p, Vector3(0, .005, .02), Vector3(0, -.03, .14), .05, .012), .05), 32)
	var wing_mesh := blob(func(p: Vector3) -> float: return smin(smin(
		ell(p, Vector3(0, -.02, -.02), Vector3(.055, .15, .2)),
		cone(p, Vector3(0, -.03, -.12), Vector3(0, .05, -.31), .07, .035), .1),
		cone(p, Vector3(0, -.08, -.1), Vector3(0, -.08, -.26), .06, .035), .06), 36)
	var toe := cylinder(.016, .024, .13, 10)

	var root := group(null, "classic")
	root.scale = Vector3.ONE * 1.12
	var body := group(root, "body", Vector3(0, .29, 0))
	add(body, body_mesh, skin)
	for f in [[0, .36, -.47, 0, 1.15], [-.075, .31, -.44, .4, 1], [.075, .31, -.44, -.4, 1], [-.12, .22, -.4, .8, .8], [.12, .22, -.4, -.8, .8]]:
		add(body, plume, wing_mat if f[0] else skin, Vector3(f[0], f[1], f[2]), Vector3.ONE * f[4], Vector3(-.5, 0, f[3]))
	group(body, "socket_neck", Vector3(0, .255, .17))
	var head := group(body, "head", Vector3(0, .5, .17))
	add(head, head_mesh, skin)
	add(head, beak_mesh, orange, Vector3(0, -.02, .3))
	add(head, ball, mat("e0740f", .4), Vector3(0, -.065, .295), Vector3(.055, .022, .075), Vector3.ZERO, "jaw")
	for s: int in [-1, 1]:
		add(head, ball, red, Vector3(s * .032, -.145, .275), Vector3(.034, .062, .028), Vector3(.15, 0, s * .15))
	var comb := group(head, "comb", Vector3(0, .29, 0))
	for c in [[-.02, .13, .078], [.055, .02, .1], [.03, -.1, .085], [-.03, -.19, .06]]:
		add(comb, ball, red, Vector3(0, c[0], c[1]), Vector3(c[2] * .62, c[2] * 1.35, c[2] * 1.1))
	group(head, "socket_hat", Vector3(0, .24, 0))
	for s: int in [-1, 1]:
		var side := "l" if s < 0 else "r"
		var wing := group(body, "wing_" + side, Vector3(s * .31, .08, .06))
		add(wing, wing_mesh, wing_mat, Vector3(s * .03, -.03, -.05), Vector3.ONE, Vector3(0, 0, s * .22))
		# Turns at the hip; the leg stays inside the body until a pose pushes it out.
		var foot := group(body, "foot_" + side, Vector3(s * .13, HIP, .1))
		for t in [[-.5, .055], [0, .065], [.5, .055], [PI, -.03]]:
			add(foot, toe, orange, Vector3(sin(t[0]) * absf(t[1]), -.12, cos(t[0]) * absf(t[1])), Vector3(1, 1 if t[1] > 0 else .5, 1), Vector3(PI / 2, t[0], 0))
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
	# hop and fly start with a .12 s crouch, while the chicken is still on its leaf.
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
	save_scene(root, "cosmetics/chicken/classic")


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

func bake_dust() -> void:
	save_scene(bits("dust", 40, .13, 2.2, 4.4, 50), "cosmetics/splash/dust")
	save_scene(bits("dust", 9, .07, .7, 1.4, 80), "models/dust")


func bits(called: String, amount: int, size: float, slow: float, fast: float, spread: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.name = called
	var puff := sphere(size, 10, 6)
	puff.material = mat("ffffff", 1)
	puff.material.vertex_color_use_as_albedo = true
	p.mesh = puff
	p.emitting = false
	p.one_shot = true
	p.amount = amount
	p.lifetime = .9
	p.explosiveness = 1
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = .2
	p.direction = Vector3.UP
	p.spread = spread
	p.initial_velocity_min = slow
	p.initial_velocity_max = fast
	p.gravity = Vector3(0, -5, 0)
	p.scale_amount_min = .4
	var tones := Gradient.new()
	tones.colors = [Color("fff1d2"), Color("cfa873")]
	p.color_initial_ramp = tones
	var shrink := Curve.new()
	shrink.add_point(Vector2(0, .5))
	shrink.add_point(Vector2(.25, 1))
	shrink.add_point(Vector2(1, 0))
	p.scale_amount_curve = shrink
	return p


func bake_stars() -> void:
	var root := group(null, "stars", Vector3(0, .26, 0))
	var spin := group(root, "spin")
	var star := sphere(.055, 4, 1)
	for i in 4:
		add(spin, star, flat("ffe14d"), Vector3(cos(i * PI / 2), 0, sin(i * PI / 2)) * .33)
	add_spin(root, "spin", 1.6)
	save_scene(root, "models/stars")


# ---- the board ----

## A square tile with round edges, and the frame that holds them all.
func bake_board() -> void:
	const SEG := 48
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings := [[0, .06], [.8, .06], [.92, .056], [.975, .04], [1, .01], [1, -.12]]
	for r in rings:
		for s in SEG + 1:
			var a := TAU * s / SEG
			var p := Vector2(cos(a), sin(a))
			p *= pow(pow(absf(p.x), 9) + pow(absf(p.y), 9), -1 / 9.0) * .478 * r[0]
			st.set_uv(p)
			st.add_vertex(Vector3(p.x, r[1], p.y))
	grid(st, rings.size() - 1, SEG)
	st.generate_normals()
	st.generate_tangents()
	var tile := st.commit()
	tile.surface_set_material(0, textured(mat("ffffff", .5), Vector2(1.1, 1.1), "planks_n", .35, "planks"))
	store(tile, "models/tile.res")

	var root := group(null, "frame")
	var wood := planked(mat("a9683a", .7), .9)
	var gold := mat("ffc02e", .3)
	gold.metallic = .5
	add(root, box(6.2, .04, 6.2), mat("2c1a14", 1), Vector3(0, -.32, 0))
	for s: int in [-1, 1]:
		add(root, box(HALF * 2, .62, HALF - 3.02), wood, Vector3(0, -.19, s * (HALF + 3.02) / 2))
		add(root, box(HALF - 3.02, .62, 6.04), wood, Vector3(s * (HALF + 3.02) / 2, -.19, 0))
		for z: int in [-1, 1]:
			add(root, box(.56, .1, .56), gold, Vector3(s * 3.23, .11, z * 3.23))
			add(root, ball, gold, Vector3(s * 3.23, .2, z * 3.23), Vector3.ONE * .13)
	# A pumpkin fills each corner.
	var pumpkin := blob(func(p: Vector3) -> float:
		return ell(p, Vector3.ZERO, Vector3(.4, .3, .4)) * .8 + .035 * absf(cos(atan2(p.z, p.x) * 4)) - .02 + .1 * exp(-30 * Vector2(p.x, p.z).length_squared()), 40)
	var stem := cylinder(.03, .055, .16, 8)
	for i in 4:
		var at := Vector3(2.5 * (1 if i % 2 else -1), .2, 2.5 * (1 if i > 1 else -1))
		add(root, box(.95, .12, .95), wood, Vector3(at.x, -.06, at.z))
		add(root, pumpkin, textured(mat("ff8a24", .5), Vector2(2, 1), "rock_n", .2), Vector3(at.x, .24, at.z), Vector3.ONE * [1.0, .92, .95, 1.05][i], Vector3(0, i * 1.3, .06))
		add(root, stem, mat("5f8f3a", .8), at + Vector3(.02, .32, 0), Vector3.ONE, Vector3(.1, 0, -.25))
	save_scene(root, "models/frame")


## An egg in a little nest: what a chicken leaves behind.
func bake_egg() -> void:
	var root := group(null, "egg")
	var straw := soft(textured(mat("dfb052", .9), Vector2(8, 1), "rock_n", 1.4, "grain"), "4a3408")
	add(root, torus(.2, .062, 30, 10), straw, Vector3(0, .045, 0), Vector3(1, .85, 1))
	add(root, torus(.185, .045, 30, 8), straw, Vector3(0, .1, 0), Vector3.ONE, Vector3(.1, .5, .07))
	var wisps := []
	for i in 16:
		var a := TAU * i / 16
		wisps.append(place(Vector3(cos(a) * .235, .07, sin(a) * .235), Vector3(PI / 2 + randf_range(-.5, .5), -a + randf_range(-.7, .7), 0)))
	add(root, merge(cylinder(.004, .009, .17, 5), wisps), straw)
	add(root, egg_mesh(), soft(mat("fff3dd", .35), "4a3626", .2), Vector3(0, .21, 0), Vector3.ONE, Vector3(.12, 0, .1))
	save_scene(root, "models/egg")


func egg_mesh() -> ArrayMesh:
	return blob(func(p: Vector3) -> float: return ell(p, Vector3.ZERO, Vector3(.15 - .1 * clampf(p.y, -.05, .2), .2, .15 - .1 * clampf(p.y, -.05, .2))), 32)


## An egg that breaks on a head: the whole one, what is left of it, and the shards.
## It hangs on socket_hat, .24 above the middle of a head with a radius of .3.
func bake_splat() -> void:
	var root := group(null, "splat")
	var shell := soft(mat("fff3dd", .35), "4a3626", .2)
	shell.cull_mode = BaseMaterial3D.CULL_DISABLED
	add(group(root, "egg"), egg_mesh(), shell, Vector3(0, .16, 0))
	var white := mat("e9e2bd", .08) # darker than the feathers of a white chicken
	white.albedo_color.a = .8
	white.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var yolk := soft(mat("ffb400", .12), "6a3400", .3)
	var mess := group(root, "mess")
	var cap := sphere(.325, 40, 14)
	cap.is_hemisphere = true
	cap.height = .325
	add(mess, cap, white, Vector3(0, -.075, 0), Vector3(1, .47, 1))
	add(mess, ball, yolk, Vector3(.06, .06, .14), Vector3(.155, .085, .14), Vector3(.5, 0, -.2))
	add(mess, ball, flat("ffffff"), Vector3(.045, .135, .175), Vector3(.022, .012, .014), Vector3(.5, 0, 0))
	# Half of the shell sits there like a cap, with a broken edge.
	var half := lathe([Vector2(.001, .17), Vector2(.05, .16), Vector2(.09, .13), Vector2(.12, .08), Vector2(.135, .02)], 24)
	var hat := group(mess, "half", Vector3(-.08, .09, -.04))
	hat.rotation = Vector3(-.15, 0, .35)
	add(hat, half, shell)
	var teeth := []
	for i in 10:
		var a := TAU * i / 10
		teeth.append(place(Vector3(cos(a) * .131, .0, sin(a) * .131), Vector3(0, PI / 2 - a, PI), Vector3(1, 1 + .5 * (i % 3), 1)))
	var tooth := PrismMesh.new()
	tooth.size = Vector3(.083, .045, .008)
	add(hat, merge(tooth, teeth), shell)
	# Runs down the face; these grow from the top.
	var drips := group(mess, "drips", Vector3(0, -.06, 0))
	for d in [[.55, .17, white], [-.35, .12, white], [1.5, .2, white], [-1.35, .16, white], [2.7, .18, white], [.12, .1, yolk], [.8, .24, yolk], [-.75, .3, yolk]]:
		var out := Vector3(sin(d[0]), 0, cos(d[0])) * .305
		add(drips, ball, d[2], out + Vector3(0, -d[1] / 2, 0), Vector3(.045, d[1] * .7, .028), Vector3(0, d[0], 0))
	var shards := bits("shards", 16, .05, 1.2, 2.4, 70)
	var tones := Gradient.new()
	tones.colors = [Color("fff3dd"), Color("ffc21a")]
	shards.color_initial_ramp = tones
	shards.position.y = .1
	root.add_child(shards)
	save_scene(root, "models/splat")


# ---- the garden ----

func bake_garden() -> void:
	var root := group(null, "garden")
	lawn(root, 0)
	var stone := blob(func(p: Vector3) -> float: return ell(p, Vector3.ZERO, Vector3(.3, .21, .25)) + .018 * sin(p.x * 13) * cos(p.z * 11), 16)
	var spots := []
	for p in around(26, .5):
		spots.append(place(p + Vector3(0, .13, 0), Vector3(randf() * .2, randf() * TAU, randf() * .2), Vector3.ONE * randf_range(.35, 1)))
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
	save_scene(root, "models/garden")


## Beams of light that come down over the board from where the sun stands.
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


# ---- the bosses, and where a match is celebrated ----

func bake_frog() -> void:
	var gold := mat("ffc02e", .28)
	gold.metallic = .55
	var crown := group(null, "crown")
	add(crown, cylinder(.17, .15, .1, 30), gold, Vector3(0, .05, 0))
	add(crown, torus(.155, .022, 30, 8), gold, Vector3(0, .015, 0))
	var points := []
	var pearls := []
	for i in 5:
		var a := TAU * i / 5 + PI / 2
		var out := Vector3(cos(a), 0, sin(a))
		points.append(place(out * .142 + Vector3(0, .15, 0), Vector3.ZERO, Vector3(1, 1, 1)))
		pearls.append(place(out * .142 + Vector3(0, .235, 0)))
	add(crown, merge(cylinder(.008, .062, .15, 10), points), gold)
	add(crown, merge(sphere(.028, 10, 6), pearls), mat("ff5147", .25))
	add(crown, ball, mat("ff5147", .2), Vector3(0, .055, .16), Vector3(.034, .034, .016))
	save_scene(crown, "models/crown")

	var skin := soft(textured(mat("8446dc", .42), Vector2(2, 2), "rock_n", .25), "2a0a4a", .25)
	var pale := soft(mat("ecd2ff", .6), "3a2040")
	var dark := mat("2b1145", .5)
	var body_mesh := blob(func(p: Vector3) -> float: return smin(smin(smin(
		ell(p, Vector3(0, -.03, 0), Vector3(.4, .25, .34)), ell(p, Vector3(0, .1, .06), Vector3(.33, .2, .29)), .12),
		ell(p, Vector3(-.19, .27, .08), Vector3(.12, .12, .11)), .07), ell(p, Vector3(.19, .27, .08), Vector3(.12, .12, .11)), .07))
	var root := group(null, "frog")
	root.scale = Vector3.ONE * 1.1
	var body := group(root, "body", Vector3(0, .27, 0))
	add(body, body_mesh, skin)
	add(body, ball, pale, Vector3(0, -.075, .1), Vector3(.29, .17, .25))
	add(body, ball, dark, Vector3(0, .075, .305), Vector3(.2, .014, .06)) # the mouth
	for s: int in [-1, 1]:
		add(body, ball, dark, Vector3(s * .2, .093, .28), Vector3(.022, .02, .03))
		add(body, ball, dark, Vector3(s * .04, .16, .345), Vector3(.012, .01, .01))
		var eye := group(body, "eye_l" if s < 0 else "eye_r", Vector3(s * .19, .285, .15))
		eye.rotation.y = s * .25
		add(eye, ball, mat("fff6d8", .15), Vector3.ZERO, Vector3(.092, .092, .06))
		add(eye, ball, mat("15191f", .1), Vector3(-s * .01, -.012, .045), Vector3(.045, .055, .025))
		add(eye, ball, flat("ffffff"), Vector3(.012, .012, .067), Vector3.ONE * .013)
		add(eye, ball, skin, Vector3(0, .062, .012), Vector3(.108, .052, .072), Vector3(.1, 0, s * .38)) # a cross brow
		add(body, ball, skin, Vector3(s * .33, -.12, -.06), Vector3(.13, .13, .2), Vector3(0, s * .5, 0))
		for toe in 3:
			add(body, ball, skin, Vector3(s * (.27 + toe * .06), -.225, .24 - toe * .035), Vector3(.032, .022, .07), Vector3(0, s * (.1 + toe * .35), 0))
	var top: Node3D = load("res://models/crown.scn").instantiate()
	top.position = Vector3(0, .3, .0)
	top.rotation.x = -.12
	body.add_child(top)
	save_scene(root, "models/frog")


## An angry eye under a slanted brow; `s` is its side.
func glare(parent: Node3D, s: int, at: Vector3, size: float, lid: Material) -> void:
	var eye := group(parent, "eye_l" if s < 0 else "eye_r", at)
	eye.rotation.y = s * .25
	eye.scale = Vector3.ONE * size
	add(eye, ball, mat("fff6d8", .15), Vector3.ZERO, Vector3(.092, .092, .06))
	add(eye, ball, mat("15191f", .1), Vector3(-s * .012, -.012, .045), Vector3(.045, .055, .025))
	add(eye, ball, flat("ffffff"), Vector3(.012, .012, .067), Vector3.ONE * .013)
	add(eye, ball, lid, Vector3(0, .062, .012), Vector3(.112, .052, .076), Vector3(.1, 0, s * .42))


func bake_bull() -> void:
	var skin := soft(textured(mat("a8442c", .5), Vector2(2, 2), "rock_n", .25), "3a0c06", .25)
	var mane := soft(textured(mat("5b2418", .8), Vector2(3, 2), "feathers_n", .5), "200804", .2)
	var pale := soft(mat("f3cfa6", .55), "4a2a14")
	var horn := mat("fff3da", .35)
	var dark := mat("2e1512", .5)
	var gold := mat("ffc02e", .28)
	gold.metallic = .55
	var root := group(null, "bull")
	root.scale = Vector3.ONE * 1.12
	var body := group(root, "body")
	add(body, blob(func(p: Vector3) -> float: return smin(ell(p, Vector3(0, 0, -.12), Vector3(.26, .23, .3)), ell(p, Vector3(0, .07, .08), Vector3(.3, .28, .25)), .12)), skin, Vector3(0, .36, 0))
	add(body, blob(func(p: Vector3) -> float: return ell(p, Vector3.ZERO, Vector3(.25, .2, .2)) + .012 * sin(p.x * 34) * cos(p.y * 30)), mane, Vector3(0, .6, .05))
	var head := group(body, "head", Vector3(0, .53, .3))
	add(head, blob(func(p: Vector3) -> float: return smin(ell(p, Vector3(0, .03, 0), Vector3(.22, .19, .19)), ell(p, Vector3(0, -.08, .08), Vector3(.18, .13, .16)), .08)), skin)
	add(head, ball, pale, Vector3(0, -.1, .17), Vector3(.165, .115, .12))
	add(head, torus(.05, .013, 24, 8), gold, Vector3(0, -.165, .28), Vector3.ONE, Vector3(PI / 2 - .2, 0, 0))
	add(head, ball, mane, Vector3(0, .19, .06), Vector3(.11, .07, .1))
	for s: int in [-1, 1]:
		add(head, ball, dark, Vector3(s * .06, -.075, .278), Vector3(.026, .032, .02))
		glare(head, s, Vector3(s * .1, .065, .165), .8, skin)
		add(head, ball, skin, Vector3(s * .27, .04, -.02), Vector3(.09, .045, .05), Vector3(0, 0, s * -.3))
		var bones := []
		for i in 9: # a horn that bends up
			var k := i / 8.0
			bones.append(place(Vector3(s * (.17 + .17 * sin(k * 1.7)), .14 + .24 * k * k, .02 + .06 * k), Vector3.ZERO, Vector3.ONE * lerpf(1, .28, k)))
		add(head, merge(sphere(.058, 14, 8), bones), horn)
	for i in 4:
		var limb := group(body, "limb%d" % i, Vector3(.17 * (1 if i % 2 else -1), .24, .14 if i < 2 else -.24))
		add(limb, cylinder(.075, .062, .2, 14), skin, Vector3(0, -.1, 0))
		add(limb, cylinder(.07, .078, .07, 14), dark, Vector3(0, -.205, 0))
	add(body, cylinder(.014, .02, .3, 8), skin, Vector3(0, .42, -.46), Vector3.ONE, Vector3(-.5, 0, 0))
	add(body, ball, mane, Vector3(0, .3, -.54), Vector3(.045, .08, .045))
	save_scene(root, "models/bull")


func bake_mole() -> void:
	var fur := soft(textured(mat("6d5a66", .75), Vector2(4, 3), "feathers_n", .35), "241820", .35)
	var pink := soft(mat("ff9fa8", .45), "5a1c20", .2)
	var yellow := mat("ffc423", .35)
	var root := group(null, "mole")
	root.scale = Vector3.ONE * 1.12
	var earth := []
	for i in 14:
		var a := TAU * i / 14
		earth.append(place(Vector3(cos(a) * .31, .03, sin(a) * .31), Vector3(i, a, 0), Vector3.ONE * randf_range(.75, 1.15)))
	add(root, merge(sphere(.1, 10, 6), earth), textured(mat("7a4a2a", 1), Vector2(2, 2), "rock_n", 1.2, "grain"))
	var body := group(root, "body")
	add(body, blob(func(p: Vector3) -> float: return smin(ell(p, Vector3(0, -.06, 0), Vector3(.29, .3, .26)), ell(p, Vector3(0, .15, .03), Vector3(.24, .22, .22)), .1)), fur, Vector3(0, .32, 0))
	add(body, ball, soft(mat("d9c0b4", .8), "3a2a24"), Vector3(0, .24, .1), Vector3(.2, .2, .175))
	add(body, blob(func(p: Vector3) -> float: return cone(p, Vector3(0, 0, -.02), Vector3(0, .015, .13), .12, .055), 28), fur, Vector3(0, .47, .2))
	add(body, ball, pink, Vector3(0, .49, .385), Vector3(.062, .052, .045))
	for s: int in [-1, 1]:
		add(body, box(.042, .07, .02), mat("ffffff", .3), Vector3(s * .023, .375, .3), Vector3.ONE, Vector3(-.15, 0, 0))
		glare(body, s, Vector3(s * .115, .57, .185), .62, fur)
		var paw := group(body, "paw_l" if s < 0 else "paw_r", Vector3(s * .29, .27, .17))
		paw.rotation = Vector3(.2, s * -.2, s * -.5)
		add(paw, ball, pink, Vector3.ZERO, Vector3(.1, .085, .05))
		for c in 3:
			add(paw, cylinder(.006, .022, .1, 8), mat("fff3da", .35), Vector3((c - 1) * .055, .1, .01), Vector3.ONE, Vector3(.25, 0, (1 - c) * .3))
	var dome := sphere(.235, 32, 12)
	dome.is_hemisphere = true
	dome.height = .235
	var helmet := group(body, "helmet", Vector3(0, .645, -.03))
	helmet.rotation.x = -.24
	add(helmet, dome, yellow, Vector3.ZERO, Vector3(1, .85, 1))
	add(helmet, cylinder(.275, .275, .025, 36), yellow, Vector3(0, .0, .02))
	add(helmet, cylinder(.062, .055, .05, 20), mat("59616e", .4), Vector3(0, .115, .215), Vector3.ONE, Vector3(PI / 2 - .35, 0, 0))
	add(helmet, ball, flat("fffbd0"), Vector3(0, .123, .24), Vector3(.05, .05, .02), Vector3(-.35, 0, 0))
	save_scene(root, "models/mole")


func bake_crow() -> void:
	var coat := soft(textured(mat("353b63", .45), Vector2(3, 2), "feathers_n", .5), "0c1030", .45)
	var wing_mat := soft(textured(mat("262b4b", .45), Vector2(1, 1), "feathers_n", .7), "0c1030", .4)
	var beak := soft(mat("ffb21f", .35), "4a2202", .15)
	var red := soft(mat("e8413b", .8), "4a0a08", .2)
	var root := group(null, "crow")
	root.scale = Vector3.ONE * 1.5
	var body := group(root, "body")
	add(body, blob(func(p: Vector3) -> float: return smin(ell(p, Vector3(0, 0, 0), Vector3(.22, .24, .23)), cone(p, Vector3(0, -.02, -.1), Vector3(0, -.08, -.4), .13, .06), .1)), coat, Vector3(0, .3, 0))
	add(body, torus(.165, .045), red, Vector3(0, .47, .03), Vector3.ONE, Vector3(.15, 0, 0))
	add(body, ball, red, Vector3(.0, .4, .2), Vector3(.075, .085, .03), Vector3(-.2, 0, 0))
	var head := group(body, "head", Vector3(0, .62, .06))
	add(head, blob(func(p: Vector3) -> float: return ell(p, Vector3.ZERO, Vector3(.21, .2, .2))), coat)
	add(head, blob(func(p: Vector3) -> float: return cone(p, Vector3(0, 0, -.02), Vector3(0, -.05, .2), .075, .014), 28), beak, Vector3(0, -.03, .2))
	for i in 3:
		add(head, ball, wing_mat, Vector3((i - 1) * .04, .21, -.04), Vector3(.022, .085, .03), Vector3(-.5, 0, (1 - i) * .45))
	for i: int in 2:
		var s := i * 2 - 1
		glare(head, s, Vector3(s * .095, .05, .145), .78, wing_mat)
		var limb := group(body, "limb%d" % (1 - i), Vector3(s * .19, .4, 0))
		add(limb, blob(func(p: Vector3) -> float: return smin(ell(p, Vector3(0, -.1, -.03), Vector3(.045, .17, .15)), cone(p, Vector3(0, -.14, -.08), Vector3(0, -.24, -.26), .06, .03), .08), 32), wing_mat, Vector3(s * .02, 0, 0), Vector3.ONE, Vector3(0, 0, s * .18))
		add(body, cylinder(.015, .015, .12, 8), beak, Vector3(s * .08, .05, .02))
		for t in [-.5, 0, .5]:
			add(body, cylinder(.01, .017, .1, 8), beak, Vector3(s * .08 + sin(t) * .045, .012, .02 + cos(t) * .045), Vector3.ONE, Vector3(PI / 2, t, 0))
	save_scene(root, "models/crow")

	root = group(null, "stone")
	add(root, blob(func(p: Vector3) -> float: return ell(p, Vector3.ZERO, Vector3(.3, .25, .27)) + .02 * sin(p.x * 13) * cos(p.z * 11), 24), textured(mat("8f99a8", .8), Vector2(2, 1), "rock_n", 1.1, "grain"))
	save_scene(root, "models/stone")


func bake_stage() -> void:
	var root := group(null, "stage")
	lawn(root, 60)
	add(root, cylinder(2.5, 2.55, .06, 48), textured(mat("d9cdb2", .9), Vector2(9, 1), "rock_n", .7, "grain"), Vector3(0, .02, .1))

	var gold := mat("ffc02e", .3)
	gold.metallic = .5
	for p in [[-.95, .8, .56, mat("ff5a45", .55, "roof")], [1.2, .62, .26, mat("5fa8cf", .6)]]:
		var at := Vector3(p[0], .05, 0)
		add(root, cylinder(p[1] * .94, p[1], p[2], 48), p[3], at + Vector3(0, p[2] / 2, 0))
		add(root, cylinder(p[1] * .9, p[1] * .9, .02, 48), planked(mat("e0a566", .8), 1.2), at + Vector3(0, p[2] + .005, 0))
		add(root, torus(p[1] * .94, .04, 56, 10), gold, at + Vector3(0, p[2], 0))
		add(root, torus(p[1], .05, 56, 10), gold, at + Vector3(0, .02, 0))

	var wood := planked(mat("ffd9a0", .8, "wall"), .8)
	var cloth := mat("ff5a45", .8, "roof")
	var white := mat("fff8ea", .8)
	for s: int in [-1, 1]:
		add(root, box(3.6, 2.5, .2), wood, Vector3(s * 2.75, 1.25, -2.9))
		add(root, cylinder(.17, .2, 3.1, 14), textured(mat("e6dcc6", .85), Vector2(3, 1), "rock_n", 1, "grain"), Vector3(s * .98, 1.55, -2.75))
		add(root, ball, gold, Vector3(s * .98, 3.2, -2.75), Vector3.ONE * .17)
		var strips := [[], []]
		var ends := [[], []]
		for i in 8:
			var x: float = s * (1.35 + i * .4)
			strips[i % 2].append(place(Vector3(x, 2.42, -2.42), Vector3(.5, 0, 0)))
			ends[i % 2].append(place(Vector3(x, 2.12, -1.9), Vector3(PI / 2, 0, 0)))
		for i in 2:
			add(root, merge(box(.4, .05, 1.2), strips[i]), [cloth, white][i])
			add(root, merge(cylinder(.2, .2, .04, 20), ends[i]), [cloth, white][i])
	add(root, box(1.7, 1.75, .1), planked(mat("8a5a3c", .85), 1), Vector3(0, .88, -2.85))
	add(root, cylinder(.85, .85, .1, 40), planked(mat("8a5a3c", .85), 1), Vector3(0, 1.75, -2.85), Vector3.ONE, Vector3(PI / 2, 0, 0))
	add(root, torus(.85, .09, 48, 10), gold, Vector3(0, 1.75, -2.82), Vector3.ONE, Vector3(PI / 2, 0, 0))
	add(root, ball, gold, Vector3(.45, .95, -2.78), Vector3.ONE * .06)

	# Flags on two strings, high above.
	var flags := {"ff5a45": [], "ffce2e": [], "5fc3ea": [], "fff8ea": []}
	var string := []
	var flag := PrismMesh.new()
	flag.size = Vector3(.26, .34, .015)
	for line in [[Vector3(-4.4, 5.1, -2.4), Vector3(4.4, 4.7, -2.4)], [Vector3(-4.4, 4.0, -2.9), Vector3(4.4, 4.4, -2.9)]]:
		var before: Vector3 = line[0]
		for i in range(1, 23):
			var k := i / 22.0
			var here: Vector3 = line[0].lerp(line[1], k) - Vector3(0, 2.6 * k * (1 - k), 0)
			string.append(place((before + here) / 2, Vector3(0, 0, atan2(here.y - before.y, here.x - before.x)), Vector3(before.distance_to(here), 1, 1)))
			flags[flags.keys()[i % 4]].append(place(here - Vector3(0, .17, 0), Vector3(PI, 0, 0)))
			before = here
	for color in flags:
		add(root, merge(flag, flags[color]), soft(mat(color, .8), Color(color).darkened(.7).to_html(false)))
	add(root, merge(box(1, .02, .02), string), white)

	var puffs := []
	var tones := []
	for b in [[-3.4, .5, -1.7, .75], [-2.75, .35, -1.4, .5], [3.4, .5, -1.7, .75], [2.8, .35, -1.35, .5], [-2.6, .3, 1.5, .5], [-3.2, .4, 1.1, .6], [2.7, .3, 1.5, .5], [3.3, .4, 1.0, .6],
			[-4.2, 3.6, -5.2, 1.7], [-2.2, 4.3, -6, 1.8], [0, 4.0, -5.6, 1.7], [2.2, 4.4, -6, 1.8], [4.2, 3.6, -5.2, 1.7], [-3.2, 6, -7, 1.7], [-.9, 6.4, -7.4, 1.8], [1.5, 6.1, -7, 1.7], [3.7, 6, -7, 1.6]]:
		puffs.append(place(Vector3(b[0], b[1], b[2]), Vector3(0, randf() * TAU, 0), Vector3.ONE * b[3]))
		tones.append(["4fae3c", "66c246", "3f9c40"].pick_random())
	scatter(root, "leaves", bush(), soft(foliage(tinted(.7)), "4a5a18"), puffs, tones)
	var ring := []
	var blades := []
	var blooms := []
	for i in 26:
		var a := TAU * i / 26
		ring.append(place(Vector3(cos(a) * 2.6, .05, sin(a) * 2.6 + .1), Vector3(randf() * .2, randf() * TAU, 0), Vector3.ONE * randf_range(.45, .7)))
	while blades.size() < 420:
		var p := Vector3(randf_range(-4.5, 4.5), 0, randf_range(-2.2, 5.5))
		if p.length() > 2.85:
			blades.append(place(p, Vector3(randf_range(-.4, .4), randf() * TAU, randf_range(-.4, .4)), Vector3.ONE * randf_range(.6, 1.2)))
			if blades.size() % 9 == 0:
				blooms.append(place(p + Vector3(0, .16, 0), Vector3(randf() * .4, 0, 0), Vector3.ONE * randf_range(1, 1.6)))
	scatter(root, "stones", blob(func(p: Vector3) -> float: return ell(p, Vector3.ZERO, Vector3(.3, .21, .25)) + .018 * sin(p.x * 13) * cos(p.z * 11), 16),
		textured(tinted(.8), Vector2(2, 1), "rock_n", 1.1, "grain"), ring, ["c4b9a2", "9da3a3", "d6c7a4"])
	scatter(root, "grass", blade(), soft(foliage(tinted(.9)), "3a5a10"), blades, ["7ccb48", "8ad657"], false)
	scatter(root, "flowers", sphere(.05, 8, 4), tinted(.7), blooms, ["ffffff", "ff8fc0", "ffe25a"], false)

	# Beams that turn behind the winner.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 12:
		for k in [[0, 0.0], [.09, 1.0], [-.09, 1.0]]:
			st.set_color(Color(1, .82, .3, .55 * (1 - k[1])))
			var a: float = TAU * i / 12 + k[0]
			st.add_vertex(Vector3(cos(a), sin(a), 0) * 1.9 * k[1])
	var glow := flat("ffffff")
	glow.vertex_color_use_as_albedo = true
	glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glow.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	glow.cull_mode = BaseMaterial3D.CULL_DISABLED
	glow.disable_fog = true
	add(root, st.commit(), glow, Vector3(-.95, 1.2, -.75), Vector3.ONE, Vector3.ZERO, "beams").cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var paper := BoxMesh.new()
	paper.size = Vector3(.1, .06, .004)
	paper.material = flat("ffffff")
	paper.material.vertex_color_use_as_albedo = true
	var rain := CPUParticles3D.new()
	rain.name = "confetti"
	rain.mesh = paper
	rain.emitting = false
	rain.amount = 90
	rain.lifetime = 5
	rain.preprocess = 1.6
	rain.position = Vector3(0, 4.6, .3)
	rain.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	rain.emission_box_extents = Vector3(2.6, .3, 1.2)
	rain.direction = Vector3.DOWN
	rain.spread = 40
	rain.gravity = Vector3(0, -.35, 0)
	rain.initial_velocity_min = .3
	rain.initial_velocity_max = .8
	rain.particle_flag_rotate_y = true
	rain.angular_velocity_min = -400
	rain.angular_velocity_max = 400
	rain.angle_max = 360
	rain.scale_amount_min = .7
	rain.scale_amount_max = 1.3
	var colors := Gradient.new()
	colors.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CONSTANT
	colors.offsets = [0, .2, .4, .6, .8]
	colors.colors = [Color("ffce2e"), Color("ff5a45"), Color("5fc3ea"), Color("8fdc4e"), Color("ffffff")]
	rain.color_initial_ramp = colors
	rain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(rain)

	var crown: Node3D = load("res://models/crown.scn").instantiate()
	crown.name = "prize"
	root.add_child(crown)
	save_scene(root, "models/stage")


## n spots on the grass, at least d from the board.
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


## `off` picks another part of the lawn: the shader darkens the one under the board.
func lawn(root: Node3D, off: float) -> void:
	var field := PlaneMesh.new()
	field.size = Vector2(60, 60)
	field.center_offset = Vector3(off, 0, 0)
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/grass.gdshader")
	m.set_shader_parameter("grain", tex.grain)
	add(root, field, m, Vector3(-off, 0 if off else .1, 0)).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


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
