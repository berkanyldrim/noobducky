class_name Face
extends Panel
## A round picture of a duck in its own clothes, for the panels.


@export var yaw := .3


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
