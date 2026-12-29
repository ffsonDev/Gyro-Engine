## Sound playback pool and scene-media control.
##
## Every sound name owns up to [constant MAX_POLYPHONY] [AudioStreamPlayer]
## nodes; the global pool is capped by [constant MAX_PLAYERS]. Streams are
## cached per resolved path, with a separate duplicated entry for looped
## playback (loop is a stream property in Godot, not a player property).
##
## Also drives the scene media nodes (`audio_player` / `video_player`)
## through MediaPlay / MediaStop.
class_name AudioSystem
extends GyroSystem

## Hard cap of simultaneous players across all sounds (mobile budget).
const MAX_PLAYERS := 24
## Max simultaneous voices per single sound name.
const MAX_POLYPHONY := 4
## Stream cache size before pruning kicks in.
const MAX_CACHE_SIZE := 64

## resolved path + "|loop" -> AudioStream.
var stream_cache := {}
## sound name -> Array[AudioStreamPlayer].
var _players := {}
## sound name -> last volume ratio (0..1); applied to future plays.
var _volumes := {}
var _total_players := 0

#region Dispatch

func execute(action: GyroAction, payload: Dictionary) -> void:
	match action.type:
		"PlaySound":
			_action_play_sound(action, payload)
		"StopSound":
			_action_stop_sound(action, payload)
		"SetSoundVolume":
			_action_set_sound_volume(action, payload)
		"MediaPlay":
			_action_media_play(action, payload)
		"MediaStop":
			_action_media_stop(action, payload)

#endregion

#region Scene media nodes

## Resolves the playback node of a media object: the node itself when it is
## already a player, or its first player child (scene `audio_player` /
## `video_player` roots keep the player as a child).
func _media_player_of(node: Node) -> Node:
	if node is VideoStreamPlayer or node is AudioStreamPlayer:
		return node
	for c in node.get_children():
		if c is VideoStreamPlayer or c is AudioStreamPlayer:
			return c
	return null

func _action_media_play(action: GyroAction, payload: Dictionary) -> void:
	var nm := runtime._name_from_value(runtime._resolve_value(action.data.get("node", ""), payload))
	if nm == "":
		return
	var node := runtime._get_target_node(nm)
	if node == null:
		return
	var player := _media_player_of(node)
	if player == null:
		return
	var from := runtime._to_float(runtime._resolve_value(action.data.get("from", 0), payload))
	# call() keeps this agnostic of the Audio vs Video player APIs.
	player.call("play", from)

func _action_media_stop(action: GyroAction, payload: Dictionary) -> void:
	var nm := runtime._name_from_value(runtime._resolve_value(action.data.get("node", ""), payload))
	if nm == "":
		# TODO: empty-name MediaStop only silences pooled PlaySound voices;
		# scene media nodes keep playing. Fix or document the semantics.
		for list in _players.values():
			for p in list:
				if is_instance_valid(p):
					p.stop()
		return
	var node := runtime._get_target_node(nm)
	if node == null:
		return
	var player := _media_player_of(node)
	if player != null:
		player.call("stop")

#endregion

#region Streams & cache

## Resolves a sound reference (asset name or id) to its stored relative path.
func _sound_stored_path_by_name(sound_ref: String) -> String:
	var project := runtime._get_project()
	if project == null:
		return ""
	for v in project.assets:
		var a := v as GyroAsset
		if a != null and a.kind == "sound" and (a.id == sound_ref or a.asset_name == sound_ref):
			return a.path
	return ""

## Loads and caches a stream. Looped playback needs a duplicated stream
## because `loop` lives on the stream, so plain and looped variants coexist.
func _load_stream(resolved: String, want_loop: bool) -> AudioStream:
	var key := resolved + ("|loop" if want_loop else "")
	var cached = stream_cache.get(key, null)
	if cached != null:
		return cached as AudioStream
	var base := GyroMedia.load_audio(resolved)
	if base == null:
		return null
	var stream := base
	if want_loop:
		stream = base.duplicate() as AudioStream
		if "loop" in stream:
			stream.set("loop", true)
		elif "loop_mode" in stream:
			stream.set("loop_mode", 1)
	stream_cache[key] = stream
	_prune_cache()
	return stream

