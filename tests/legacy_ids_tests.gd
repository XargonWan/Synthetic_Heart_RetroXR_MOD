## The move from xenu.synth_rift to xargon.synth_rift (scripts/legacy_ids.gd): settings and caches follow, room slots keep their objects
## and their rooms, nothing else is touched, and it runs once. Pure: no autoload, a scratch folder under user://.
##
##   godot --headless --path RetroXR --script res://mods/xargon.synth_rift/tests/legacy_ids_tests.gd
extends SceneTree

const LegacyIds := preload("res://mods/xargon.synth_rift/scripts/legacy_ids.gd")
const OLD := LegacyIds.OLD_ID
const NEW := LegacyIds.NEW_ID
const ROOT := "user://zz_legacy_ids_test"

var _count := 0
var _failed := 0


func _initialize() -> void:
	_clean()
	_moves_everything()
	_clean()
	_leaves_two_populated_folders()
	_clean()
	_fresh_player()
	_clean()
	print("[rift-tests] legacy ids: %d cases, %d failed" % [_count, _failed])
	quit(1 if _failed > 0 or _count == 0 else 0)


func _check(ok: bool, what: String) -> void:
	_count += 1
	if not ok:
		_failed += 1
		print("[rift-tests] FAIL %s" % what)


func _write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _read(path: String) -> String:
	return FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else "<missing>"


func _clean() -> void:
	_remove(ROOT)


func _remove(dir: String) -> void:
	if not DirAccess.dir_exists_absolute(dir):
		return
	# Hidden files too: the marker is one, and get_files_at() does not list it.
	var d := DirAccess.open(dir)
	d.include_hidden = true
	for f: String in d.get_files():
		DirAccess.remove_absolute(dir.path_join(f))
	for sub: String in d.get_directories():
		_remove(dir.path_join(sub))
	DirAccess.remove_absolute(dir)


func _moves_everything() -> void:
	_write(ROOT + "/mods/" + OLD + "/settings.json", '{"server": "10.0.0.2"}')
	_write(ROOT + "/mods/" + OLD + "/cache/a.bin", "cached")
	var slot_before := '{"objects": [{"type": "%s:thing"}, {"type": "tv"}], "scene": "res://mods/%s/room.tscn"}' % [OLD, OLD]
	_write(ROOT + "/scenes/bedroom/s1.json", slot_before)
	_write(ROOT + "/scenes/bedroom/manifest.json", '{"slots": [{"id": "s1"}]}')
	var other := '{"objects": [{"type": "tv"}, {"type": "xenu.other:thing"}]}'
	_write(ROOT + "/scenes/arcade/s2.json", other)
	_write(ROOT + "/scenes/" + OLD + "%3Aroom/s3.json", '{"objects": [{"type": "%s:thing"}]}' % OLD)
	_write(ROOT + "/scenes/" + OLD + "%3Aroom/manifest.json", '{"slots": [{"id": "s3"}]}')
	_write(ROOT + "/scenes/prefs.json", '{"last": {"%s:room": "s3", "bedroom": "s1"}}' % OLD)

	var out: Dictionary = LegacyIds.migrate(ROOT)
	_check(not out["skipped"] and out["data_dir"], "the data folder is moved (%s)" % str(out))
	_check(_read(ROOT + "/mods/" + NEW + "/settings.json") == '{"server": "10.0.0.2"}', "settings arrive as they were")
	_check(_read(ROOT + "/mods/" + NEW + "/cache/a.bin") == "cached", "a cache goes with them, in its folder")
	_check(not DirAccess.dir_exists_absolute(ROOT + "/mods/" + OLD), "and the old folder is gone, not left as a second copy")
	var slot := _read(ROOT + "/scenes/bedroom/s1.json")
	_check(slot.contains(NEW + ":thing") and not slot.contains(OLD + ":"), "a slot names the new type")
	_check(slot.contains("res://mods/" + NEW + "/room.tscn") and not slot.contains("res://mods/" + OLD + "/"), "and the new path of a scene")
	_check(slot.contains('{"type": "tv"}'), "what is not this mod's in it is as it was")
	_check(_read(ROOT + "/scenes/arcade/s2.json") == other, "a slot that names nothing of this mod is not rewritten")
	_check(_read(ROOT + "/scenes/bedroom/manifest.json") == '{"slots": [{"id": "s1"}]}', "a manifest is as it was")
	_check(DirAccess.dir_exists_absolute(ROOT + "/scenes/" + NEW + "%3Aroom") and not DirAccess.dir_exists_absolute(ROOT + "/scenes/" + OLD + "%3Aroom"),
		"a room of the mod keeps its folder under the new id")
	_check(_read(ROOT + "/scenes/" + NEW + "%3Aroom/s3.json").contains(NEW + ":thing"), "and its slot names the new type")
	var prefs := _read(ROOT + "/scenes/prefs.json")
	_check(prefs.contains('"%s:room": "s3"' % NEW) and prefs.contains('"bedroom": "s1"') and not prefs.contains(OLD), "the last slot of each room is kept under the new room id")
	_check(int(out["room_dirs"]) == 1 and int(out["slots"]) == 3, "it says what it did: %s" % str(out))
	_check(not DirAccess.get_files_at(ROOT + "/scenes/bedroom").has("s1.json.moving"), "no half-written file is left")

	# Run again: it is done, and says so.
	_write(ROOT + "/scenes/bedroom/s4.json", '{"objects": [{"type": "%s:thing"}]}' % OLD)
	var again: Dictionary = LegacyIds.migrate(ROOT)
	_check(again["skipped"] and _read(ROOT + "/scenes/bedroom/s4.json").contains(OLD + ":thing"), "the second launch does nothing")


## A player who had both (the old mod still installed and used): the old folder is not merged into the new one.
func _leaves_two_populated_folders() -> void:
	_write(ROOT + "/mods/" + OLD + "/settings.json", '{"old": true}')
	_write(ROOT + "/mods/" + NEW + "/settings.json", '{"new": true}')
	var out: Dictionary = LegacyIds.migrate(ROOT)
	_check(not out["data_dir"] and _read(ROOT + "/mods/" + NEW + "/settings.json") == '{"new": true}' and _read(ROOT + "/mods/" + OLD + "/settings.json") == '{"old": true}',
		"two folders that both hold data are both left alone (%s)" % str(out))
	# An empty new folder (something made it first) gives way.
	_clean()
	_write(ROOT + "/mods/" + OLD + "/settings.json", '{"old": true}')
	DirAccess.make_dir_recursive_absolute(ROOT + "/mods/" + NEW)
	LegacyIds.migrate(ROOT)
	_check(_read(ROOT + "/mods/" + NEW + "/settings.json") == '{"old": true}', "an empty new folder gives way to the old one")


func _fresh_player() -> void:
	var out: Dictionary = LegacyIds.migrate(ROOT)
	_check(not out["skipped"] and not out["data_dir"] and int(out["slots"]) == 0 and int(out["room_dirs"]) == 0, "a player who never had the old mod: nothing to do, no error")
	_check(FileAccess.file_exists(ROOT + "/mods/" + NEW + "/" + LegacyIds.MARKER), "and the check is not made again")
