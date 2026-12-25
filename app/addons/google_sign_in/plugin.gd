@tool
extends EditorPlugin

var _export := Source.new()


func _enter_tree() -> void:
	add_export_plugin(_export)


func _exit_tree() -> void:
	remove_export_plugin(_export)


## android/build is made from Godot's template and not in the repo, so the source goes in at every export.
class Source extends EditorExportPlugin:
	const INTO := "res://android/build/src/main/java/com/berkanyldrim/noobducky"

	func _get_name() -> String:
		return "GoogleSignIn"

	func _supports_platform(platform: EditorExportPlatform) -> bool:
		return platform is EditorExportPlatformAndroid

	func _export_begin(features: PackedStringArray, _debug: bool, _path: String, _flags: int) -> void:
		if features.has("android"):
			DirAccess.make_dir_recursive_absolute(INTO)
			if DirAccess.copy_absolute("res://addons/google_sign_in/GoogleSignIn.java", INTO + "/GoogleSignIn.java") != OK:
				push_error("GoogleSignIn.java could not be copied into the Android build")

	func _get_android_dependencies(_platform: EditorExportPlatform, _debug: bool) -> PackedStringArray:
		return ["androidx.credentials:credentials:1.6.0", "androidx.credentials:credentials-play-services-auth:1.6.0", "com.google.android.libraries.identity.googleid:googleid:1.2.1"]
