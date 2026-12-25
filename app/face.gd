class_name Face
extends Panel
## A round picture of a duck in its own clothes, for the panels.


@export var yaw := .3
@export var across := 42 ## its size


func _ready() -> void:
	custom_minimum_size = Vector2(across, across)
	if across > 42:
		var disc: StyleBoxFlat = get_theme_stylebox("panel").duplicate()
		disc.bg_color = Color("0f5a63") # stands out on both halves of the VS screen
		disc.set_corner_radius_all(across / 2)
		add_theme_stylebox_override("panel", disc)
		$View.size = Vector2i.ONE * 512


func draw_duck(loadout: Dictionary) -> void:
	var view: SubViewport = $View
	for old in view.find_children("*", "Duck", false, false):
		old.free()
	var duck := Duck.new()
	view.add_child(duck)
	duck.wear(loadout)
	duck.rotation.y = yaw
	duck.facing = yaw
	await get_tree().process_frame # the pose is set
	view.render_target_update_mode = SubViewport.UPDATE_ONCE # a still: free after the first frame
	$Picture.texture = view.get_texture()
