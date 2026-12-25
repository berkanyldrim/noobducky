class_name Look
## The game's themes: colours, fonts and shapes of the screens and of the pond.
## A theme is one entry here, its line in cosmetics.json and its home screen at
## res://cosmetics/theme/<id>.tscn. docs/DESIGN.md lists what a home screen contains.

const WEIGHT := 2003265652 ## the "wght" tag of a variable font

## Boxes are [fill, corners (one, or four from the top left), border, border colour, shadow colour, shadow size, shadow offset].
const THEMES := {
	"sun": {
		"fonts": [["Baloo2", 700], ["Baloo2", 800]], "trim": -4, ## Baloo's lines are much taller than its letters
		"ink": "0e3f5c", "on_go": "0e3f5c", "on_dark": "ffffff", "title": ["ffffff", "0e3f5c"], "count": ["ffffff", "d4372a"],
		"swatch": ["8fd6f2", "ffce2e", "ffffff", "0e3f5c"],
		"boxes": {
			"Card": ["ffffff", 22, 3, "0e3f5c", "0e3f5c", 1, 5], "Scores": ["ffffff", 22, 3, "0e3f5c", "0e3f5c", 1, 5],
			"Sheet": ["ffffff", 26, 3, "0e3f5c", "0e3f5c", 1, 5], "Paper": ["ffffff", 20, 3, "0e3f5c", "0e3f5c", 1, 5],
			"Go": ["ffce2e", 22, 3, "0e3f5c", "0e3f5c", 1, 5], "Seat": ["ffffff00", 16], "SeatOn": ["ffce2e", 16],
			"Dark": ["0e3f5c", 18], "Tab": ["ffffff", 14], "Note": ["0e3f5cf2", 16], "Chip": ["e0f2fa", 14], "ChipOn": ["ffce2e", 14],
			"Field": ["e0f2fa", 14], "Track": ["cfe6f1", 5], "Ring": ["0e3f5c", 999], "Disc": ["8fd6f2", 999],
		},
		"sky": "79c3e6", "fog": "a9d6a4", "low": Vector3(.13, .41, .06), "high": Vector3(.165, .47, .07),
		"near": Vector3(.36, .82, .82), "deep": Vector3(.07, .58, .76), "vein": Vector3(.70, .92, .95), "dark": Vector3(.03, .5, .72),
		"leaves": ["8fdc4e", "5cc24a", "b4e85c"], "stones": ["cfc8b8", "bdbab2", "d8cdb4"], "flowers": ["ffffff", "ffd84a", "ff8fa8"], "grass": ["9be15a", "8fdc4e"],
		"wall": "fff0c9", "roof": "ff5a45", "reed": "58a83c", "sun": Color(1, .95, .84), "light": .33, "ambient": .15, "beams": ["fff0b8", .15], "lily": Color.WHITE,
	},
	"night": {
		"fonts": [["Fredoka600", 600], ["Fredoka700", 700]], "trim": 0,
		"ink": "edeaff", "on_go": "120f38", "on_dark": "edeaff", "title": ["edeaff", "1d1a52"], "count": ["ffb347", "120f38"],
		"swatch": ["1d1a52", "ffb347", "2b2870", "ffb3e6"],
		"boxes": {
			"Card": ["2b2870", 24], "Scores": ["120f38d9", 28], "Sheet": ["211e5c", 28], "Paper": ["2b2870", 24],
			"Go": ["ffb347", 26, 0, "", "ffb34759", 10, 0], "Seat": ["2b2870e6", 24], "SeatOn": ["ffb347", 24, 0, "", "ffb34759", 10, 0],
			"Dark": ["120f38", 20], "Tab": ["413d9a", 16], "Note": ["120f38f2", 16], "Chip": ["3a3788", 18], "ChipOn": ["ffb347", 18],
			"Field": ["15123f", 16], "Track": ["15123f", 5], "Ring": ["ffb347", 999, 0, "", "ffb34759", 8, 0], "Disc": ["413d9a", 999],
		},
		"sky": "1d1a52", "fog": "2b2a70", "low": Vector3(.03, .10, .13), "high": Vector3(.04, .14, .17),
		"near": Vector3(.36, .52, .74), "deep": Vector3(.20, .27, .50), "vein": Vector3(.66, .72, .95), "dark": Vector3(.13, .16, .36),
		"leaves": ["2f5f86", "274b7a", "3b7390"], "stones": ["8f92c8"], "flowers": ["ffc6f0", "c7b6ff", "ffffff"], "grass": ["2f7a78", "2f5f86"],
		"wall": "d9a87a", "roof": "b8456b", "reed": "286536", "sun": Color(.62, .68, 1), "light": .3, "ambient": .1, "beams": ["8fa8ff", .13], "lily": Color(.34, .62, .78),
		"extra": "res://models/lanterns.tscn",
	},
	"lotus": {
		"fonts": [["Grandstander", 700], ["Grandstander", 800]], "trim": 0,
		"ink": "1c5e54", "on_go": "ffffff", "on_dark": "ffffff", "title": ["b93267", "fffbfc"], "count": ["b93267", "fffbfc"],
		"swatch": ["ffd9e6", "b93267", "c9f2e4", "ffe08a"],
		"boxes": {
			"Card": ["fffbfc", [28, 28, 28, 8], 0, "", "8c285533", 8, 4], "Scores": ["ffe6eeeb", [32, 32, 32, 12]], "Sheet": ["fffbfc", [34, 34, 34, 10], 0, "", "8c285533", 8, 4],
			"Paper": ["fffbfc", [26, 26, 8, 26], 0, "", "8c285533", 8, 4], "Go": ["b93267", [28, 28, 28, 8], 0, "", "8c285533", 8, 4],
			"Seat": ["fffbfc", [28, 28, 28, 8]], "SeatOn": ["b93267", [28, 28, 8, 28]],
			"Dark": ["1c5e54", [24, 24, 24, 8]], "Tab": ["fffbfc", [18, 18, 18, 6]], "Note": ["1c5e54f2", [20, 20, 20, 6]], "Chip": ["c9f2e4", [18, 18, 18, 6]], "ChipOn": ["b93267", [18, 18, 6, 18]],
			"Field": ["ffe6ee", [18, 18, 18, 6]], "Track": ["f3cfdc", 5], "Ring": ["fffbfc", 999], "Disc": ["c9f2e4", 999],
		},
		"sky": "f3c3d4", "fog": "eec6d3", "low": Vector3(.36, .62, .33), "high": Vector3(.45, .70, .40),
		"near": Vector3(.60, .86, .79), "deep": Vector3(.27, .68, .65), "vein": Vector3(.84, .95, .91), "dark": Vector3(.20, .62, .62),
		"leaves": ["ff8db5", "f76f9f", "ffb0ca"], "stones": ["e2cdd2", "d5c4cc", "e8d8d2"], "flowers": ["ffffff", "ff9cbf", "fff1a8"], "grass": ["a8dca0", "bfe8b4"],
		"wall": "fffaf2", "roof": "c94f7c", "reed": "58a83c", "sun": Color(1, .93, .90), "light": .32, "ambient": .15, "beams": ["ffd9b8", .12], "lily": Color(.95, 1, 1),
	},
}

