class_name CommandRun
## One command line program run beside the game, read a little at a time so that no frame waits for it.

const NOT_FOUND := 9   # the exit code Godot leaves, but on Windows, for a program that is not there
# Where a program the player installed may stand though the game's own PATH does not name it: one opened from
# the desktop, on a Mac above all, is often given a short PATH.
const USUAL_PLACES := ["~/.local/bin", "/opt/homebrew/bin", "/usr/local/bin"]
const CHUNK := 65536
const CHUNKS_A_LOOK := 16   # the most taken in at one look, so that no frame waits for a program that never stops

var most_said: int = 4 * 1024 * 1024   # a program that says more than this many bytes is stopped

var exit_code: int = -1   # once it has ended

var _pid: int = -1
var _out: FileAccess = null
var _err: FileAccess = null
var _said := PackedByteArray()


## The full path of the program called `name`: the first in PATH, else in `places`; `name` itself when it is
## in none of them, and on Windows, which looks for it by its own rules.
static func where(name: String, places: Array = USUAL_PLACES) -> String:
	if name.is_absolute_path() or OS.get_name() == "Windows":
		return name
	for place: String in Array(OS.get_environment("PATH").split(":", false)) + places:
		var path: String = place.replace("~", OS.get_environment("HOME")).path_join(name)
		if FileAccess.file_exists(path):
			return path
	return name


## Start `command` with `args`, without the environment variables named in `without`. False when the
## system cannot start programs or will not start this one.
func start(command: String, args: Array, without: Array = []) -> bool:
	stop()
	_said.clear()
	exit_code = -1
	var kept: Dictionary = {}
	for key: String in without:
		if OS.has_environment(key):
			kept[key] = OS.get_environment(key)
			OS.unset_environment(key)
	var run: Dictionary = OS.execute_with_pipe(
			command, for_windows(args) if OS.get_name() == "Windows" else PackedStringArray(args), false)
	for key: String in kept:
		OS.set_environment(key, kept[key])
	if run.is_empty():
		return false
	_pid = run["pid"]
	_out = run["stdio"]
	_err = run["stderr"]
	return true


## Takes in what the program has said since the last call; true once it has ended and all of it is read.
func finished() -> bool:
	if _pid < 0:
		return true
	var running: bool = OS.is_process_running(_pid)   # asked first, so nothing said at the end is missed
	var read_all: bool = false
	for look in CHUNKS_A_LOOK:
		var some: PackedByteArray = _out.get_buffer(CHUNK)
		if some.is_empty():
			read_all = true
			break
		_said.append_array(some)
	if not running:
		exit_code = OS.get_process_exit_code(_pid)
	_err.get_buffer(CHUNK)   # unread, it would fill up and hold the program
	if _said.size() > most_said:
		stop()
	return _pid < 0 or (read_all and not running)


## `args` as Godot must be given them on Windows, where it joins them into one line: it puts quote marks
## round one with a space in it, but leaves out an empty one and does not mark the quote marks within.
static func for_windows(args: Array) -> PackedStringArray:
	return PackedStringArray(args.map(func(arg: String) -> String:
			return '""' if arg == "" else arg.replace('"', '\\"')))


func output() -> String:
	return _said.get_string_from_utf8()


## Ends the program itself. One that it had started runs on until it next has something to say.
func stop() -> void:
	if _pid >= 0 and OS.is_process_running(_pid):
		OS.kill(_pid)
	_pid = -1
	_out = null
	_err = null
