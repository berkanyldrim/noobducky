class_name Face
extends Panel
## A round picture of a chicken in its own clothes, for the panels.


@export var yaw := .3
@export var across := 42 ## its size


func _ready() -> void:
	custom_minimum_size = Vector2(across, across)
	if across > 60:
		$View.size = Vector2i.ONE * 512
		$Disc.offset_left = 5
		$Disc.offset_top = 5
		$Disc.offset_right = -5
		$Disc.offset_bottom = -5


func draw_chicken(loadout: Dictionary) -> void:
	var view: SubViewport = $View
	for old in view.find_children("*", "Chicken", false, false):
		old.free()
	var chicken := Chicken.new()
	view.add_child(chicken)
	chicken.wear(loadout)
	chicken.rotation.y = yaw
	chicken.facing = yaw
	await get_tree().process_frame # the pose is set
	view.render_target_update_mode = SubViewport.UPDATE_ONCE # a still: free after the first frame
	$Disc/Picture.texture = view.get_texture()
