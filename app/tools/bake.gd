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
	bake_items()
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
	# One feather: a shaft down the middle, barbs that run off it.
	keep("barbs_n", bumps(draw(func(x: int, y: int) -> float:
		var u := absf(x - 128) / 128.0
		return .5 + .22 * sin((y / 256.0 + u * .35) * TAU * 14) * smoothstep(.03, .2, u) + .28 * (1 - smoothstep(.0, .09, u))), 3))
	for file in DirAccess.get_files_at("res://textures"):
		if file.ends_with(".jpg"):
			tex[file.get_basename()] = load("res://textures/" + file)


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

## A single feather that grows along +Z from the origin, with its back up (+Y).
## `curl` bends the tip down (or up, below 0). Dark at the root.
func plume(long: float, wide: float, curl: float) -> Array:
	var points := []
	for t: float in [0, .45, .78, .94, 1]: # closer together where it turns round
		var half := wide * lerpf(.45, 1.0, smoothstep(0, .6, t)) * sqrt(1 - pow(clampf((t - .55) / .45, 0, 1), 2)) * .5
		points.append([Vector3(0, .16 * wide * (1 - t) - curl * long * t * t, long * t), half, t])
	return points


## Lays feathers in one mesh. Each spot is [root, way it grows, outside, long, wide, curl, shade].
## The normals lean on the surface below, so the coat is lit as one soft thing.
func coat(spots: Array, crisp := .35) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 0
	for s in spots:
		var out: Vector3 = s[2]
		var way: Vector3 = (s[1] - out * s[1].dot(out)).normalized()
		var side := out.cross(way)
		# Its root is under the feathers before it, its tip stands off a little.
		var base := Basis(side, out, way) * Basis(Vector3.RIGHT, -.13)
		var rows := plume(s[3], s[4], s[5])
		for r in rows:
			for k: int in [-1, 0, 1]:
				var p: Vector3 = r[0] + Vector3(k * r[1], -absf(k) * r[1] * .35, 0)
				st.set_color(Color.WHITE * (s[6] * lerpf(.62, 1.0, smoothstep(0, .75, r[2]))))
				st.set_uv(Vector2(k * .5 + .5, r[2]))
				st.set_normal((out + side * k * crisp + way * crisp * r[2]).normalized())
				st.set_tangent(Plane(side, 1))
				st.add_vertex(s[0] + base * p)
		for r in rows.size() - 1:
			for k in 2:
				var q := n + r * 3 + k
				for i in [q, q + 1, q + 3, q + 1, q + 4, q + 3]:
					st.add_index(i)
		n += rows.size() * 3
	return st.commit()


## Covers a soft shape with feathers. `flow` tells which way they grow at a point,
## `size` how big they are there: zero leaves the place bare.
func cover(f: Callable, count: int, flow: Callable, size: Callable, curl := .12) -> Array:
	var spots := []
	for i in count:
		var y := 1 - 2 * (i + .5) / count
		var dir := Vector3(cos(i * 2.39996) * sqrt(1 - y * y), y, sin(i * 2.39996) * sqrt(1 - y * y))
		var lo := 0.0
		var hi := 1.4
		for n in 18:
			var m := (lo + hi) / 2
			if f.call(dir * m) < 0:
				lo = m
			else:
				hi = m
		var p := dir * lo
		var big: float = size.call(p)
		if big <= 0:
			continue
		var e := .004
		var out := Vector3(
			f.call(p + Vector3(e, 0, 0)) - f.call(p - Vector3(e, 0, 0)),
			f.call(p + Vector3(0, e, 0)) - f.call(p - Vector3(0, e, 0)),
			f.call(p + Vector3(0, 0, e)) - f.call(p - Vector3(0, 0, e))).normalized()
		var way: Vector3 = flow.call(p) + Vector3(randf() - .5, randf() - .5, randf() - .5) * .3
		big *= randf_range(.88, 1.12)
		spots.append([p - out * .012, way, out, big, big * .85, curl, randf_range(.93, 1.02)])
	return spots


