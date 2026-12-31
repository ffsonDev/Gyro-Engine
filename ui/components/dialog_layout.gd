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
## Breathing room between the panel and the soft keyboard.
const KEYBOARD_GAP := 8.0

#region Metrics

## Requested width clamped to the screen; never below the usable minimum.
static func width(base: float) -> float:
	return clampf(base, MIN_WIDTH, maxf(MIN_WIDTH, GyroUI.viewport_size.x - MARGIN * 2.0))

static func top() -> float:
	return GyroUI.sz(int(TOP_LANDSCAPE if GyroUI.viewport_size.x > GyroUI.viewport_size.y else TOP_PORTRAIT))

## Vertical budget for scrollable content; [param reserve] accounts for the
## dialog's own chrome (title, buttons, paddings). With [param kb] > 0 the
## keyboard strip and its gap are subtracted as well.
static func available_height(reserve := 0.0, kb := 0.0) -> float:
	if kb > 0.0:
		return maxf(96.0, GyroUI.viewport_size.y - top() - KEYBOARD_GAP - kb - reserve)
	return maxf(96.0, GyroUI.viewport_size.y - top() - MARGIN - reserve)

## Soft-keyboard height in viewport units. DisplayServer reports physical
## pixels; content_scale may shrink the viewport, so raw px would over-reserve.
static func keyboard_height() -> float:
	if not DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		return 0.0
	var px := float(DisplayServer.virtual_keyboard_get_height())
	if px <= 0.0:
		return 0.0
	var loop := Engine.get_main_loop()
	if not (loop is SceneTree):
		return px
	var win := (loop as SceneTree).root
	var vp := win.get_visible_rect().size
	if win.size.y <= 0 or vp.y <= 0.0:
		return px
	return px * (vp.y / float(win.size.y))

## centre the panel in the free space above the keyboard. When the
## content cannot fit there, fall back to TOP so subclasses can clamp their
## scroll areas via available_height(reserve, kb).
static func place_above_keyboard(panel: Control, base_width: float, kb: float, max_width := 0.0) -> void:
	if panel == null:
		return
	if kb <= 0.0:
		place(panel, base_width, Placement.CENTER, max_width)
		return
	var free_h := GyroUI.viewport_size.y - kb - KEYBOARD_GAP
	if panel.get_combined_minimum_size().y > free_h - MARGIN:
		place(panel, base_width, Placement.TOP, max_width)
		return
	var w := width(base_width)
	if max_width > 0.0:
		w = minf(w, maxf(MIN_WIDTH, max_width))
	panel.custom_minimum_size.x = w
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 0.5
	panel.anchor_bottom = 0.5
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	# Centre of the free zone = screen centre shifted up by half the strip.
	var shift := -(kb + KEYBOARD_GAP) * 0.5
	panel.offset_left = -w * 0.5
	panel.offset_right = w * 0.5
	panel.offset_top = shift
	panel.offset_bottom = shift
	panel.pivot_offset = pivot(panel)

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
static func place(panel: Control, base_width: float, placement := Placement.TOP, max_width := 0.0) -> void:
	if panel == null:
		return
	var w := width(base_width)
	if max_width > 0.0:
		w = minf(w, maxf(MIN_WIDTH, max_width))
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
