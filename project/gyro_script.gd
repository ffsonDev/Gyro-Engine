## One script inside a project: the unit the block editor opens and saves.
##
## Identity is `folder + script_name` (uniqueness is enforced per folder by the
## files dock). A script holds two alternative representations of its logic:
## the visual [member blueprint] and the raw [member code] text — keeping both
## means switching modes never destroys the other one.
##
## [member disabled] excludes the script from [method GyroProject.merge_blueprints];
## the canvas fields are editor-only view state, persisted so the framing
## survives closing the project and running a test.
class_name GyroScript
extends Resource

@export var script_name := "Main"
## Display folder path; "" means project root.
@export var folder := ""
## Visual logic. May be null on a freshly created resource — the loader and
## [method GyroBlockEditor.open_script] guarantee it before use.
@export var blueprint: GyroEventBlueprint
## Source text for code scripts ([member is_code]).
@export var code: String = ""
@export var is_code := false
## FIXME: merge_blueprints() only checks `disabled`, so a code script still
## contributes its (usually empty) visual blueprint to the runtime.
@export var disabled := false
## Editor canvas camera, stored per script.
@export var canvas_pan := Vector2.ZERO
@export var canvas_zoom := 1.0
