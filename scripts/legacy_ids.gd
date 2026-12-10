## LegacyIds -- the one-time move from the id this mod was published under (xenu.synth_rift) to xargon.synth_rift.
##
## An id is written into three places a player owns, so a rename that moved none of them would
## look like a mod that lost everything:
##   - user://mods/<id>/  the mod's settings, caches and logs (moved whole, never copied: a cache
##     can be gigabytes),
##   - user://scenes/**   the room slots name every object by its type string "<id>:<name>"
##     (ScenePersistence), and the slot FOLDERS and prefs.json name a mod's rooms by "<id>:<room>",
##   - user://mods.json   which mods are switched on. That one is the game's, never touched here:
##     the player switches the renamed mod on once.
##
## Nothing is deleted, and a slot is rewritten only when it names the old id (written whole beside
## it first, then moved over it). `base` is "user://" in the game; the test points it at a scratch
## folder. Runs once: a marker in the new data folder says so.
extends RefCounted

const OLD_ID := "xenu.synth_rift"
const NEW_ID := "xargon.synth_rift"
const MARKER := ".legacy_ids_done"


## Returns what it did: {"skipped": bool, "data_dir": bool, "room_dirs": int, "slots": int}.
static func migrate(base: String = "user://") -> Dictionary:
	var out := {"skipped": false, "data_dir": false, "room_dirs": 0, "slots": 0}
	var new_dir := base.path_join("mods").path_join(NEW_ID)
	if FileAccess.file_exists(new_dir.path_join(MARKER)):
		out["skipped"] = true
		return out
	out["data_dir"] = _move_data_dir(base)
	var scenes := base.path_join("scenes")
	out["room_dirs"] = _rename_room_dirs(scenes)
	out["slots"] = _rewrite_ids(scenes)
	DirAccess.make_dir_recursive_absolute(new_dir)
	var f := FileAccess.open(new_dir.path_join(MARKER), FileAccess.WRITE)
	if f == null:
		push_warning("[mod:%s] could not write %s: the move will be checked again next launch" % [NEW_ID, MARKER])
	else:
		f.store_string("moved from %s\n" % OLD_ID)
		f.close()
	if out["data_dir"] or int(out["room_dirs"]) > 0 or int(out["slots"]) > 0:
		print("[mod:%s] moved over from %s: data folder %s, %d room folder(s), %d slot file(s) rewritten" % [
			NEW_ID, OLD_ID, "moved" if out["data_dir"] else "untouched", out["room_dirs"], out["slots"]])
	return out


static func _move_data_dir(base: String) -> bool:
	var old_dir := base.path_join("mods").path_join(OLD_ID)
	var new_dir := base.path_join("mods").path_join(NEW_ID)
	if not DirAccess.dir_exists_absolute(old_dir):
		return false
	if DirAccess.dir_exists_absolute(new_dir):
		if not DirAccess.get_files_at(new_dir).is_empty() or not DirAccess.get_directories_at(new_dir).is_empty():
			print("[mod:%s] both %s and %s hold data: the old one stays where it is" % [NEW_ID, OLD_ID, NEW_ID])
			return false
		DirAccess.remove_absolute(new_dir)
	var err := DirAccess.rename_absolute(old_dir, new_dir)
	if err != OK:
		push_warning("[mod:%s] could not move %s to %s: %s" % [NEW_ID, old_dir, new_dir, error_string(err)])
		return false
	return true


## Room folders are named by the room id, with ':' written as %3A.
static func _rename_room_dirs(scenes: String) -> int:
	var moved := 0
	for name: String in DirAccess.get_directories_at(scenes):
		var rest := ""
		if name.begins_with(OLD_ID + "%3A") or name.begins_with(OLD_ID + ":"):
			rest = name.substr(OLD_ID.length())
		else:
			continue
		var target := scenes.path_join(NEW_ID + rest)
		if DirAccess.dir_exists_absolute(target):
			print("[mod:%s] room folder %s already exists: %s stays" % [NEW_ID, NEW_ID + rest, name])
			continue
		if DirAccess.rename_absolute(scenes.path_join(name), target) == OK:
			moved += 1
		else:
			push_warning("[mod:%s] could not rename room folder %s" % [NEW_ID, name])
	return moved


static func _rewrite_ids(dir: String) -> int:
	var changed := 0
	for file: String in DirAccess.get_files_at(dir):
		if file.get_extension() == "json" and _rewrite_file(dir.path_join(file)):
			changed += 1
	for sub: String in DirAccess.get_directories_at(dir):
		changed += _rewrite_ids(dir.path_join(sub))
	return changed


static func _rewrite_file(path: String) -> bool:
	var text := FileAccess.get_file_as_string(path)
	if not (text.contains(OLD_ID + ":") or text.contains("res://mods/" + OLD_ID + "/")):
		return false
	var fixed := text.replace(OLD_ID + ":", NEW_ID + ":").replace("res://mods/" + OLD_ID + "/", "res://mods/" + NEW_ID + "/")
	var tmp := path + ".moving"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_warning("[mod:%s] could not rewrite %s" % [NEW_ID, path])
		return false
	f.store_string(fixed)
	f.close()
	if DirAccess.rename_absolute(tmp, path) != OK:
		DirAccess.remove_absolute(tmp)
		push_warning("[mod:%s] could not replace %s" % [NEW_ID, path])
		return false
	return true
