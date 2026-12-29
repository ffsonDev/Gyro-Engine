## Snapshot-based undo/redo for the block editor.
##
## The manager never knows the data model: [method setup] receives a capture
## callable (state -> Dictionary) and an apply callable (Dictionary -> state).
## Snapshots are compared deeply so no-op edits do not pollute the stack.
##
## Two entry points:
## - [method push_undo]: capture the CURRENT state, then mutate. Calling it
##   after the mutation records the wrong side of the change.
## - [method mark_field_focus] + [method commit_pending]: for continuous edits
##   (typing, colour dragging) the pre-edit snapshot is taken on focus and
##   committed later, once, when the value actually changed.
class_name UndoRedoManager
extends RefCounted

## Declared for API compatibility; the live path is the setup() callables.
signal snapshot_requested(snapshot: Dictionary)
signal restore_requested(snapshot: Dictionary)
## Emitted whenever either stack changes, so toolbar buttons can refresh.
signal stacks_changed

const MAX_STEPS := 50

var undo_stack: Array = []
var redo_stack: Array = []
## Pre-edit snapshot of an in-flight field edit; empty when nothing pending.
var pending_snapshot: Dictionary = {}
var _capture: Callable
var _apply: Callable

func setup(capture: Callable, apply: Callable) -> void:
	_capture = capture
	_apply = apply

func clear() -> void:
	undo_stack.clear()
	redo_stack.clear()
	pending_snapshot = {}
	stacks_changed.emit()

func can_undo() -> bool:
	return not undo_stack.is_empty()

func can_redo() -> bool:
	return not redo_stack.is_empty()

## Takes the pre-edit snapshot once per focus session.
func mark_field_focus() -> void:
	if pending_snapshot.is_empty() and _capture.is_valid():
		pending_snapshot = _capture.call()

## Commits the pending snapshot only if the value really changed; otherwise
## it is discarded so focusing a field without editing costs no undo step.
func commit_pending() -> void:
	if pending_snapshot.is_empty():
		return
	if _snapshots_equal(pending_snapshot, _capture.call()):
		pending_snapshot = {}
		return
	undo_stack.append(pending_snapshot)
	_trim()
	redo_stack.clear()
	pending_snapshot = {}
	stacks_changed.emit()

## Contract: call BEFORE mutating. If a field edit is still pending, it is
## committed instead of taking a second snapshot of the same change.
func push_undo() -> void:
	if not pending_snapshot.is_empty():
		commit_pending()
		return
	if _capture.is_valid():
		undo_stack.append(_capture.call())
		_trim()
		redo_stack.clear()
		stacks_changed.emit()

## Pending field edits are flushed first so they are not lost by the restore.
func undo() -> void:
	if undo_stack.is_empty():
		return
	commit_pending()
	if _capture.is_valid():
		redo_stack.append(_capture.call())
	var snapshot: Dictionary = undo_stack.pop_back()
	if _apply.is_valid():
		_apply.call(snapshot)
	stacks_changed.emit()

func redo() -> void:
	commit_pending()
	if redo_stack.is_empty():
		return
	if _capture.is_valid():
		undo_stack.append(_capture.call())
		_trim()
	var snapshot: Dictionary = redo_stack.pop_back()
	if _apply.is_valid():
		_apply.call(snapshot)
	stacks_changed.emit()

## Oldest steps drop out beyond the cap (memory guard on long sessions).
func _trim() -> void:
	while undo_stack.size() > MAX_STEPS:
		undo_stack.pop_front()

func _snapshots_equal(a: Dictionary, b: Dictionary) -> bool:
	return _deep_equal(a, b)

## Structural comparison; assumes acyclic JSON-like snapshot data.
func _deep_equal(a: Variant, b: Variant) -> bool:
	if typeof(a) != typeof(b):
		return false
	if a is Dictionary and b is Dictionary:
		var ad := a as Dictionary
		var bd := b as Dictionary
		if ad.size() != bd.size():
			return false
		for k in ad:
			if not bd.has(k) or not _deep_equal(ad[k], bd[k]):
				return false
		return true
	if a is Array and b is Array:
		var aa := a as Array
		var ba := b as Array
		if aa.size() != ba.size():
			return false
		for i in aa.size():
			if not _deep_equal(aa[i], ba[i]):
				return false
		return true
	return a == b