func bake_chicken() -> void:
	var skin := soft(textured(mat("ffffff", .75, "body"), Vector2.ONE, "barbs_n", .5), "302a28", .15)
	var wing_mat := soft(textured(mat("e3edf2", .7, "wing"), Vector2.ONE, "barbs_n", .7), "2a2a30", .15)
	for m: StandardMaterial3D in [skin, wing_mat]:
		m.vertex_color_use_as_albedo = true
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.metallic_specular = .25
	var bare := skin.duplicate() # the same colour under the feathers
	bare.vertex_color_use_as_albedo = false
	bare.normal_enabled = false
	var orange := soft(textured(mat("f7931e", .45), Vector2(2, 2), "rock_n", .25), "3a1002", .15)
	var horn := mat("6b4a2c", .4)
	var red := soft(textured(mat("dd2a2e", .42), Vector2(3, 3), "rock_n", .45), "5a0808", .3)
	var pink := mat("ff8f8f", .8)
	pink.albedo_color.a = .55
	pink.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	# Full in front, with a back that rises into the tail.
	var body_shape := func(p: Vector3) -> float: return smin(
		smin(ell(p, Vector3.ZERO, Vector3(.33, .285, .37)), ell(p, Vector3(0, .06, .15), Vector3(.3, .28, .27)), .15),
		cone(p, Vector3(0, .06, -.2), Vector3(0, .25, -.38), .19, .1), .2)
	var head_shape := func(p: Vector3) -> float: return smin(ell(p, Vector3(0, .02, 0), Vector3(.285, .285, .275)), ell(p, Vector3(0, -.09, .03), Vector3(.28, .2, .245)), .1)
	var beak_mesh := blob(func(p: Vector3) -> float: return smin(ell(p, Vector3.ZERO, Vector3(.085, .055, .06)), cone(p, Vector3(0, .005, .02), Vector3(0, -.035, .145), .05, .01), .05), 32)
	var comb_mesh := blob(func(p: Vector3) -> float:
		var d := ell(p, Vector3(0, -.01, .02), Vector3(.032, .05, .17))
		for c in [[.125, .055, .036], [.05, .115, .04], [-.045, .115, .038], [-.13, .06, .03]]:
			d = smin(d, cone(p, Vector3(0, 0, c[0] * .75), Vector3(0, c[1], c[0]), c[2], c[2] * .72), .035)
		return d, 40)
	var wattle := blob(func(p: Vector3) -> float: return smin(ell(p, Vector3(0, -.03, 0), Vector3(.032, .05, .024)), ell(p, Vector3(0, .03, 0), Vector3(.02, .04, .018)), .04), 20)

	var root := group(null, "classic")
	root.scale = Vector3.ONE * 1.12
	var body := group(root, "body", Vector3(0, .29, 0))
	add(body, blob(body_shape, 32), bare, Vector3.ZERO, Vector3.ONE * .97)
	add(body, coat(cover(body_shape, 420,
		func(p: Vector3) -> Vector3: return Vector3(p.x * .4, -.75 if p.z > 0 else .15, -1 if p.z < .2 else -.45),
		func(p: Vector3) -> float: return 0.0 if p.y > .22 and p.z > .1 else lerpf(.15, .115, smoothstep(-.3, .3, p.z)))), skin)
	# Fluff at the top of the legs and under the tail.
	var fluff := []
	for i in 26:
		var a := TAU * i / 13
		var low := .03 * (i / 13)
		fluff.append([Vector3(-.075 * sin(a), -.15 - low, .08 + .075 * cos(a)), Vector3(-sin(a) * .1, -1, cos(a) * .1), Vector3(-sin(a), .1, cos(a)).normalized(), .08, .075, .35, randf_range(.84, .93)])
	for s: int in [-1, 1]:
		add(body, coat(fluff), skin, Vector3(s * .13, 0, 0))

	# The tail fans out behind; it lags behind the body when the chicken moves.
	var tail := group(body, "tail", Vector3(0, .2, -.34))
	for layer in [[7, .44, .17, .62, .3, .95], [6, .35, .165, .5, .1, 1.0], [5, .24, .15, .36, -.1, 1.03]]:
		var fan := []
		for i: int in layer[0]:
			var k: float = 2.0 * i / (layer[0] - 1) - 1 # -1 to 1
			var way := Vector3(k * .85, 1.15 - .45 * k * k - layer[4] * .3, -1 + layer[4]).normalized()
			fan.append([Vector3(k * .05, -.02 + layer[4] * .12, .03 + layer[4] * .1), way, Vector3(k * .9, .5, .9).normalized(), layer[1] * (1 - .12 * k * k), layer[2], -.05 + .3 * absf(k), layer[5] * randf_range(.95, 1.02)])
		add(tail, coat(fan, .6), wing_mat if layer[0] != 5 else skin)

	group(body, "socket_neck", Vector3(0, .255, .17))
	var head := group(body, "head", Vector3(0, .5, .17))
	add(head, blob(head_shape, 40), bare)
	# Small feathers from the forehead back; the face stays smooth.
	var down := cover(head_shape, 330,
		func(p: Vector3) -> Vector3: return Vector3(p.x * .3, -.9 if p.y < .1 else -.35, -.75 if p.z < .15 else -.2),
		func(p: Vector3) -> float: return 0.0 if p.z > .1 + .35 * maxf(0, .12 - p.y) and absf(p.x) < .235 or p.y < -.2 else lerpf(.085, .12, smoothstep(.2, -.2, p.z)), .03)
	# The collar: long feathers that hang over the neck and hide where the head turns.
	for ring in [[20, .2, -.08, .13, .1], [22, .225, -.035, .12, .1]]:
		for i: int in ring[0]:
			var a: float = TAU * (i + .5 * (ring[0] % 4) / 2) / ring[0]
			var out := Vector3(sin(a), 0, cos(a) * .95)
			down.append([out * ring[1] + Vector3(0, ring[2] - .08, -.01), out * .55 + Vector3.DOWN, (out + Vector3(0, .35, 0)).normalized(), ring[3] * (.85 if out.z > .5 else 1.0), ring[4], .1, randf_range(.92, 1.0)])
	add(head, coat(down), skin)
	add(head, beak_mesh, orange, Vector3(0, -.02, .285))
	add(head, ball, mat("d9680c", .45), Vector3(0, -.068, .28), Vector3(.055, .022, .075), Vector3.ZERO, "jaw")
	for s: int in [-1, 1]:
		add(head, wattle, red, Vector3(s * .036, -.15, .265), Vector3.ONE * 1.12, Vector3(.15, 0, s * .15))
	var comb := group(head, "comb", Vector3(0, .29, 0))
	add(comb, comb_mesh, red, Vector3(0, .0, .015), Vector3.ONE * 1.15, Vector3(.12, 0, 0))
	group(head, "socket_hat", Vector3(0, .24, 0))

	var toe := cylinder(.013, .021, .115, 8)
	var bead := sphere(1, 10, 5)
	for s: int in [-1, 1]:
		var side := "l" if s < 0 else "r"
		# Folded against the body: long flight feathers below, shorter rows over them.
		var wing := group(body, "wing_" + side, Vector3(s * .315, .1, .08))
		var out := Vector3(s, .12, 0).normalized()
		for row in [[8, .4, .12, -.1, .06, .9], [7, .27, .12, -.05, .12, .97], [6, .17, .115, .0, .17, 1.03]]:
			var feathers := []
			for i: int in row[0]:
				var k: float = float(i) / (row[0] - 1)
				feathers.append([Vector3(s * (.012 + row[4] * .32), lerpf(.1, -.13, k) * (1 - absf(row[3])), lerpf(-.02, .08, 1 - absf(k * 2 - 1)) - k * .02),
					Vector3(0, lerpf(.1, -.62, k), -1), (out + Vector3(0, .35 - .8 * k, .1)).normalized(), row[1] * lerpf(1.05, .72, k), row[2], .16, row[5] * randf_range(.95, 1.03)])
			add(wing, coat(feathers, .5), wing_mat)
		add(wing, ball, wing_mat, Vector3(s * .02, .02, .02), Vector3(.035, .11, .1))
		# Turns at the hip; the leg stays inside the body until a pose pushes it out.
		var foot := group(body, "foot_" + side, Vector3(s * .13, HIP, .1))
		var skinny := SurfaceTool.new() # toes, knuckles and shin in one mesh: one draw call
		var claws := []
		for t in [[-.55, .055, 1.0], [0, .065, 1.15], [.55, .055, 1.0], [PI, .032, .55]]:
			var way := Vector3(sin(t[0]), 0, cos(t[0]))
			skinny.append_from(toe, 0, place(way * t[1] + Vector3(0, -.12, 0), Vector3(PI / 2, t[0], 0), Vector3(1, t[2], 1)))
			skinny.append_from(bead, 0, place(way * (t[1] + .055 * t[2]) + Vector3(0, -.122, 0), Vector3.ZERO, Vector3.ONE * .018))
			claws.append(place(way * (t[1] + .078 * t[2]) + Vector3(0, -.126, 0), Vector3(PI / 2 + .25, t[0], 0)))
		skinny.append_from(cylinder(.02, .024, .16, 10), 0, place(Vector3(0, -.05, 0)))
		skinny.append_from(bead, 0, place(Vector3(0, -.118, 0), Vector3.ZERO, Vector3.ONE * .03))
		for i in 4: # scales on the shin
			skinny.append_from(torus(.02, .006, 12, 6), 0, place(Vector3(0, -.105 + i * .027, 0)))
		add(foot, skinny.commit(), orange)
		add(foot, merge(cylinder(.002, .011, .035, 6), claws), horn).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var eye := group(head, "eye_" + side, Vector3(s * .15, .06, .232))
		eye.rotation.y = s * .5
		add(eye, ball, mat("4a2008", .2), Vector3(0, 0, -.002), Vector3(.072, .097, .035)) # a warm rim
		add(eye, ball, mat("0c0f14", .06), Vector3(0, .002, .002), Vector3(.063, .088, .036))
		add(eye, bead, flat("b0602a"), Vector3(0, -.047, .0205), Vector3(.034, .02, .012)) # light caught low in the eye
		add(eye, ball, flat("ffffff"), Vector3(.02, .036, .031), Vector3.ONE * .023)
		add(eye, bead, flat("ffffff"), Vector3(-.018, -.016, .0335), Vector3.ONE * .009)
		add(head, ball, pink, Vector3(s * .222, -.055, .172), Vector3(.05, .032, .018), Vector3(0, s * .85, 0))

	var player := AnimationPlayer.new()
	player.name = "AnimationPlayer"
	root.add_child(player)
	var lib := AnimationLibrary.new()
	player.add_animation_library("", lib)
	# Each pose is a function of time; loops repeat a whole number of waves.
	# walk, hop and fly start with a .12 s crouch, while the chicken is still on its tile.
	# It breathes, looks about in jerks as birds do, and pecks once in a while.
	lib.add_animation("idle", animate(8, true, func(t: float) -> Dictionary:
		var b := sin(TAU * t / 2)
		var peck := bump(t, 5.0, 6.5)
		var look := 0.0
		var lean := 0.0
		for m in [[.6, 1.9, .5, .14], [2.1, 3.3, -.55, -.16], [3.5, 4.4, .2, .22], [6.9, 7.7, -.3, .1]]:
			var on := smoothstep(m[0], m[0] + .12, t) - smoothstep(m[1], m[1] + .12, t)
			look += m[2] * on
			lean += m[3] * on
		var shake := bump(t, 6.45, 6.85) * sin(t * 60)
		return {"q": .02 * b - .05 * peck, "tilt": Vector3(.38 * peck, .04 * look, .05 * shake), "wing": .03 * b + .3 * absf(shake), "eye": .08 if fmod(t + .6, 2.7) < .12 else 1.0,
			"head": Vector3(-.2 + .55 * peck + .16 * peck * sin(t * 26), look, lean + .12 * shake), "reach": Vector3(0, -.13 * peck, .1 * peck),
			"tail": Vector3(.05 * b - .25 * peck, .25 * shake, 0)}))
	# Four quick steps: the body rolls over the foot that stands, the head stays
	# behind and then darts forward.
	lib.add_animation("walk", animate(.74, false, func(t: float) -> Dictionary:
		var k := maxf(0, (t - .12) / .62)
		var on := smoothstep(0, .15, k) * (1 - smoothstep(.9, 1, k))
		var step := sin(k * TAU * 2)
		var dart := fposmod(k * 4, 1)
		return {"q": -.1 * sin(PI * t / .24) if t < .12 else -.1 * (1 - smoothstep(0, .2, k)) + .045 * absf(step) * on, "y": .035 * absf(step) * on,
			"tilt": Vector3(.13 * on, .1 * step * on, -.13 * step * on), "head": Vector3(-.2 - .1 * on, -.1 * step * on, .1 * step * on),
			"reach": Vector3(0, 0, (.075 * smoothstep(.0, .3, dart) - .1 * dart) * on), "wing": .16 * on, "kick": .85 * step * on,
			"tail": Vector3(-.1 * on, -.22 * step * on, 0)}))
	lib.add_animation("hop", animate(.54, false, func(t: float) -> Dictionary:
		var k := maxf(0, (t - .12) / .42)
		return {"q": -.24 * sin(PI * t / .24) if t < .12 else lerpf(-.24, .16, minf(1, k * 4)), "tilt": Vector3(-.2 * cos(k * PI) if k else .1 * t / .12, 0, .1 * sin(k * TAU)),
			"wing": 1.1 * sin(k * PI), "kick": .7 * sin(k * TAU * 1.5), "tail": Vector3(.35 * sin(k * TAU), 0, 0)}))
	# Crouches with raised wings, beats them hard on the way up and softer after,
	# then leans back with the feet first to land.
	lib.add_animation("fly", animate(.97, false, func(t: float) -> Dictionary:
		var k := maxf(0, (t - .12) / .85)
		var air := clampf((t - .1) * 10, 0, 1)
		var brake := smoothstep(.68, .95, k)
		var beat := sin(k * TAU * 5)
		return {"q": -.28 * sin(PI * t / .24) if t < .12 else lerpf(-.28, .1, minf(1, k * 6)), "y": -.03 * beat * air * (1 - k),
			"tilt": Vector3((lerpf(-.35, .3, smoothstep(0, .45, k)) - .75 * brake) * air, 0, .07 * sin(k * TAU)), "head": Vector3(-.2 - .1 * air + .4 * brake, 0, 0), "reach": Vector3(0, 0, .05 * air),
			"wing": 1.2 * t / .12 if t < .12 else 1.2 + lerpf(1.0, .65, k) * beat, "sweep": .5 * air * maxf(0, cos(k * TAU * 5)), "feet": lerpf(1.1, -.6, brake) * air, "legs": .25 * brake,
			"tail": Vector3(.3 * air - .7 * brake, 0, 0), "fan": 1 + .45 * brake * air}))
	lib.add_animation("land", animate(.7, false, func(t: float) -> Dictionary:
		var s := exp(-6 * t)
		return {"q": -.34 * s * cos(15 * t), "wing": 1.2 * exp(-7 * t) + .25 * exp(-4 * t) * absf(sin(t * 22)), "tilt": Vector3(.18 * s * sin(12 * t), 0, 0), "head": Vector3(-.2 + .4 * s * sin(13 * t), 0, 0),
			"tail": Vector3(-.6 * exp(-5 * t) * cos(13 * t), 0, 0), "fan": 1 + .4 * s}))
	lib.add_animation("fall", animate(.95, false, func(t: float) -> Dictionary:
		var k := t / .95
		return {"tilt": Vector3(-k * UPSIDE_DOWN, 0, .5 * sin(k * PI)), "wing": 1.2 + .95 * sin(t * 34), "sweep": .4 * sin(t * 34 + 1), "jaw": .35 + .25 * sin(t * 18), "eye": 1.25, "feet": .9 * (1 - k), "legs": k,
			"head": Vector3(-.2 + .3 * sin(t * 15), .3 * sin(t * 11), 0), "tail": Vector3(.4 * sin(t * 19), 0, 0), "fan": 1.3}))
	lib.add_animation("wet", animate(2, true, func(t: float) -> Dictionary:
		return {"y": -.45 + .035 * sin(TAU * t), "tilt": Vector3(-UPSIDE_DOWN + .08 * sin(TAU * t / 2), 0, .12 * cos(TAU * t / 2)),
			"wing": 1.1 + .3 * sin(TAU * t * 3), "legs": 1.0, "kick": .6 * sin(TAU * t * 2), "tail": Vector3(.2 * sin(TAU * t * 2), 0, 0)}))
	lib.add_animation("win", animate(1.2, true, func(t: float) -> Dictionary:
		var up := absf(sin(TAU * t / 1.2))
		return {"y": .27 * up, "q": .2 * up - .13, "wing": 1.15 + .9 * sin(TAU * t * 5), "sweep": .3 * cos(TAU * t * 5), "jaw": .35 + .25 * sin(TAU * t * 2.5), "feet": .6 * up,
			"tilt": Vector3(0, 0, .12 * sin(TAU * t / 1.2)), "head": Vector3(-.4 + .2 * up, 0, -.12 * sin(TAU * t / 1.2)), "tail": Vector3(.35 * cos(TAU * t / .6), 0, 0), "fan": 1.25}))
	lib.add_animation("sad", animate(4, true, func(t: float) -> Dictionary:
		var sigh := sin(TAU * t / 2)
		return {"q": -.07 + .02 * sigh, "eye": .4, "head": Vector3(.38 + .04 * sigh, .14 * sin(TAU * t / 4), 0), "reach": Vector3(0, -.05, .03), "wing": .12, "tail": Vector3(-.55, 0, 0), "fan": .75}))
	for m: MeshInstance3D in head.find_children("*", "MeshInstance3D", true, false):
		if m.get_aabb().size.x * m.scale.x < .2 and m.mesh != comb.get_child(0).mesh: # eyes, beak and wattles are inside the shadow of the head
			m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	save_scene(root, "cosmetics/chicken/classic")


