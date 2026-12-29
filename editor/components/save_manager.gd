## Debounced project writer.
##
## Every edit calls [method mark_dirty], which restarts a one-shot timer; the
## actual write happens once the user stops editing for [constant DEBOUNCE_SEC].
## The timer is parented to the editor node, so it dies with the editor and
## never fires against a freed host.
##
## [method force_save] is the explicit path used on back navigation, app pause
## and tree exit, where waiting for the debounce would lose edits.
class_name SaveManager
extends RefCounted

signal save_performed

var dirty := false
var _timer: Timer
var _save: Callable
var _host: Node

const DEBOUNCE_SEC := 1.5

## Must be called before [method mark_dirty]; the timer is created here.
func setup(host: Node, save_fn: Callable) -> void:
	_host = host
	_save = save_fn
	_timer = Timer.new()
	_timer.one_shot = true
	_timer.wait_time = DEBOUNCE_SEC
	_timer.timeout.connect(flush)
	_host.add_child(_timer)

func mark_dirty() -> void:
	dirty = true
	_timer.start()

## Also the timer callback.
## TODO: write failures are silent — `dirty` is cleared regardless of the
## result, so a failed save is not retried or reported.
func flush() -> void:
	if not dirty:
		return
	if _save.is_valid():
		_save.call()
	dirty = false
	save_performed.emit()

func force_save() -> void:
	_timer.stop()
	flush()
