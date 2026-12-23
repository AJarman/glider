extends Node
## Plays the synthesised effects in assets/sfx, two wind loops and quiet music.

const VOICES := 10
const MUSIC := ["midnight_cruiser", "empty_stretch", "detour"]
const MUSIC_VOLUME := 0.14
## On the web the music ships as its own pack, fetched once play has begun so
## the game starts sooner, then kept on the device for later visits.
## Bump the version whenever the music changes, so phones fetch it again.
const MUSIC_PACK := "music.pck"
const MUSIC_PACK_VERSION := 2
## Fallback when the browser won't keep files: the web build's in-memory /tmp.
const MUSIC_TEMP := "/tmp/glider-music.pck"
const SOUNDS := [
	"tick", "step", "taiko", "ready", "yoo", "go", "launch", "wings", "skim", "splash",
	"crash", "boom", "beep", "score", "perfect", "miss", "modifier", "kira",
]

var _streams := {}
var _voices: Array[AudioStreamPlayer] = []
var _next := 0
var _loops := {}
var _music: AudioStreamPlayer
var _track := 0


func _ready() -> void:
	for n in SOUNDS:
		_streams[n] = load("res://assets/sfx/%s.wav" % n)
		# The web build plays effects as browser samples, decoding each one in
		# full the first time it's played, which stalls the game mid-flight.
		# Doing them all now moves that to loading time.
		if OS.has_feature("web"):
			AudioServer.register_stream_as_sample(_streams[n])
	for i in VOICES:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_voices.append(p)
	for n in ["rush", "storm"]:
		var s: AudioStreamWAV = load("res://assets/sfx/%s.wav" % n)
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		s.loop_end = int(s.get_length() * s.mix_rate)
		var p := AudioStreamPlayer.new()
		p.stream = s
		p.volume_linear = 0.0
		# Streamed too: their pitch and volume change every frame, and as web
		# samples they were being decoded afresh every few seconds.
		p.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
		add_child(p)
		p.play()
		_loops[n] = p
	_music = AudioStreamPlayer.new()
	_music.volume_linear = MUSIC_VOLUME
	_music.finished.connect(_next_track)
	_music.process_mode = Node.PROCESS_MODE_ALWAYS
	# Streamed as it plays. As a browser sample (the web default) each track
	# would first be decoded whole: hundreds of MB, too much for a phone.
	_music.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
	add_child(_music)
	_track = randi() % MUSIC.size()
	if _has_music():
		_next_track()
	else:
		_fetch_music()


func _has_music() -> bool:
	return ResourceLoader.exists("res://assets/music/%s.ogg" % MUSIC[0])


func _saved_pack() -> String:
	return "user://music-%d.pck" % MUSIC_PACK_VERSION


## Loads the music pack from the device if it's there, else downloads it next
## to the page. No music is better than a stall, so failures are just logged.
func _fetch_music() -> void:
	# Earlier versions could leave a half-written copy behind: never reuse one.
	for v in MUSIC_PACK_VERSION:
		if v > 0:
			DirAccess.remove_absolute("user://music-%d.pck" % v)
	if FileAccess.file_exists(_saved_pack()):
		print("Music: using the copy saved on this device")
		if _mount_music():
			return
	if not OS.has_feature("web"):
		return
	print("Music: downloading")
	var url: String = str(JavaScriptBridge.eval("new URL('%s', location.href).href" % MUSIC_PACK))
	var http := HTTPRequest.new()
	http.process_mode = Node.PROCESS_MODE_ALWAYS
	# Big reads, so the download isn't held back by the frame rate.
	http.download_chunk_size = 1 << 20
	# The browser already unpacks a compressed download (GitHub Pages
	# compresses this one), and Godot unpacking it again fails.
	http.accept_gzip = false
	add_child(http)
	http.request_completed.connect(func(result: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
		http.queue_free()
		if result != HTTPRequest.RESULT_SUCCESS or code != 200:
			push_warning("Music pack download failed (%d, HTTP %d)" % [result, code])
			return
		# Written and closed here, so it's whole and (on the web) saved to the
		# device's storage before it's used. Where the browser won't store it
		# (private windows, a full disk), keep it in memory for this visit.
		if not (_write(_saved_pack(), body) and _mount_music()):
			if not (_write(MUSIC_TEMP, body) and _mount_music(MUSIC_TEMP)):
				push_warning("Music pack could not be loaded"))
	if http.request(url) != OK:
		push_warning("Music pack download could not start")


func _write(path: String, data: PackedByteArray) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_buffer(data)
	f.close()
	return FileAccess.file_exists(path)


func _mount_music(path := "") -> bool:
	if path == "":
		path = _saved_pack()
	# Don't replace files: the pack also carries its own copies of the
	# project's caches, which must not override the game's.
	if not ProjectSettings.load_resource_pack(path, false) or not _tracks_load():
		push_warning("Music pack at %s is unreadable; it will be fetched again" % path)
		DirAccess.remove_absolute(path)
		return false
	_next_track()
	return true


## Every track is in the pack and opens, not just listed.
func _tracks_load() -> bool:
	for n in MUSIC:
		var s := load("res://assets/music/%s.ogg" % n) as AudioStream
		if s == null or s.get_length() <= 0.0:
			return false
	return true


func _next_track() -> void:
	_track = (_track + 1) % MUSIC.size()
	_music.stream = load("res://assets/music/%s.ogg" % MUSIC[_track])
	if _music.stream == null:
		push_warning("Music: %s would not load" % MUSIC[_track])
		return
	print("Music: playing %s" % MUSIC[_track])
	_music.play()


func play(sound: String, wobble := 0.0, gain := 1.0) -> void:
	var p := _voices[_next]
	_next = (_next + 1) % VOICES
	p.stream = _streams[sound]
	p.pitch_scale = 1.0 + randf_range(-wobble, wobble)
	p.volume_linear = gain
	p.play()


func set_loop_pitch(sound: String, pitch: float) -> void:
	(_loops[sound] as AudioStreamPlayer).pitch_scale = pitch


## Eases a wind loop toward a volume from 0 to 1.
func set_loop(sound: String, volume: float, delta: float) -> void:
	var p: AudioStreamPlayer = _loops[sound]
	p.volume_linear = lerpf(p.volume_linear, volume, 1.0 - exp(-6.0 * delta))