## Rises from 0 at `a` to 1 and is back at `b`.
func bump(t: float, a: float, b: float) -> float:
	var edge := (b - a) * .25
	return smoothstep(a, a + edge, t) * (1 - smoothstep(b - edge, b, t))


## A wing lifted by `lift`: from .2 on it opens to the side, and 1.2 is level.
func spread(lift: float, sweep: float, s: int) -> Quaternion:
	var open := smoothstep(.2, 1.1, lift)
	return Quaternion(Vector3.BACK, s * (lift - 1.2) * open) * Quaternion(Vector3.UP, -s * (1.2 * open + sweep)) * Quaternion(Vector3.BACK, s * lerpf(minf(lift, .3), PI / 2, open))


## legs (0 to 1) pushes the feet out and makes them big, kick swings them in turn, q is squash and stretch,
## reach moves the head, wing lifts the wings and sweep swings them forward, fan spreads the tail;
## the rest names a part and how far it has moved.
func animate(length: float, loop: bool, pose: Callable) -> Animation:
	var a := Animation.new()
	a.length = length
	a.loop_mode = Animation.LOOP_LINEAR if loop else Animation.LOOP_NONE
	var tracks := {}
	var steps := roundi(length * FPS)
	for i in steps + 1:
		var t := length * i / steps
		var p := {"q": 0.0, "y": 0.0, "tilt": Vector3.ZERO, "head": Vector3(-.2, 0, 0), "reach": Vector3.ZERO, "wing": 0.0, "sweep": 0.0, "eye": 1.0, "jaw": 0.0, "feet": 0.0, "legs": 0.0, "kick": 0.0, "tail": Vector3.ZERO, "fan": 1.0}
		p.merge(pose.call(t), true)
		var values := {
			"body:position": Vector3(0, .29 + p.y, 0), "body:rotation": p.tilt, "body:scale": Vector3(1 - p.q / 2, 1 + p.q, 1 - p.q / 2),
			"body/head:rotation": p.head, "body/head:position": Vector3(0, .5, .17) + p.reach, "body/head/jaw:rotation": Vector3(p.jaw, 0, 0),
			"body/wing_l:quaternion": spread(p.wing, p.sweep, -1), "body/wing_r:quaternion": spread(p.wing, p.sweep, 1),
			"body/tail:rotation": p.tail, "body/tail:scale": Vector3(p.fan, 1, 1),
			"body/foot_l:rotation": Vector3(p.feet + p.kick, 0, 0), "body/foot_r:rotation": Vector3(p.feet - p.kick, 0, 0),
			"body/foot_l:position": Vector3(-.13, HIP - .2 * p.legs + .05 * maxf(0, p.kick), .1), "body/foot_r:position": Vector3(.13, HIP - .2 * p.legs + .05 * maxf(0, -p.kick), .1),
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
	add(root, torus(.25, .066), cloth, Vector3(0, .0, -.005), Vector3.ONE, Vector3(-.18 + .36, 0, 0))
	add(root, ball, cloth, Vector3(.19, -.12, .26), Vector3(.055, .11, .035), Vector3(0, 0, .35))
	add(root, ball, cloth, Vector3(.1, -.135, .3), Vector3(.05, .1, .035))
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
	var loose := bits("plumes", 7, .1, .8, 1.9, 85)
	loose.mesh = coat([[Vector3(0, 0, -.09), Vector3.BACK, Vector3.UP, .18, .085, .25, 1.0]])
	loose.mesh.surface_set_material(0, foliage(tinted(.8)))
	loose.color_initial_ramp = null
	loose.lifetime = 1.7
	loose.gravity = Vector3(0, -1.3, 0)
	loose.damping_min = 1
	loose.damping_max = 2
	loose.angle_max = 360
	loose.particle_flag_rotate_y = true
	loose.angular_velocity_min = -260
	loose.angular_velocity_max = 260
	loose.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	save_scene(loose, "models/plumes")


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
	tile.surface_set_material(0, textured(mat("ffffff", .62), Vector2(.62, .62), "wood_n", 1.2, "wood"))
	store(tile, "models/tile.res")

	var root := group(null, "frame")
	var wood := planked(mat("8a4a28", .7), .7)
	var gold := mat("ffc02e", .3)
	gold.metallic = .5
	add(root, box(6.2, .04, 6.2), mat("2c1a14", 1), Vector3(0, -.32, 0))
	for s: int in [-1, 1]:
		add(root, box(HALF * 2, .62, HALF - 3.02), wood, Vector3(0, -.19, s * (HALF + 3.02) / 2))
		add(root, box(HALF - 3.02, .62, 6.04), wood, Vector3(s * (HALF + 3.02) / 2, -.19, 0))
		for z: int in [-1, 1]:
			add(root, box(.56, .1, .56), gold, Vector3(s * 3.23, .11, z * 3.23))
			add(root, ball, gold, Vector3(s * 3.23, .2, z * 3.23), Vector3.ONE * .13)
	# A bale of straw fills each corner.
	for i in 4:
		var at := Vector3(2.5 * (1 if i % 2 else -1), 0, 2.5 * (1 if i > 1 else -1))
		add(root, box(.95, .12, .95), wood, at + Vector3(0, -.06, 0))
		bale(root, at, .4 * (i - 1.5), .82)
	save_scene(root, "models/frame")


## A round-edged bale with two ropes and straws that stick out.
func bale(root: Node3D, at: Vector3, turn: float, size := 1.0) -> void:
	var b := group(root, "bale", at)
	b.rotation.y = turn
	b.scale = Vector3.ONE * size
	var straw := soft(textured(mat("d9a441", .95), Vector2.ONE, "straw_n", 1.4, "straw"), "3a2806")
	straw.uv1_triplanar = true
	straw.uv1_scale = Vector3(1.3, 1.3, 1.3)
	straw.metallic_specular = .1
	add(b, blob(func(p: Vector3) -> float:
		var d := Vector3(absf(p.x) - .36, absf(p.y) - .19, absf(p.z) - .24)
		var tied := .035 * exp(-pow((absf(p.x) - .2) * 16, 2))
		return Vector3(maxf(d.x, 0), maxf(d.y, 0), maxf(d.z, 0)).length() + minf(maxf(d.x, maxf(d.y, d.z)), 0) - .1 + tied + .008 * sin(p.x * 31 + p.y * 17) * cos(p.z * 27), 44), straw, Vector3(0, .29, 0))
	var rope := cylinder(.018, .018, 1, 6)
	var ties := []
	for s: int in [-1, 1]:
		for side in [[0, .268, 0, PI / 2, .6], [0, -.268, 0, PI / 2, .6], [0, 0, .318, 0, .5], [0, 0, -.318, 0, .5]]:
			ties.append(place(Vector3(s * .2, .29 + side[1], side[2]), Vector3(side[3], 0, 0), Vector3(1, side[4], 1)))
	add(b, merge(rope, ties), mat("6b3f1d", .9))
	var wisps := []
	for i in 46:
		var out := Vector3(randf_range(-1, 1), randf_range(-.4, 1), randf_range(-1, 1)).normalized()
		wisps.append(place(Vector3(clampf(out.x * .8, -.44, .44), .29 + clampf(out.y * .5, -.27, .27), clampf(out.z * .6, -.32, .32)), Vector3(randf() * TAU, randf() * TAU, 0), Vector3.ONE * randf_range(.6, 1.2)))
	add(b, merge(cylinder(.003, .007, .2, 4), wisps), mat("e6b95a", .95)).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## A thing from tools/props, `across` wide, that stands at `at`.
func prop(root: Node3D, kind: String, at: Vector3, across: float, turn := Vector3.ZERO, called := "") -> void:
	var shape: Node3D = load("res://tools/props/%s.glb" % kind).instantiate()
	var m := textured(mat("ffffff", .75, called), Vector2.ONE, kind + "_n", 1, kind)
	add(root, shape.find_children("*", "MeshInstance3D", true, false)[0].mesh, m, at, Vector3.ONE * across, turn)
	shape.free()


## An egg in a little nest: what a chicken leaves behind.
func bake_egg() -> void:
	var root := group(null, "egg")
	var straw := soft(textured(mat("dfb052", .9), Vector2(5, 1), "straw_n", 1.6, "straw"), "4a3408")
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

## What a chicken can pick up. Each hangs in the air over a tile, about .5 high.
func bake_items() -> void:
	var gold := soft(textured(mat("ffb81f", .38), Vector2.ONE, "barbs_n", .8), "7a4a00", .5)
	gold.vertex_color_use_as_albedo = true
	gold.cull_mode = BaseMaterial3D.CULL_DISABLED
	gold.emission_enabled = true
	gold.emission = Color("ff9a00")
	gold.emission_energy_multiplier = .28
	var root := group(null, "wings")
	for s: int in [-1, 1]:
		var wing := group(root, "wing%d" % (0 if s < 0 else 1), Vector3(s * .035, .02, 0))
		var feathers := []
		for row in 3: # long ones first, short ones over their roots
			for i in 7 - row:
				var k := i / (6.0 - row)
				var way := Vector3(s * lerpf(1.0, .35, k), lerpf(.75, -1.0, k), 0).normalized()
				feathers.append([Vector3(s * (.02 + .1 * (1 - k)), .07 - .1 * k, .012 * row), way, Vector3(0, 0, 1), lerpf(.4, .2, k) * (1 - .27 * row), .1, -.12, 1.0 - .08 * (i % 2)])
		add(wing, coat(feathers, .5), gold)
	save_scene(root, "models/wings")

	root = group(null, "shield")
	var plate := func(grow: float, deep: float) -> Callable:
		return func(p: Vector3) -> float:
			var side := Vector2(absf(p.x) + .2, p.y - .09).length() - .42 - grow
			return -smin(-maxf(side, p.y - .2 - grow), -(absf(p.z) - deep + p.x * p.x * .5), .03)
	var rim := mat("ffc02e", .3)
	rim.metallic = .5
	add(root, blob(plate.call(.03, .035), 72), rim)
	add(root, blob(plate.call(-.012, .055), 72), textured(mat("2f7fe0", .5), Vector2(1.5, 1.5), "wood_n", .8))
	add(root, egg_mesh(), soft(mat("fff3dd", .35), "4a3626", .2), Vector3(0, .02, .045), Vector3(.62, .62, .25))
	add(root, egg_mesh(), soft(mat("fff3dd", .35), "4a3626", .2), Vector3(0, .02, -.045), Vector3(.62, .62, .25))
	save_scene(root, "models/shield")

	root = group(null, "corn")
	var grains := []
	for i in 13:
		var y := -.2 + i * .036
		var r := .108 * sqrt(1 - pow(maxf(0, y + .04) / .31, 2))
		for n in 11:
			var a := TAU * (n + .5 * (i % 2)) / 11
			grains.append(place(Vector3(cos(a) * r, y, sin(a) * r), Vector3(0, -a, 0), Vector3(.026, .021, .033)))
	var yellow := soft(mat("ffc928", .35), "8a5a00", .3)
	add(root, ball, yellow, Vector3(0, -.01, 0), Vector3(.1, .25, .1))
	add(root, merge(sphere(1, 8, 5), grains), yellow)
	var husk := []
	for i in 7:
		var a := TAU * i / 7
		var out := Vector3(cos(a), .25, sin(a)).normalized()
		husk.append([Vector3(cos(a) * .05, -.27, sin(a) * .05), Vector3(cos(a) * .35, 1, sin(a) * .35), out, .5 if i % 2 else .4, .24, -.3, 1.0 - .12 * (i % 2)])
	var leaf := foliage(soft(mat("5fae2e", .6), "2c5a10", .2))
	leaf.vertex_color_use_as_albedo = true
	add(root, coat(husk, .5), leaf)
	add(root, cylinder(.03, .022, .09, 8), mat("8fae4e", .7), Vector3(0, -.3, 0))
	save_scene(root, "models/corn")


const AREA := Rect2(-11, -14, 22, 22) ## the part of the lawn that ground.res covers

func bake_garden() -> void:
	var root := group(null, "garden")
	var dark := [[0, -5.5, 1.9]] # x, z and reach of what stands on the grass
	var stone := blob(func(p: Vector3) -> float: return ell(p, Vector3.ZERO, Vector3(.3, .21, .25)) + .018 * sin(p.x * 13) * cos(p.z * 11), 16)
	var spots := []
	for p in around(30, .35):
		var size := randf_range(.35, 1)
		spots.append(place(p + Vector3(0, .13, 0), Vector3(randf() * .2, randf() * TAU, randf() * .2), Vector3.ONE * size))
		dark.append([p.x, p.z, size * .45])
	scatter(root, "stones", stone, textured(tinted(.85), Vector2(2, 1), "rock_n", 1.1, "grain"), spots, ["c4b9a2", "9da3a3", "d6c7a4", "aca698"])

	var tufts := []
	for p in around(900, .3):
		tufts.append(place(p + Vector3(0, .09, 0), Vector3(randf_range(-.1, .1), randf() * TAU, randf_range(-.1, .1)), Vector3.ONE * randf_range(.6, 1.25)))
	scatter(root, "grass", tuft(), soft(foliage(tinted(.9)), "3a5a10"), tufts, ["7ccb48", "8ad657", "6fbd3f"], false)
	var stems := []
	var flowers := []
	for i in 26: # they grow in groups
		var home: Vector3 = around(1, .7)[0]
		for n in randi_range(2, 5):
			var p := home + Vector3(randf_range(-.4, .4), 0, randf_range(-.4, .4))
			var tall := randf_range(.18, .34)
			stems.append(place(p + Vector3(0, .1 + tall / 2, 0), Vector3.ZERO, Vector3(1, tall, 1)))
			flowers.append(place(p + Vector3(0, .1 + tall, 0), Vector3(randf_range(.1, .7), randf_range(-.6, .6), randf_range(-.3, .3)), Vector3.ONE * randf_range(.8, 1.25)))
	add(root, merge(cylinder(.007, .01, 1, 5), stems), mat("4f8f35", .8))
	scatter(root, "flowers", daisy(), foliage(tinted(.7)), flowers, ["ffffff", "ff8fc0", "ffe25a", "b99bff"], false)
	scatter(root, "flower_hearts", sphere(.032, 8, 4), tinted(.6), flowers.map(func(t: Transform3D) -> Transform3D: return t.translated_local(Vector3(0, .012, 0))), ["f5a80c"], false)

	const GREENS := ["4fae3c", "66c246", "3f9c40", "7fd050"]
	var puffs := []
	var tones := []
	var trunks := []
	for t in [[-5.3, -6.6, 1.15, 0], [5.4, -6.9, 1.2, 2], [-2.4, -9.2, 1.3, 1], [2.9, -9.8, 1.4, 0], [-7.5, -3, 1.2, 2], [7.6, -3.4, 1.2, 1], [-7.6, -11, 1.5, 3], [7.4, -11, 1.5, 0], [0, -13, 1.6, 2]]:
		trunks.append(place(Vector3(t[0], .06, t[1]), Vector3(0, randf() * TAU, 0), Vector3.ONE * t[2]))
		dark.append([t[0], t[1], 1.7 * t[2]])
		for b in [[0, 2.1, 0, .95], [.75, 1.7, .25, .66], [-.75, 1.8, .2, .68], [.15, 1.5, .7, .6], [.35, 2.65, -.1, .6], [-.4, 2.6, .1, .55]]:
			puffs.append(place(Vector3(t[0] + b[0] * t[2], b[1] * t[2], t[1] + b[2] * t[2]), Vector3(0, randf() * TAU, 0), Vector3.ONE * b[3] * t[2]))
			tones.append(GREENS[(t[3] + int(b[1] > 1.9)) % 4])
	scatter(root, "crowns", bush(190), soft(foliage(tinted(.7)), "4a5a18"), puffs, tones, false) # ground.res has their shade
	puffs = []
	tones = []
	for t in [[-3.2, -5.6, .85, 1], [3.6, -5.7, .9, 0], [-5.6, -.5, .8, 2], [5.7, .3, .8, 3], [-5.2, 4.6, .9, 0], [5.3, 4.9, .9, 1], [-2.2, 6.4, .8, 3], [2.6, 6.6, .85, 2], [-1.75, -6.3, .8, 0], [1.8, -6.4, .85, 2]]:
		dark.append([t[0], t[1], 1.25 * t[2]])
		for b in [[0, .45, 0, .7], [.6, .3, .2, .48], [-.6, .32, .1, .5], [.1, .25, .5, .43]]:
			puffs.append(place(Vector3(t[0] + b[0] * t[2], b[1] * t[2], t[1] + b[2] * t[2]), Vector3(0, randf() * TAU, 0), Vector3.ONE * b[3] * t[2]))
			tones.append(GREENS[(t[3] + int(b[3] > .6)) % 4])
	scatter(root, "leaves", bush(220), soft(foliage(tinted(.7)), "4a5a18"), puffs, tones)
	add(root, merge(trunk(), trunks), textured(mat("8a5c3c", .95), Vector2(2, 1), "bark_n", 1.6, "bark"))
	bake_house(root)

	# What a farm leaves lying about.
	for p in [["barrel", Vector3(-1.62, .08, -4.75), .72, .4, .5], ["bucket", Vector3(-2.35, .08, -4.5), .42, 1.1, .32], ["crate", Vector3(2.25, .08, -4.75), .85, .35, .55], ["can", Vector3(1.55, .08, -4.35), .42, -.9, .28],
			["stump", Vector3(-4.25, .02, 3.1), .95, 0, .6], ["basket", Vector3(4.25, .08, 3.2), .62, .5, .4], ["barrel", Vector3(4.3, .08, -3.6), .7, 2, .5]]:
		prop(root, p[0], p[1], p[2], Vector3(0, p[3], 0))
		dark.append([p[1].x, p[1].z, p[4]])
	for a in [[-1.7, -4.7], [-1.52, -4.68], [-1.62, -4.86], [-1.6, -4.72], [-1.75, -4.84]]:
		prop(root, "apple", Vector3(a[0], .68 + (.07 if a[1] == -4.72 else 0.0), a[1]), .16, Vector3(randf(), randf() * TAU, 0))
	var eggs := []
	for i in 5:
		eggs.append(place(Vector3(4.25 + .14 * cos(i * 1.3), .19, 3.2 + .1 * sin(i * 1.3)), Vector3(1.3, i * 1.1, 0), Vector3.ONE * .6))
	add(root, merge(egg_mesh(), eggs), soft(mat("f6e3c8", .4), "4a3626", .2))
	bale(root, Vector3(-4.3, .08, -3.7), .5, .95)
	bale(root, Vector3(-4.25, .08, 4.6), 1.3)
	dark.append_array([[-4.3, -3.7, .75], [-4.25, 4.6, .8]])
	ground(dark)
	lawn(root, 0)
	save_scene(root, "models/garden")


## Where the lawn is dark under things (red), and where it is worn down to the earth (green).
func ground(dark: Array) -> void:
	var worn := noise(FastNoiseLite.TYPE_SIMPLEX, .035, 4)
	var image := Image.create_empty(PIXELS, PIXELS, false, Image.FORMAT_RGB8)
	for y in PIXELS:
		for x in PIXELS:
			var p := AREA.position + Vector2(x + .5, y + .5) / PIXELS * AREA.size
			var light := 1.0
			for d in dark:
				light *= 1 - .62 * exp(-3 * pow(p.distance_to(Vector2(d[0], d[1])) / d[2], 2))
			var edge := maxf(absf(p.x), absf(p.y)) - HALF
			light *= lerpf(.5, 1, smoothstep(-.1, .45, edge))
			var n := worn.get_pixel(x, y).r - .5
			var path := absf(p.x + .12 * sin(p.y * 3)) - .34 if p.y < -3 and p.y > -5 else 9.0 # from the coop to the board
			image.set_pixel(x, y, Color(light, 1 - smoothstep(.0, .45, minf(edge * .8 - .05, path) + n * .9), 0))
	keep("ground", image)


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

	var wood := planked(mat("ffd9a0", .8, "wall"), .8, "paint")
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
	var high := [[], []] # the trees behind: finer leaves, because they are larger
	for b in [[-3.4, .5, -1.7, .75], [-2.75, .35, -1.4, .5], [3.4, .5, -1.7, .75], [2.8, .35, -1.35, .5], [-2.6, .3, 1.5, .5], [-3.2, .4, 1.1, .6], [2.7, .3, 1.5, .5], [3.3, .4, 1.0, .6],
			[-4.2, 3.6, -5.2, 1.7], [-2.2, 4.3, -6, 1.8], [0, 4.0, -5.6, 1.7], [2.2, 4.4, -6, 1.8], [4.2, 3.6, -5.2, 1.7], [-3.2, 6, -7, 1.7], [-.9, 6.4, -7.4, 1.8], [1.5, 6.1, -7, 1.7], [3.7, 6, -7, 1.6]]:
		var into: Array = high if b[3] > 1 else [puffs, tones]
		into[0].append(place(Vector3(b[0], b[1], b[2]), Vector3(0, randf() * TAU, 0), Vector3.ONE * b[3]))
		into[1].append(["4fae3c", "66c246", "3f9c40"].pick_random())
	scatter(root, "crowns", bush(900), soft(foliage(tinted(.7)), "4a5a18"), high[0], high[1], false)
	scatter(root, "leaves", bush(220), soft(foliage(tinted(.7)), "4a5a18"), puffs, tones)
	var ring := []
	var blades := []
	var blooms := []
	for i in 26:
		var a := TAU * i / 26
		ring.append(place(Vector3(cos(a) * 2.6, .05, sin(a) * 2.6 + .1), Vector3(randf() * .2, randf() * TAU, 0), Vector3.ONE * randf_range(.45, .7)))
	while blades.size() < 330:
		var p := Vector3(randf_range(-4.5, 4.5), 0, randf_range(-2.2, 5.5))
		if p.length() > 2.85:
			blades.append(place(p, Vector3(randf_range(-.1, .1), randf() * TAU, randf_range(-.1, .1)), Vector3.ONE * randf_range(.4, .75)))
			if blades.size() % 9 == 0:
				blooms.append(place(p + Vector3(0, .16, 0), Vector3(randf() * .4, 0, 0), Vector3.ONE * randf_range(.7, 1)))
	scatter(root, "stones", blob(func(p: Vector3) -> float: return ell(p, Vector3.ZERO, Vector3(.3, .21, .25)) + .018 * sin(p.x * 13) * cos(p.z * 11), 16),
		textured(tinted(.8), Vector2(2, 1), "rock_n", 1.1, "grain"), ring, ["c4b9a2", "9da3a3", "d6c7a4"])
	scatter(root, "grass", tuft(), soft(foliage(tinted(.9)), "3a5a10"), blades, ["7ccb48", "8ad657"], false)
	scatter(root, "flowers", daisy(), foliage(tinted(.7)), blooms, ["ffffff", "ff8fc0", "ffe25a"], false)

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


## A clump of pointed leaves round a dark heart. Their normals point away from the
## middle, so the whole clump is lit like one soft shape.
func bush(leaves: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var heart := sphere(.8, 12, 6).get_mesh_arrays()
	for i: int in heart[Mesh.ARRAY_INDEX]:
		var p: Vector3 = heart[Mesh.ARRAY_VERTEX][i]
		st.set_color(Color.WHITE * lerpf(.22, .42, p.y / 1.6 + .5))
		st.set_normal(p.normalized())
		st.add_vertex(p)
	for i in leaves:
		var y := 1 - 2 * (i + .5) / leaves
		if y < -.75:
			continue # nobody sees it from below
		var out := Vector3(cos(i * 2.39996) * sqrt(1 - y * y), y, sin(i * 2.39996) * sqrt(1 - y * y))
		var side := out.cross(Vector3(randf() - .5, randf() * .8 - 1.0, randf() - .5) * 1.4).normalized()
		var tip := side.cross(out).normalized() # hangs down a little, like shingles
		if tip.y > .2:
			tip = -tip
		var size := randf_range(.24, .36) * sqrt(200.0 / leaves)
		var deep := randf() # some sit further in and are darker
		var base := out * lerpf(.76, 1.0, deep) - tip * size * .5
		var shade := lerpf(.42, 1.0, y * .5 + .5) * lerpf(.6, 1.1, deep)
		var lift := randf_range(.1, .45) # the free end stands off
		var middle := base + (tip + out * lift) * size * .6
		var points := [base, middle + side * size * .34 + out * .03, base + (tip + out * lift * .5) * size * 1.35, middle - side * size * .34 + out * .03, middle - out * size * .07]
		for k: int in [0, 1, 4, 1, 2, 4, 2, 3, 4, 3, 0, 4]: # folded along the middle
			st.set_color(Color.WHITE * shade * [.6, 1.0, 1.12, .9, .82][k])
			st.set_normal((out + side * [0, .5, 0, -.5, 0][k] + tip * [-.2, 0, .3, 0, 0][k]).normalized())
			st.add_vertex(points[k])
	return st.commit()


## Seven bent blades that spread from one root, dark at the bottom.
func tuft() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 7:
		var a := i * 2.39996
		var way := Vector3(cos(a), 0, sin(a))
		var side := Vector3(-way.z, 0, way.x) * randf_range(.018, .028)
		var tall := randf_range(.2, .36)
		var root := way * randf_range(.0, .07)
		var bend := randf_range(.05, .16)
		var points := [root - side, root + side, root + way * bend * .35 + Vector3.UP * tall * .6 - side * .75, root + way * bend * .35 + Vector3.UP * tall * .6 + side * .75, root + way * bend + Vector3.UP * tall]
		for k: int in [0, 1, 2, 1, 3, 2, 2, 3, 4]:
			st.set_color(Color.WHITE * lerpf(.42, 1.12, points[k].y / tall))
			st.set_normal((Vector3.UP + way * .3).normalized())
			st.add_vertex(points[k])
	return st.commit()


## Nine petals round the middle.
func daisy() -> ArrayMesh:
	var petals := []
	for i in 9:
		var way := Vector3(sin(TAU * i / 9), 0, cos(TAU * i / 9))
		petals.append([way * .018, way, Vector3.UP, .085, .05, .1, randf_range(.92, 1.05)])
	return coat(petals)


## Wider at the root, a little crooked, with two branches into the crown.
func trunk() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.append_from(lathe([Vector2(.42, -.05), Vector2(.27, .12), Vector2(.2, .5), Vector2(.17, 1.0), Vector2(.14, 1.6)], 14), 0, Transform3D())
	for s: int in [-1, 1]:
		st.append_from(cylinder(.05, .1, .9, 8), 0, place(Vector3(s * .3, 1.35, .08), Vector3(.15, 0, -s * .75)))
	return laid(st.commit())


## Texture coordinates round the Y axis, for turned shapes.
func laid(mesh: ArrayMesh) -> ArrayMesh:
	var parts := mesh.surface_get_arrays(0)
	var uv := PackedVector2Array()
	for p: Vector3 in parts[Mesh.ARRAY_VERTEX]:
		uv.append(Vector2(absf(atan2(p.x, p.z)) / PI, -p.y * .6))
	parts[Mesh.ARRAY_TEX_UV] = uv
	parts[Mesh.ARRAY_TANGENT] = null
	var st := SurfaceTool.new()
	st.create_from_arrays(parts)
	st.generate_tangents()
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
	for part in [["grain", tex.grain], ["blades", tex.grass], ["bumps", tex.grass_n], ["ground", tex.ground], ["area", Vector4(AREA.position.x, AREA.position.y, AREA.size.x, AREA.size.y)]]:
		m.set_shader_parameter(part[0], part[1])
	add(root, field, m, Vector3(-off, 0 if off else .1, 0)).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## The coop: painted boards on four legs, with a ramp and straw in the door.
func bake_house(root: Node3D) -> void:
	var h := group(root, "house", Vector3(0, .1, -5.5))
	h.scale = Vector3.ONE * 1.16
	var paint := planked(mat("ffd9a0", .75, "wall"), 1.0, "paint")
	var trim := planked(mat("fff6e6", .7), 1.3, "wood")
	var wood := planked(mat("a8703f", .85), 1.1)
	var dark := mat("2c1810", 1)
	const LOW := .22 # the floor
	for x: int in [-1, 1]:
		for z: int in [-1, 1]:
			add(h, box(.11, 1.26, .11), trim, Vector3(x * .75, .6, z * .5))
	add(h, box(1.62, .07, 1.12), wood, Vector3(0, LOW, 0))
	add(h, box(1.5, .98, 1), paint, Vector3(0, LOW + .49, 0))
	var gable := PrismMesh.new()
	gable.size = Vector3(1.5, .66, 1)
	add(h, gable, paint, Vector3(0, LOW + 1.31, 0))
	for s: int in [-1, 1]:
		add(h, box(1.24, .07, 1.44), shingled(mat("e03a30", .7, "roof")), Vector3(s * .44, LOW + 1.31, .03), Vector3.ONE, Vector3(0, 0, -s * .72))
		add(h, box(1.26, .1, .06), trim, Vector3(s * .455, LOW + 1.27, .76), Vector3.ONE, Vector3(0, 0, -s * .72)) # along the edge of the roof
	add(h, cylinder(.05, .05, 1.5, 10), trim, Vector3(0, LOW + 1.71, .03), Vector3.ONE, Vector3(PI / 2, 0, 0))
	# The door with a round top, its frame, and straw that spills out.
	add(h, box(.52, .4, .02), dark, Vector3(0, LOW + .23, .5))
	add(h, cylinder(.26, .26, .02, 24), dark, Vector3(0, LOW + .43, .5), Vector3.ONE, Vector3(PI / 2, 0, 0))
	for s: int in [-1, 1]:
		add(h, box(.07, .42, .06), trim, Vector3(s * .29, LOW + .23, .52))
	var arch := []
	for i in 7:
		var a := PI * i / 6
		arch.append(place(Vector3(cos(a) * .29, LOW + .43 + sin(a) * .29, .52), Vector3(0, 0, a)))
	add(h, merge(box(.07, .17, .06), arch), trim)
	var wisps := []
	for i in 40:
		wisps.append(place(Vector3(randf_range(-.24, .24), LOW + randf_range(.03, .1), randf_range(.42, .66)), Vector3(randf_range(1, 2.2), randf_range(-1, 1), randf_range(-1, 1))))
	add(h, merge(cylinder(.005, .008, .22, 4), wisps), mat("e2b354", .95))
	# Windows with crossed bars: a round one above, two beside the door.
	var glass := mat("8fd0e6", .12)
	add(h, cylinder(.13, .13, .02, 24), glass, Vector3(0, LOW + 1.2, .5), Vector3.ONE, Vector3(PI / 2, 0, 0))
	add(h, torus(.14, .032, 28, 10), trim, Vector3(0, LOW + 1.2, .51), Vector3.ONE, Vector3(PI / 2, 0, 0))
	var bars := [place(Vector3(0, LOW + 1.2, .515), Vector3.ZERO, Vector3(.13, 1, 1)), place(Vector3(0, LOW + 1.2, .515), Vector3(0, 0, PI / 2), Vector3(.13, 1, 1))]
	for s: int in [-1, 1]:
		var x := s * .53
		add(h, box(.2, .24, .02), glass, Vector3(x, LOW + .57, .5))
		for k: int in [-1, 1]:
			bars.append(place(Vector3(x, LOW + .57 + k * .13, .515), Vector3.ZERO, Vector3(.14, 2, 1)))
			bars.append(place(Vector3(x + k * .11, LOW + .57, .515), Vector3(0, 0, PI / 2), Vector3(.14, 2, 1)))
		bars.append(place(Vector3(x, LOW + .57, .515), Vector3.ZERO, Vector3(.12, 1, 1)))
		bars.append(place(Vector3(x, LOW + .57, .515), Vector3(0, 0, PI / 2), Vector3(.13, 1, 1)))
	add(h, merge(box(2, .02, .035), bars), trim)
	# The ramp.
	add(h, box(.56, .05, 1.0), wood, Vector3(0, LOW / 2 + .01, .98), Vector3.ONE, Vector3(.21, 0, 0))
	var steps := []
	for i in 5:
		steps.append(place(Vector3(0, LOW - .005 - i * .037, .62 + i * .18), Vector3(.21, 0, 0)))
	add(h, merge(box(.56, .035, .045), steps), trim)
	prop(root, "ladder", Vector3(1.32, .1, -5.0), 1.35, Vector3(-.2, .5, 0))

	# A fence on both sides of the house and along the sides of the garden.
	var posts := []
	var rails := []
	for run in [[Vector3(-4.7, 0, -4.7), Vector3(-1.6, 0, -5.4)], [Vector3(4.7, 0, -4.7), Vector3(1.6, 0, -5.4)], [Vector3(-4.75, 0, -4.7), Vector3(-4.85, 0, 1)], [Vector3(4.75, 0, -4.7), Vector3(4.85, 0, 1)]]:
		var along: Vector3 = run[1] - run[0]
		var parts := roundi(along.length() / .8)
		for i in parts + 1:
			posts.append(place(run[0] + along * i / parts + Vector3(0, .4, 0), Vector3(randf_range(-.06, .06), atan2(along.x, along.z), randf_range(-.06, .06))))
		for i in parts:
			for y in [.32, .58]:
				rails.append(place(run[0] + along * (i + .5) / parts + Vector3(0, y, 0), Vector3(randf_range(-.04, .04), atan2(along.x, along.z), 0), Vector3(1, 1, along.length() / parts)))
	add(root, merge(lathe([Vector2(.075, -.38), Vector2(.07, .27), Vector2(.05, .33), Vector2(.0, .35)], 9), posts), planked(mat("a9713f", .9), 1.1))
	add(root, merge(box(.05, .1, 1.06), rails), planked(mat("bd8650", .9), .9))


## Boxes have no useful texture coordinates, so these are laid on from three sides.
func planked(m: StandardMaterial3D, repeat: float, kind := "plank") -> StandardMaterial3D:
	textured(m, Vector2.ONE, kind + "_n", 1, kind)
	m.uv1_scale = Vector3.ONE * repeat
	m.uv1_triplanar = true
	return m


func shingled(m: StandardMaterial3D) -> StandardMaterial3D:
	textured(m, Vector2.ONE, "shingles_n", 1.5, "shingles")
	m.uv1_scale = Vector3.ONE * .55
	m.uv1_triplanar = true
	return m