static var current := ""
static var _fonts := {} ## by theme; kept, because texts measured with one still ask it while the theme changes


static func of(loadout: Dictionary) -> String:
	var id: String = loadout.get("theme", "")
	return id if THEMES.has(id) else Duck.catalog()["default"].theme


static func home() -> PackedScene:
	return load("res://cosmetics/theme/%s.tscn" % current)


## Recolours the project's theme in place, so that every screen follows at once.
static func paint(id: String) -> void:
	current = id
	var t: Dictionary = THEMES[id]
	var ui := ThemeDB.get_project_theme()
	ui.set_block_signals(true) # each change would redraw every screen: a second of freeze
	for kind: String in t.boxes:
		_shape(ui.get_stylebox("box", kind), t.boxes[kind])
	if not _fonts.has(id):
		_fonts[id] = t.fonts.map(func(f: Array) -> FontVariation:
			var font := FontVariation.new()
			font.base_font = load("res://fonts/%s.ttf" % f[0])
			font.variation_opentype = {WEIGHT: f[1]}
			font.spacing_top = t.trim
			font.spacing_bottom = t.trim
			return font)
	ui.default_font = _fonts[id][0]
	ui.set_font("font", "Heavy", _fonts[id][1])
	for kind in ["Label", "Button", "Paper", "Plain", "Chip", "Tab", "Nav", "LineEdit", "Note"]:
		var on_go: bool = kind == "Button"
		var ink := Color(t.on_go if on_go else t.on_dark if kind in ["Tab", "Nav", "Note"] else t.ink)
		for state in ["font_color", "font_hover_color", "font_focus_color", "icon_normal_color", "icon_hover_color", "icon_focus_color", "caret_color"]:
			ui.set_color(state, kind, ink)
		var down := Color(t.ink if kind == "Tab" else t.swatch[1] if kind == "Nav" else t.on_go if kind == "Chip" else ink)
		for state in ["font_pressed_color", "font_hover_pressed_color", "icon_pressed_color", "icon_hover_pressed_color"]:
			ui.set_color(state, kind, down)
		for state in ["font_disabled_color", "font_placeholder_color"]:
			ui.set_color(state, kind, Color(ink, .65))
	for kind in ["Title", "Count"]:
		ui.set_color("font_color", kind, Color(t[kind.to_lower()][0]))
		ui.set_color("font_outline_color", kind, Color(t[kind.to_lower()][1]))
	ui.set_block_signals(false)
	ui.emit_changed()


