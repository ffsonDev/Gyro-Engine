## Asset loading with a bounded texture cache.
##
## Textures resolve in this order:
## 1. a `.gtx` sidecar (ETC2-compressed, written at export time);
## 2. [ResourceLoader] for imported resources;
## 3. a raw [Image] load for unimported files inside `.files/`.
##
## Audio skips the cache (streams are cheap and few) and decodes manually for
## mp3/ogg/wav when the file is not an imported resource — the WAV path is a
## hand-rolled RIFF parser because raw `.wav` files never go through import.
class_name GyroMedia
extends RefCounted

## path -> Texture2D. Eviction is insertion-order (oldest key), not LRU:
## good enough for the editor's working set and trivially cheap.
static var _tex_cache := {}
const MAX_TEX_CACHE := 128

#region Texture cache

static func load_texture(path: String) -> Texture2D:
	var p := path.replace("\\", "/")
	if p == "":
		return null
	if _tex_cache.has(p):
		return _tex_cache[p]
	var tex := _load_texture_uncached(p)
	if tex != null:
		if _tex_cache.size() >= MAX_TEX_CACHE:
			_tex_cache.erase(_tex_cache.keys()[0])
		_tex_cache[p] = tex
	return tex

## Called when an asset is deleted or re-imported so stale pixels go away.
static func invalidate_texture(path: String) -> void:
	_tex_cache.erase(path.replace("\\", "/"))

static func clear_texture_cache() -> void:
	_tex_cache.clear()

static func _load_texture_uncached(p: String) -> Texture2D:
	# Export builds ship compressed sidecars; prefer them on device.
	var gtx := p + ".gtx"
	if FileAccess.file_exists(gtx):
		var compressed := GyroTextureCodec.load_gtx_texture(gtx)
		if compressed != null:
			return compressed
	if ResourceLoader.exists(p):
		var loaded := load(p)
		if loaded is Texture2D:
			return loaded
	if FileAccess.file_exists(p):
		var img := Image.new()
		if img.load(p) == OK:
			return ImageTexture.create_from_image(img)
	return null

#endregion

#region Audio loading

static func load_audio(path: String) -> AudioStream:
	var p := path.replace("\\", "/")
	if p == "":
		return null
	if ResourceLoader.exists(p):
		var loaded := load(p)
		if loaded is AudioStream:
			return loaded
	if not FileAccess.file_exists(p):
		return null
	var ext := p.get_extension().to_lower()
	var bytes := FileAccess.get_file_as_bytes(p)
	if bytes.is_empty():
		return null
	match ext:
		"mp3":
			var stream := AudioStreamMP3.new()
			stream.data = bytes
			return stream
		"ogg":
			return AudioStreamOggVorbis.load_from_buffer(bytes)
		"wav":
			return _parse_wav(bytes)
	return null

#endregion

#region WAV parsing

## Minimal RIFF/PCM reader: walks chunks, requires a PCM `fmt ` (format 1)
## and a `data` chunk; 8/16-bit mono or stereo only. Chunk padding bytes are
## skipped per the RIFF spec (chunks are word-aligned).
static func _parse_wav(bytes: PackedByteArray) -> AudioStreamWAV:
	if bytes.size() < 44 or bytes.slice(0, 4).get_string_from_ascii() != "RIFF":
		return null
	var i := 12
	var format := 0
	var channels := 1
	var rate := 44100
	var bits := 16
	var data := PackedByteArray()
	while i + 8 <= bytes.size():
		var chunk := bytes.slice(i, i + 4).get_string_from_ascii()
		var size := bytes.decode_u32(i + 4)
		var body := i + 8
		if chunk == "fmt ":
			format = bytes.decode_u16(body)
			channels = bytes.decode_u16(body + 2)
			rate = int(bytes.decode_u32(body + 4))
			bits = bytes.decode_u16(body + 14)
		elif chunk == "data":
			data = bytes.slice(body, body + size)
			i = body + size
			if i % 2 == 1:
				i += 1
	if data.is_empty() or format != 1:
		return null
	var stream := AudioStreamWAV.new()
	stream.mix_rate = rate
	stream.stereo = channels > 1
	match bits:
		8:
			stream.format = AudioStreamWAV.FORMAT_8_BITS
		16:
			stream.format = AudioStreamWAV.FORMAT_16_BITS
		_:
			return null
	stream.data = data
	return stream

#endregion
