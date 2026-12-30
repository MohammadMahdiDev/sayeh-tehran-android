class_name Music
extends Node
## v9.3 music: three loops made for the game (assets/music, built offline by tools/music/make_music.py):
## calm (title), drive (free driving) and chase (chase and tense missions). Two players on the "Music"
## bus crossfade in 2 s. In a car the player picks the station like a radio (calm, drive, chase, off;
## saved in settings); on foot the music stops and the street ambience carries on. A mission message
## ducks the music by 30% and brings it back.

## Phase 10ag: "east" is a playlist of four CC0 tracks with an eastern feel (assets/music/radio_1..4.ogg,
## opengameart.org, credited in the title credits), played in turn with a 2 s crossfade.
const STATIONS := ["calm", "drive", "chase", "east", "local", ""]
const STATION_FA := {"calm": "آرام", "drive": "رانندگی", "chase": "تعقیب", "east": "شرقی", "local": "خودم", "": "خاموش"}
const RADIO_TRACKS := 4
const FADE := 2.0
## 12-31 (owner: custom radio): local tracks the owner drops in himself — .ogg/.mp3/.wav files in
## res://assets/radio/ (bundled build) or user://radio/ (copied to the phone). No audio is bundled for
## this; an empty folder is a silent no-op and the «خودم» station is skipped in the radio cycle.
const LOCAL_DIRS := ["res://assets/radio", "user://radio"]
const LOCAL_EXT := ["ogg", "mp3", "wav"]

var _a: AudioStreamPlayer
var _b: AudioStreamPlayer
var _cur := ""
var _duck := 0.0
var _duck_w := 1.0
static var _streams := {}

func _ready() -> void:
	Sfx.buses()
	_a = _player()
	_b = _player()

func _player() -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.bus = "Music"
	p.volume_db = -80.0
	add_child(p)
	return p

static func stream(name: String) -> AudioStream:
	if name == "local":
		if not _streams.has(name):
			_streams[name] = _local_playlist()   # null when the folders are empty (cached, no rescan a frame)
		return _streams[name]
	if name == "east" and not _streams.has(name):
		var pl := AudioStreamPlaylist.new()
		pl.stream_count = RADIO_TRACKS
		for i in RADIO_TRACKS:
			pl.set_list_stream(i, load("res://assets/music/radio_%d.ogg" % (i + 1)) as AudioStream)
		pl.loop = true
		pl.shuffle = false
		pl.fade_time = 2.0
		_streams[name] = pl
	if not _streams.has(name):
		var s: AudioStreamOggVorbis = (load("res://assets/music/%s.ogg" % name) as AudioStreamOggVorbis).duplicate()
		s.loop = true
		_streams[name] = s
	return _streams[name]

## Local .ogg/.mp3/.wav files the owner dropped in (res://assets/radio and user://radio), sorted.
static func local_tracks() -> Array:
	var out: Array = []
	for dir: String in LOCAL_DIRS:
		if not DirAccess.dir_exists_absolute(dir):
			continue
		var d := DirAccess.open(dir)
		if d == null:
			continue
		var names := Array(d.get_files())
		names.sort()
		for f in names:
			var fn := String(f)
			if fn.ends_with(".import"):
				fn = fn.trim_suffix(".import")
			if not fn.get_extension().to_lower() in LOCAL_EXT:
				continue
			var path := dir + "/" + fn
			if not out.has(path):
				out.append(path)
	return out

static func local_available() -> bool:
	return not local_tracks().is_empty()

## The next station after `cur` in the radio button's cycle; skips «خودم» when its folder is empty.
static func next_station(cur: String) -> String:
	var i := STATIONS.find(cur)
	var has_local := local_available()
	for k in STATIONS.size():
		i = (i + 1) % STATIONS.size()
		if String(STATIONS[i]) != "local" or has_local:
			return STATIONS[i]
	return ""

## Drops the cached custom playlist (the radio button calls it after new files were added).
static func refresh_local() -> void:
	_streams.erase("local")

static func _local_playlist() -> AudioStream:
	var streams: Array = []
	for path: String in local_tracks():
		var s: AudioStream = null
		if path.begins_with("res://"):
			s = load(path) as AudioStream
		else:
			match path.get_extension().to_lower():
				"ogg": s = AudioStreamOggVorbis.load_from_file(path)
				"mp3": s = AudioStreamMP3.load_from_file(path)
				"wav": s = AudioStreamWAV.load_from_file(path)
		if s != null:
			streams.append(s)
	if streams.is_empty():
		return null
	var pl := AudioStreamPlaylist.new()
	pl.stream_count = streams.size()
	for i in streams.size():
		pl.set_list_stream(i, streams[i])
	pl.loop = true
	pl.shuffle = false
	pl.fade_time = 2.0
	return pl

var current: String:
	get:
		return _cur

var _ga := 0.0   # fade-in gain of _a
var _gb := 0.0   # fade-out gain of _b
const LEVEL_DB := -6.0

## Crossfades to `name` ("" = silence) over 2 s.
func play(name: String) -> void:
	if name == _cur:
		return
	if name != "" and stream(name) == null:
		name = ""   # 12-31: an empty custom-radio folder stays silent, never an error
		if name == _cur:
			return
	_cur = name
	var t := _a
	_a = _b
	_b = t   # the old one (_b) fades out from where it was, the new one (_a) fades in
	var g := _ga
	_ga = _gb
	_gb = g
	if name != "":
		if _a.stream != stream(name) or not _a.playing:
			_a.stream = stream(name)
			_ga = 0.0
			_a.play()

## Lowers the music by 30% for `seconds` (a mission message), then brings it back.
func duck(seconds: float) -> void:
	_duck = maxf(_duck, seconds)

func _process_timed(delta: float) -> void:
	_duck = maxf(_duck - delta, 0.0)
	_duck_w = move_toward(_duck_w, 0.7 if _duck > 0.0 else 1.0, delta * 1.5)
	var step := delta / FADE
	_ga = move_toward(_ga, 1.0 if _cur != "" else 0.0, step)
	_gb = move_toward(_gb, 0.0, step)
	_a.volume_db = linear_to_db(maxf(_ga * _duck_w, 0.0001)) + LEVEL_DB
	_b.volume_db = linear_to_db(maxf(_gb * _duck_w, 0.0001)) + LEVEL_DB
	if _a.playing and _ga <= 0.0:
		_a.stop()
	if _b.playing and _gb <= 0.0:
		_b.stop()

## Phase 10aa: script time of this part for the HUD's cpu-by-part line (Profiler.part_line).
func _process(delta: float) -> void:
	if not Profiler.on:
		_process_timed(delta)
		return
	var t0 := Time.get_ticks_usec()
	_process_timed(delta)
	Profiler.add("sound", Time.get_ticks_usec() - t0)