## Drops unused cache entries; streams still assigned to players never go.
func _prune_cache() -> void:
	if stream_cache.size() <= MAX_CACHE_SIZE:
		return
	var used := {}
	for list in _players.values():
		for p in list:
			if is_instance_valid(p) and p.stream != null:
				used[p.stream] = true
	for key in stream_cache.keys():
		if stream_cache.size() <= MAX_CACHE_SIZE:
			break
		if not used.has(stream_cache[key]):
			stream_cache.erase(key)

#endregion

#region Player pool

## Returns a free player for the sound, creating one while budgets allow.
## When exhausted, the oldest still-playing voice is stolen (round-robin)
## so a burst of sounds degrades instead of hard-failing.
func _get_player(sound_ref: String) -> AudioStreamPlayer:
	var list: Array = _players.get(sound_ref, [])
	for p in list:
		if is_instance_valid(p) and not p.playing:
			return p
	if list.size() < MAX_POLYPHONY and _total_players < MAX_PLAYERS:
		var player := AudioStreamPlayer.new()
		if host != null:
			host.add_child(player)
		list.append(player)
		_players[sound_ref] = list
		_total_players += 1
		return player
	for p in list:
		if is_instance_valid(p):
			list.erase(p)
			list.append(p)
			_players[sound_ref] = list
			return p
	return null

#endregion

#region Sound actions

func _action_play_sound(action: GyroAction, payload: Dictionary) -> void:
	var sound_ref := str(runtime._resolve_value(action.data.get("sound", ""), payload))
	if sound_ref == "":
		runtime._debug("PlaySound: empty sound name")
		return
	var stored_path := _sound_stored_path_by_name(sound_ref)
	if stored_path == "":
		stored_path = sound_ref
	var resolved := GyroAssetPaths.resolve_asset_path(stored_path, runtime._project_path())
	if resolved == "":
		runtime._debug("PlaySound: cannot resolve path")
		return
	var want_loop := runtime._to_bool(runtime._resolve_value(action.data.get("loop", false), payload))
	var stream := _load_stream(resolved, want_loop)
	if stream == null:
		runtime._debug("PlaySound: cannot load audio: " + resolved)
		return
	var player := _get_player(sound_ref)
	if player == null:
		runtime._debug("PlaySound: player limit reached")
		return
	player.stream = stream
	var volume_value = action.data.get("volume", null)
	var volume := clampf(runtime._to_float(runtime._resolve_value(volume_value, payload)), 0.0, 1.0) if volume_value != null else float(_volumes.get(sound_ref, 1.0))
	# -80 dB is Godot's practical silence; a 0 ratio must not produce artifacts.
	player.volume_db = -80.0 if volume <= 0.0 else linear_to_db(volume)
	player.play()

func _action_stop_sound(action: GyroAction, payload: Dictionary) -> void:
	var sound_ref := str(runtime._resolve_value(action.data.get("sound", ""), payload))
	if sound_ref == "":
		for list in _players.values():
			for p in list:
				if is_instance_valid(p):
					p.stop()
		return
	for p in _players.get(sound_ref, []):
		if is_instance_valid(p):
			p.stop()

## Volume is remembered per sound name so later plays inherit it.
func _action_set_sound_volume(action: GyroAction, payload: Dictionary) -> void:
	var sound_ref := str(runtime._resolve_value(action.data.get("sound", ""), payload))
	var volume := clampf(runtime._to_float(runtime._resolve_value(action.data.get("volume", 100), payload)), 0.0, 100.0) / 100.0
	var db := -80.0 if volume <= 0.0 else linear_to_db(volume)
	if sound_ref == "":
		for key in _players.keys():
			_volumes[key] = volume
			for p in _players[key]:
				if is_instance_valid(p):
					p.volume_db = db
		return
	_volumes[sound_ref] = volume
	for p in _players.get(sound_ref, []):
		if is_instance_valid(p):
			p.volume_db = db

#endregion

#region Lifecycle

func cleanup() -> void:
	for list in _players.values():
		for p in list:
			if is_instance_valid(p):
				p.stop()
				p.queue_free()
	_players.clear()
	_volumes.clear()
	stream_cache.clear()
	_total_players = 0

#endregion
