## One gate on a rule. All conditions of a rule are AND-ed together by
## [method EventSystem._check_conditions].
##
## [member type] comes from [constant GyroBlocks.CONDITION_SCHEMAS];
## [member data] holds that schema's field values.
class_name GyroCondition
extends Resource

@export var type := ""
@export var data: Dictionary = {}
## A disabled condition is skipped entirely — it neither passes nor fails the
## rule, the remaining conditions still decide.
@export var disabled := false