static func _shape(box: StyleBoxFlat, spec: Array) -> void:
	box.bg_color = Color(spec[0])
	var corners: Array = spec[1] if spec[1] is Array else [spec[1], spec[1], spec[1], spec[1]]
	for i in 4:
		box.set_corner_radius(i, corners[i])
	box.set_border_width_all(spec[2] if spec.size() > 2 else 0)
	if box.border_width_top:
		box.border_color = Color(spec[3])
	box.shadow_size = spec[5] if spec.size() > 4 else 0
	if box.shadow_size:
		box.shadow_color = Color(spec[4])
		box.shadow_offset = Vector2(0, spec[6])


static func ink(on := false) -> Color:
	return Color(THEMES[current].on_go if on else THEMES[current].ink)


## Lights up a seat or a row of the ranking, with the text that is readable on it.
static func light_up(panel: PanelContainer, on: bool) -> void:
	panel.theme_type_variation = "SeatOn" if on else "Seat"
	for l: Label in panel.find_children("*", "Label", true, false):
		l.add_theme_color_override("font_color", ink(on))


## Gives the pond and its garden the colours of the current theme.
static func dress(world: Node3D) -> void:
	var t: Dictionary = THEMES[current]
	var water: ShaderMaterial = world.get_node("Pond/Water").material_override
	for c in ["near", "deep", "vein", "dark"]:
		water.set_shader_parameter(c + "_color", t[c])
	water.set_shader_parameter("sky_color", Color(t.sky))
	world.get_node("Pond").tint(t.lily)
	var shafts: ShaderMaterial = world.get_node("Shafts").mesh.surface_get_material(0)
	shafts.set_shader_parameter("color", Color(t.beams[0]))
	shafts.set_shader_parameter("strength", t.beams[1])
	var garden := world.get_node("Garden")
	for c in ["leaves", "stones", "flowers", "grass"]:
		var many: MultiMesh = garden.get_node(c).multimesh
		for i in many.instance_count:
			many.set_instance_color(i, Color(t[c][i % t[c].size()]))
		if c in ["leaves", "grass"]: # light shines through them in their own colour
			many.mesh.surface_get_material(0).backlight = Color(t[c][0]).darkened(.75)
	for m: MeshInstance3D in garden.find_children("*", "MeshInstance3D", true, false):
		var paint_: Material = m.mesh.surface_get_material(0)
		if paint_ is ShaderMaterial:
			paint_.set_shader_parameter("low_color", t.low)
			paint_.set_shader_parameter("high_color", t.high)
		elif paint_.resource_name in ["wall", "roof", "reed"]:
			paint_.albedo_color = Color(t[paint_.resource_name])
	var air: Environment = world.get_node("Air").environment
	air.background_color = Color(t.sky)
	air.fog_light_color = Color(t.fog)
	air.ambient_light_energy = t.ambient
	air.sky.sky_material.ground_bottom_color = Color(t.sky) # what shows past the edge of the grass
	air.sky.sky_material.ground_horizon_color = Color(t.sky)
	var sun: DirectionalLight3D = world.get_node("Sun")
	sun.light_color = t.sun
	sun.light_energy = t.light
	var extra := world.get_node("Extra")
	for old in extra.get_children():
		old.free()
	if t.has("extra"):
		extra.add_child(load(t.extra).instantiate())


# ---- backgrounds of the VS screen ----

## An unknown one, from a newer app, becomes the default.
static func versus(loadout: Dictionary) -> Dictionary:
	for id in [loadout.get("versus", ""), Duck.catalog()["default"].versus]:
		for item in Duck.catalog().items:
			if item.slot == "versus" and item.id == id:
				return item
	return {}


## Shows the background on a rectangle, which must call `flow` to keep it moving.
static func backdrop(rect: ColorRect, item: Dictionary, rival := false) -> void:
	var m := ShaderMaterial.new()
	m.shader = load("res://cosmetics/versus/%s.gdshader" % item.id)
	m.set_shader_parameter("rival", float(rival))
	m.set_shader_parameter("time", 3.0)
	rect.material = m
	var fit := func() -> void: m.set_shader_parameter("ratio", rect.size.x / maxf(1, rect.size.y))
	for old in rect.resized.get_connections():
		rect.resized.disconnect(old.callable)
	rect.resized.connect(fit)
	fit.call()


static func flow(rect: ColorRect, time: float) -> void:
	rect.material.set_shader_parameter("time", time)
