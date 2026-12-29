## One user-defined expression function.
##
## A function is a name, a parameter list and a single expression body; it is
## resolved at evaluation time by [method GyroFunctions.resolve] and can be
## called from any expression as `name(a, b)`.
##
## Functions live in a GLOBAL library (`user://gyro_functions.json`), not in
## the project: they are author-side tooling shared between projects.
class_name GyroCustomFunction
extends Resource

@export var func_name := ""
@export var author := ""
## Parameter names, bound positionally at call time.
@export var params: Array = []
## Expression evaluated with the caller's context plus the bound params.
@export var expression := ""
@export var description := ""
