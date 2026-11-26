
@tool
extends EditorExportPlugin

const GradleSetup = preload(
    "res://addons/cas_ai/export/android/gradle_setup.gd"
)

func _get_name() -> String:
	return "CAS.AI Android"


func _supports_platform(
	platform: EditorExportPlatform
) -> bool:
	return platform is EditorExportPlatformAndroid


func _get_android_libraries(
	_platform: EditorExportPlatform,
	debug: bool
) -> PackedStringArray:
	var path := (
        "cas_ai/bin/android/debug/CASGodot-debug.aar"
		if debug
		else "cas_ai/bin/android/release/CASGodot-release.aar"
	)

	if not FileAccess.file_exists("res://addons/" + path):
		push_error("[CAS.AI] Missing Android AAR: " + path)
		return PackedStringArray()

	return PackedStringArray([path])


func _export_begin(
	_features: PackedStringArray,
	_is_debug: bool,
	_path: String,
	_flags: int
) -> void:
	if not get_export_platform() is EditorExportPlatformAndroid:
		return

	var error := GradleSetup.verify()

	if not error.is_empty():
		push_error("[CAS.AI] Android: " + error)
		return

	print("[CAS.AI] Android Gradle configuration verified")
	
	
func _get_android_dependencies_maven_repos(
	_platform: EditorExportPlatform,
	_debug: bool
) -> PackedStringArray:
	return PackedStringArray([
		"https://dl-maven-android.mintegral.com/repository/mbridge_android_sdk_oversea",
		"https://artifact.bytedance.com/repository/pangle",
		"https://ysonetwork.s3.eu-west-3.amazonaws.com/sdk/android",
		"https://cboost.jfrog.io/artifactory/chartboost-ads/",
		"https://maven.ogury.co",
		"https://s3.amazonaws.com/smaato-sdk-releases/",
		"https://verve.jfrog.io/artifactory/verve-gradle-release",
        "https://aa-sdk.s3-eu-west-1.amazonaws.com/android_repo/"
	])
