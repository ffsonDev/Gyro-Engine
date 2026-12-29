## Per-project build & runtime settings.
##
## Serialized inside the project JSON by [GyroProjectJSON], which clamps and
## validates every field on load, so hand-edited or partially corrupt files
## still produce a usable settings object. Secrets ([member keystore_password],
## [member debug_ks_password]) are stored encrypted on disk but held in clear
## text in memory while the editor runs.
class_name GyroProjectSettings
extends Resource

#region Allowed values (settings UI)

const ORIENTATIONS := ["auto", "portrait", "landscape", "sensor_portrait", "sensor_landscape"]
const ASPECTS := ["keep", "expand", "keep_width", "keep_height", "ignore"]
const FPS_OPTIONS := [0, 30, 60, 120, 144]
const TICK_OPTIONS := [30, 60, 120]

#endregion

#region Identity & build

@export var app_name := ""
## Reverse-domain package id; auto-filled by [method auto_fill] when empty.
@export var package_name := ""
@export var version_code := 1
@export var version_name := "1.0.0"
## Relative asset paths for the launcher icon and the startup splash.
@export var icon_path := ""
@export var splash_path := ""

#endregion

#region Display

## Design resolution: the coordinate space all scene logic works in.
@export var design_width := 480
@export var design_height := 720
## Forced to "canvas_items" on load — the letterbox pipeline supports only it;
## the field is kept for format compatibility.
@export var stretch_mode := "canvas_items"
## How the design rect maps onto other window aspects
## (see GyroEventHost._update_layout).
@export var stretch_aspect := "expand"
## Optional uniform multiplier kept for the display layer.
@export var stretch_scale := 1.0
@export var orientation := "auto"

#endregion

#region Performance & simulation

## 0 means "unthrottled" (engine default frame rate).
@export var fps_target := 60
@export var vsync := true
## Physics ticks per second; bodies integrate at this rate.
@export var physics_ticks := 60
## Initial gravity for newly created physics states; SetGlobalGravity overrides.
@export var default_gravity := 0.0
@export var default_volume := 1.0
## Window clear color; also the default GyroBackground fill.
@export var clear_color := "#000000"

#endregion

#region Android & secrets

@export var permissions: Array[String] = []
@export var build_release_version := false
## Re-encode imported sprites during export (GyroTextureCodec).
@export var compress_textures := true
@export var keystore_path := ""
@export var keystore_alias := ""
## Encrypted at rest by GyroSecrets; clear text only in memory.
@export var keystore_password := ""
## Debug keystore defaults mirror the GyroApkBuilder constants so a fresh
## project can produce a signed debug APK with zero configuration.
@export var debug_ks_path := "res://build/android_debug.p12"
@export var debug_ks_alias := "androiddebugkey"
@export var debug_ks_password := "android"

#endregion

#region Orientation helpers

## Clamped design size; guards against corrupt or hand-edited project files.
func design_size() -> Vector2:
	return Vector2(maxi(64, design_width), maxi(64, design_height))

func is_landscape() -> bool:
	return design_width > design_height

func wants_landscape() -> bool:
	return orientation == "landscape" or orientation == "sensor_landscape"

func wants_portrait() -> bool:
	return orientation == "portrait" or orientation == "sensor_portrait"

func swap_design() -> void:
	var w := design_width
	design_width = design_height
	design_height = w

## Keeps the design rect consistent with the chosen orientation ("auto" never
## swaps); driven by the orientation picker in the settings screen.
func orient_design() -> void:
	if wants_landscape() and design_width < design_height:
		swap_design()
	elif wants_portrait() and design_width > design_height:
		swap_design()

#endregion

#region Defaults

## Fills identity fields for a brand-new project. An existing package name is
## never touched: only the empty value and the old template placeholder
## ("com.example.app") are replaced.
func auto_fill(project_name: String) -> void:
	if app_name == "":
		app_name = project_name
	if package_name == "" or package_name == "com.example.app":
		var clean := project_name.to_lower()
		var sanitized := ""
		for i in clean.length():
			var ch := clean[i]
			if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") or ch == "_":
				sanitized += ch
			elif ch == " " or ch == "-":
				sanitized += "_"
		# Java identifiers must not start with a digit or an underscore.
		while sanitized.length() > 0 and (sanitized[0] >= "0" and sanitized[0] <= "9" or sanitized[0] == "_"):
			sanitized = sanitized.substr(1)
		if sanitized == "":
			sanitized = "app"
		package_name = "com.example." + sanitized

#endregion
