## Placement math shared by every dialog and popup.
##
## Dialogs are positioned with anchors + offsets (not containers), so they can
## sit anywhere over the app regardless of the parent's layout. All screen
## metrics come from [GyroUI], which means placement follows the UI scale.
##
## TOP is the default for service dialogs: it leaves room for the editor
## topbar / play strip. CENTER is used by pickers, BOTTOM by sheets.
class_name DialogLayout
extends RefCounted

enum Placement { TOP, CENTER, BOTTOM }

## Reserved space above a TOP-placed dialog, per orientation.
const TOP_PORTRAIT := 52.0
const TOP_LANDSCAPE := 88.0
const MARGIN := 12.0
const MIN_WIDTH := 240.0

#region Metrics

## Requested width clamped to the screen; never below the usable minimum.
static func width(base: float) -> float:
	return clampf(base, MIN_WIDTH, maxf(MIN_WIDTH, GyroUI.viewport_size.x - MARGIN * 2.0))

static func top() -> float:
	return GyroUI.sz(int(TOP_LANDSCAPE if GyroUI.viewport_size.x > GyroUI.viewport_size.y else TOP_PORTRAIT))

## Vertical budget for scrollable content; [param reserve] accounts for the
## dialog's own chrome (title, buttons, paddings).
static func available_height(reserve := 0.0) -> float:
	return maxf(96.0, GyroUI.viewport_size.y - top() - MARGIN - reserve)

## Top-center pivot: scale animations grow downward instead of from the middle.
## Uses the larger of minimum/current width because size may still be 0 on the
## first layout pass — call relayout() again after content changes.
static func pivot(panel: Control) -> Vector2:
	if panel == null:
		return Vector2.ZERO
	return Vector2(maxf(panel.custom_minimum_size.x, panel.size.x) * 0.5, 0.0)

#endregion

#region Placement

## Applies width, anchors and offsets for the requested placement.
## Note: size_flags only matter when the panel lives inside a container; for
## the usual full-rect parent they are inert but kept for consistency.
static func place(panel: Control, base_width: float, placement := Placement.TOP) -> void:
	if panel == null:
		return
	var w := width(base_width)
	panel.custom_minimum_size.x = w
	panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	match placement:
		Placement.CENTER:
			center(panel)
		Placement.BOTTOM:
			# Grow upward from the bottom edge.
			panel.anchor_left = 0.5
			panel.anchor_right = 0.5
			panel.anchor_top = 1.0
			panel.anchor_bottom = 1.0
			panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
			panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
			panel.offset_left = -w * 0.5
			panel.offset_right = w * 0.5
			panel.offset_top = -MARGIN
			panel.offset_bottom = -MARGIN
			panel.size_flags_vertical = Control.SIZE_SHRINK_END
		_:
			# Grow downward from the reserved top line.
			panel.anchor_left = 0.5
			panel.anchor_right = 0.5
			panel.anchor_top = 0.0
			panel.anchor_bottom = 0.0
			panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
			panel.grow_vertical = Control.GROW_DIRECTION_END
			panel.offset_left = -w * 0.5
			panel.offset_right = w * 0.5
			panel.offset_top = top()
			panel.offset_bottom = top()
			panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	panel.pivot_offset = pivot(panel)

## Zero offsets + both-way growth: the panel centres on its own minimum size.
static func center(panel: Control) -> void:
	if panel == null:
		return
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = 0.0
	panel.offset_top = 0.0
	panel.offset_right = 0.0
	panel.offset_bottom = 0.0
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	panel.pivot_offset = pivot(panel)

#endregion
