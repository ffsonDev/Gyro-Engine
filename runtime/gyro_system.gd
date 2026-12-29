## Base class for every runtime subsystem.
##
## Subsystems are created lazily by [GyroEventRuntime] - only when the
## blueprint actually references them - and receive back-references to the
## runtime and the [GyroEventHost] before [method setup] runs. All three
## hooks below are optional to override.
class_name GyroSystem
extends RefCounted

## Back-reference to the executor: value resolution, node lookup, events.
var runtime: GyroEventRuntime
## Owner host node: provides the tree, timers and the tween factory.
var host: GyroEventHost

## Called once after the back-references are set. Build caches here.
func setup() -> void:
	pass

## Per-frame tick. Driven by the host's _process, not by the physics rate.
func step(_delta: float) -> void:
	pass

## Called on runtime shutdown / host exit. Release nodes and caches here.
func cleanup() -> void:
	pass
