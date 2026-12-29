class_name GyroEditorState
extends RefCounted

var project: GyroProject
var project_path := ""
var mode := "scene"
var open_scenes: Array = []
var open_scripts: Array = []
var active_scene := ""
var active_script: GyroScript
var selected: GyroSceneNode
var dirty := false

func open_project(proj: GyroProject, path: String) -> void:
	project = proj
	project_path = path
	mode = "scene"
	selected = null
	active_script = null
	open_scenes.clear()
	open_scripts.clear()
	dirty = false
	if project == null:
		active_scene = ""
		return
	project.ensure_scene()
	for s in project.scenes:
		if s != null:
			open_scenes.append(s.id)
	active_scene = project.get_main_scene().id
	for s in project.scripts:
		if s != null and not s.is_code and not s.disabled:
			open_scripts.append(s)
			break
	if not open_scripts.is_empty():
		active_script = open_scripts[0]

func scene_by_id(id: String) -> GyroScene:
	if project == null:
		return null
	for s in project.scenes:
		if s != null and s.id == id:
			return s
	return null

func current_scene() -> GyroScene:
	var s := scene_by_id(active_scene)
	if s != null:
		return s
	return project.get_main_scene() if project != null else null

func set_mode(value: String) -> void:
	mode = "script" if value == "script" else "scene"

func select(node: GyroSceneNode) -> void:
	selected = node

func activate_scene(id: String) -> void:
	if scene_by_id(id) == null:
		return
	active_scene = id
	if not open_scenes.has(id):
		open_scenes.append(id)
	selected = null

func close_scene(id: String) -> void:
	if open_scenes.size() <= 1:
		return
	open_scenes.erase(id)
	if active_scene == id:
		active_scene = str(open_scenes[0])
		selected = null

func activate_script(script: GyroScript) -> void:
	if script == null:
		return
	active_script = script
	if not open_scripts.has(script):
		open_scripts.append(script)

func close_script(script: GyroScript) -> void:
	open_scripts.erase(script)
	if active_script == script:
		active_script = open_scripts[0] if not open_scripts.is_empty() else null

func mark_dirty() -> void:
	dirty = true
	if project != null:
		project.mark_merged_dirty()

func save() -> bool:
	if project == null or project_path == "":
		return false
	var ok := GyroProjectJSON.save_to_file(project, project_path)
	if ok:
		dirty = false
	return ok
