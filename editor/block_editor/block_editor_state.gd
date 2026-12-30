## Session state of the block editor for one open script.
##
## Holds the bound resources (project / script / blueprint / save path) plus
## view-only state that must NOT be persisted: collapse flags, section paths,
## the "last created object" hint and the object-name counter.
##
## View dictionaries are keyed by resource identity, so they naturally reset
## when the script is switched or an undo restore rebuilds the resources.
class_name BlockEditorState
extends RefCounted

var blueprint: GyroEventBlueprint
var project: GyroProject
var current_script: GyroScript
var save_path: String
## rule -> collapsed flag.
var rule_collapsed: Dictionary = {}
## action/condition -> collapsed flag.
var block_collapsed: Dictionary = {}
## resource -> {section path: open flag}, including the "__all__" master toggle.
var block_sections: Dictionary = {}
## Default value for `node` fields of newly inserted blocks.
var last_object_name: String = ""
## Auto-increment suffix source for generated object names.
var object_counter: int = 0
## `$param.*` names available while editing a custom block body.
var custom_param_names: Array = []
## Edit lock: reverts (via _undo_before_edit) run with it down so their own
## mutation handlers do not re-apply the change while it is being undone.
var allow_edits := true
var _merged_cache: GyroEventBlueprint
var _merged_dirty: bool = true
## rule -> content signature, consumed by BlockEditorRebuild.rebuild_diff().
var _rule_sigs: Dictionary = {}

func _init() -> void:
	blueprint = GyroEventBlueprint.new()

## Resets view state only. The bound resources are assigned by
## [method GyroBlockEditor.open_script] before this call and must survive it.
func clear() -> void:
	rule_collapsed.clear()
	block_collapsed.clear()
	block_sections.clear()
	custom_param_names.clear()
	last_object_name = ""
	object_counter = 0
	_merged_cache = null
	_merged_dirty = true
	_rule_sigs.clear()

## Invalidates both the local merge cache and the project-level one, so the
## runtime and the expression editor see the same variable set.
func mark_dirty() -> void:
	_merged_dirty = true
	if project != null:
		project.mark_merged_dirty()

## Whole-project merge (all enabled scripts). Used for variable lists and
## cross-script checks; cached because the expression editor asks often.
func merged_blueprint() -> GyroEventBlueprint:
	if project == null:
		return blueprint
	if _merged_dirty or _merged_cache == null:
		_merged_cache = project.merge_blueprints()
		_merged_dirty = false
	return _merged_cache
