## Root document of a Gyro project.
##
## Owns everything the editor persists: visual scripts, scene node trees,
## assets, folder registries, custom blocks/packs and build settings.
## Serialization lives in [GyroProjectJSON]; this class only holds data plus
## the derived "merged blueprint" view used at runtime.
##
## Folders are plain path strings, not objects: scripts/assets reference them
## by path, so a folder rename must rewrite every member (see the files dock).
class_name GyroProject
extends Resource

## Bumped whenever the on-disk shape changes; readers use it to migrate.
const FORMAT_VERSION := 3

@export var format_version := 3
@export var last_modified := 0.0
@export var scripts: Array[GyroScript] = []
## Display folder paths shared by scripts and assets.
@export var folders: Array[String] = []
@export var assets: Array[GyroAsset] = []
@export var settings: GyroProjectSettings
## Legacy single blueprint from before the script split; not serialized any
## more — migration folds it into [member scripts].
@export var blueprint: GyroEventBlueprint
## Asset folders stored as "kind/display/path" (see GyroFilesDock.store_folder).
@export var asset_folders: Array[String] = []
## GyroCustomBlock resources.
@export var custom_blocks: Array = []
## GyroCustomPack resources.
@export var custom_packs: Array = []
@export var scenes: Array[GyroScene] = []
## id of the scene launched on play; empty means "first scene".
@export var main_scene := ""

var _merged_cache: GyroEventBlueprint
var _merged_dirty := true

#region Merged runtime view

## Any edit that can affect the merged view must call this (scripts toggled,
## rules changed, variables renamed, ...).
func mark_merged_dirty() -> void:
	_merged_dirty = true

## Combines all enabled scripts into one blueprint for the runtime.
## Merge rules:
## - variables / variable_types / tables: last script wins on name collisions;
## - rules: appended in script order (execution order follows that order);
## - timers: first registration of a name wins, later duplicates are ignored.
## Note: rules are shared references, not copies — the runtime copies scalar
## storage in setup(), but rule resources still belong to the project.
func merge_blueprints() -> GyroEventBlueprint:
	if not _merged_dirty and _merged_cache != null:
		return _merged_cache
	var merged := GyroEventBlueprint.new()
	for s_value in scripts:
		var s := s_value as GyroScript
		if s == null or s.blueprint == null or s.disabled:
			continue
		for key in s.blueprint.variables.keys():
			merged.variables[key] = s.blueprint.variables[key]
		for key in s.blueprint.variable_types.keys():
			merged.variable_types[key] = s.blueprint.variable_types[key]
		for key in s.blueprint.tables.keys():
			merged.tables[key] = s.blueprint.tables[key]
		for rule in s.blueprint.rules:
			merged.rules.append(rule)
		for t_value in s.blueprint.timers:
			var t := t_value as GyroTimerConfig
			if t == null:
				continue
			var exists := false
			for mt_value in merged.timers:
				if (mt_value as GyroTimerConfig).timer_name == t.timer_name:
					exists = true
					break
			if not exists:
				merged.timers.append(t)
	_merged_cache = merged
	_merged_dirty = false
	return merged

#endregion

#region Migration & timestamps

## Returns true when at least one script was upgraded (caller should save).
func migrate_event_names() -> bool:
	var changed := false
	for s in scripts:
		if s != null and s.blueprint != null and s.blueprint.migrate_event_names():
			changed = true
	return changed

func mark_modified() -> void:
	last_modified = Time.get_unix_time_from_system()

#endregion

#region Scenes

## Falls back to the first scene when [member main_scene] is empty or stale
## (e.g. the referenced scene was deleted).
func get_main_scene() -> GyroScene:
	if scenes.is_empty():
		return null
	if main_scene != "":
		for s in scenes:
			if s != null and s.id == main_scene:
				return s
	return scenes[0]

## Guarantees a project always has at least one scene; used by the loader and
## by migration of pre-scene projects.
func ensure_scene() -> GyroScene:
	var existing := get_main_scene()
	if existing != null:
		return existing
	var scene := GyroScene.new()
	scene.id = "main"
	scene.scene_name = "Main"
	scene.root.node_name = "Main"
	scenes.append(scene)
	main_scene = scene.id
	return scene

#endregion
