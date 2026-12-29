## A shareable bundle of custom blocks (.gyropck file).
##
## Packs are the unit of export/import; blocks inside a pack are addressed the
## same way as packless ones (ids are project-unique across both lists).
## Re-importing a pack with an existing [member pack_name] replaces the old
## pack wholesale — see the FIXME in [method GyroCustomRegistry.import_pack].
class_name GyroCustomPack
extends Resource

@export var pack_name := ""
@export var author := ""
@export var version := "1.0"
@export var blocks: Array[GyroCustomBlock] = []
