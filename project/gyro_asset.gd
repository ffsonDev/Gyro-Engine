## Registry entry for one imported file (sprite / sound / font / video / other).
##
## The bytes live in the project's `.files` tree; [member path] stores the
## relative location ("kind/file.ext") and is resolved through
## [GyroAssetPaths] at use time. Blocks reference assets by [member id]
## (SetTexture, PlaySound, …), so renaming [member asset_name] never breaks
## existing logic — the name is display-only.
##
## [member folder] uses the "kind/display/path" form for display folders (see
## GyroFilesDock.store_folder); "" means the project root.
class_name GyroAsset
extends Resource

## One of GyroFilesDock.KINDS; decides resolver, icon and import pipeline.
@export var kind := "sprite"
## Display name; uniqueness is enforced per kind by the files dock.
@export var asset_name := ""
## Relative path inside the project `.files` tree.
@export var path := ""
@export var folder := ""
## Stable reference used by blocks and the inspector.
@export var id := ""
## Editor-authored collision outlines for sprites (list of polygon point arrays).
@export var hitbox_polygons: Array = []
## Named rectangles cut out of a sprite sheet by the atlas editor.
@export var atlas_slices: Array = []
