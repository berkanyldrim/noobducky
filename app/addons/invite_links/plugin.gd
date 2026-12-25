@tool
extends EditorPlugin

var _export := Links.new()


func _enter_tree() -> void:
	add_export_plugin(_export)


func _exit_tree() -> void:
	remove_export_plugin(_export)


## Writes into the Android manifest which links open the app: noobducky://j/CODE,
## and the server's https links once noobducky/server_url is set.
class Links extends EditorExportPlugin:
	func _get_name() -> String:
		return "InviteLinks"

	func _supports_platform(platform: EditorExportPlatform) -> bool:
		return platform is EditorExportPlatformAndroid

	func _get_android_manifest_activity_element_contents(_platform: EditorExportPlatform, _debug: bool) -> String:
		var filters := _filter("", '<data android:scheme="noobducky" android:host="j" />')
		var url: String = ProjectSettings.get_setting("noobducky/server_url", "")
		if url.begins_with("https://"):
			filters += _filter(' android:autoVerify="true"', '<data android:scheme="https" android:host="%s" android:pathPrefix="/j/" />' % url.trim_prefix("https://").get_slice("/", 0).get_slice(":", 0).xml_escape(true))
		return filters

	func _filter(more: String, data: String) -> String:
		return """
<intent-filter%s>
	<action android:name="android.intent.action.VIEW" />
	<category android:name="android.intent.category.DEFAULT" />
	<category android:name="android.intent.category.BROWSABLE" />
	%s
</intent-filter>
""" % [more, data]
