## Process-wide ring buffer of log entries with a UI signal.
##
## Enable/disable is reference-counted: several hosts may run at once
## (editor preview + test runner), so logging stays on while any of them is
## alive. Viewers ([GyroLogViewer]) subscribe to [signal log_received].
class_name GyroLogger
extends RefCounted

signal log_received(entry: Dictionary)

var _enabled := false
var _enable_count := 0
var _entries: Array[Dictionary] = []
var _max_entries := 500

static var _instance: GyroLogger = null

static func get_instance() -> GyroLogger:
	if _instance == null:
		_instance = GyroLogger.new()
	return _instance

#region Enable / disable

## Increments the owner count; the buffer is cleared when logging starts.
func enable() -> void:
	_enable_count += 1
	if _enable_count == 1:
		_enabled = true
		_entries.clear()

func disable() -> void:
	_enable_count = maxi(0, _enable_count - 1)
	_enabled = _enable_count > 0

#endregion

#region Logging

func log_message(message: String, level: String = "info") -> void:
	if not _enabled:
		return
	var entry := {
		"time": Time.get_time_string_from_system(),
		"level": level,
		"message": message,
	}
	_entries.append(entry)
	# Ring buffer: oldest entries drop out beyond the cap.
	if _entries.size() > _max_entries:
		_entries.pop_front()
	log_received.emit(entry)

func log_info(message: String) -> void:
	log_message(message, "info")

func log_warn(message: String) -> void:
	log_message(message, "warning")

func log_error(message: String) -> void:
	log_message(message, "error")

func log_debug(message: String) -> void:
	log_message(message, "debug")

func get_all_entries() -> Array[Dictionary]:
	return _entries

func clear() -> void:
	_entries.clear()

#endregion
