## Declarative timer definition.
##
## Timers come from two places: scene-level exports on [GyroEventHost]
## (`timer_configs`) and per-script [member GyroEventBlueprint.timers]. The host
## registers both at startup; on a name collision the first registration wins
## (host configs are registered before blueprint timers).
##
## The block side (StartTimer / StopTimer) addresses timers by
## [member timer_name] and may also create ad-hoc timers that are not listed
## here; the "repeat N" semantics for those are emulated by [TimerSystem] on
## top of one-shot host timers.
class_name GyroTimerConfig
extends Resource

## Key used by StartTimer/StopTimer blocks and by the `timer` event filter.
@export var timer_name := ""
## Period in seconds; the runtime clamps it to a 0.05s floor.
@export var wait_time := 1.0
## Fire once instead of looping.
@export var one_shot := false
## Start automatically when the runtime sets up; otherwise waits for StartTimer.
@export var autostart := true
