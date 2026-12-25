extends SubViewport
## What the water reflects: the ducks and the garden (layer 2), seen from a
## camera under the water. Small, and drawn every other frame, to stay cheap.

const PART := .8 ## of the size of the screen in the units of the layout, 390 across

@onready var _eye: Camera3D = $Eye
@onready var _water: ShaderMaterial = $"../Water".material_override


func _ready() -> void:
	_water.set_shader_parameter("mirror", get_texture())
	get_parent().get_viewport().size_changed.connect(_fit)
	_fit()
	use(true)


func _fit() -> void:
	size = Vector2i(get_parent().get_viewport().get_visible_rect().size * PART).max(Vector2i.ONE * 2)


## Off, the water shows the colour of the sky instead.
func use(on: bool) -> void:
	set_process(on)
	render_target_update_mode = UPDATE_DISABLED
	_water.set_shader_parameter("mirrored", on)


func _process(_dt: float) -> void:
	if Engine.get_process_frames() % 2:
		return
	var c := get_parent().get_viewport().get_camera_3d()
	if not c:
		return
	var b := c.global_basis
	# Upside down as well as mirrored, so that it is a picture a camera can take; the shader turns it back.
	_eye.global_transform = Transform3D(Basis(b.x * Vector3(1, -1, 1), b.y * Vector3(-1, 1, -1), b.z * Vector3(1, -1, 1)), c.global_position * Vector3(1, -1, 1))
	_eye.fov = c.fov
	render_target_update_mode = UPDATE_ONCE
