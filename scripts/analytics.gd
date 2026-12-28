## H10 (c): offline play counters, kept only on the phone in their own user file (never sent anywhere):
## jobs started, jobs failed, play time and the days the game was opened (returning days). The debug
## stats line shows them. A missing or broken file starts from zero; the save file is not touched.
extends Node

var path := "user://sayeh_stats.json"
var started := 0
var failed := 0
var play_s := 0.0
var days: Array = []   # day numbers (Progress.today()) the game was opened on
var _flush_t := 0.0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	load_stats()
	open_day(Progress.today())

func reset() -> void:
	started = 0
	failed = 0
	play_s = 0.0
	days = []

func open_day(day: int) -> void:
	if not days.has(day):
		days.append(day)
		save_stats()

func mission_started() -> void:
	started += 1
	save_stats()

func mission_failed() -> void:
	failed += 1
	save_stats()

func add_play(s: float) -> void:
	play_s += s

## Days the player came back on after the first one.
func return_days() -> int:
	return maxi(days.size() - 1, 0)

func line() -> String:
	return "stats: jobs %d  failed %d  play %d min  return days %d" % [started, failed, int(play_s / 60.0), return_days()]

func _process(delta: float) -> void:
	if get_tree().paused:
		return
	play_s += delta
	_flush_t += delta
	if _flush_t >= 60.0:
		_flush_t = 0.0
		save_stats()

func save_stats() -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify({"started": started, "failed": failed, "play_s": play_s, "days": days}))
	f.close()
	return true

func load_stats() -> void:
	reset()
	if not FileAccess.file_exists(path):
		return
	var j := JSON.new()
	if j.parse(FileAccess.get_file_as_string(path)) != OK or not (j.data is Dictionary):
		return
	var d: Dictionary = j.data
	started = int(d.get("started", 0))
	failed = int(d.get("failed", 0))
	play_s = float(d.get("play_s", 0.0))
	for v in d.get("days", []):
		days.append(int(v))
