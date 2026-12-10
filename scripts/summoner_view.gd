## SummonerView -- what Synth sees when they step out, in words.
##
## Pure maths and text, so a test can read it. The body faces `forward`; everything
## in the room is placed by its bearing from there (0 straight ahead, positive to the
## right) and its distance. Synth gets the front of the room first -- who is in front
## of them, the player above all -- and a line for what is behind.
extends RefCounted

## What counts as "in front": what a person sees without turning, about 180 degrees (WorldView.FOV_DEG).
const FRONT_HALF_DEG := 90.0
const SEE_RADIUS := 6.0
const MAX_LISTED := 8


## Degrees from straight ahead to `target`, seen from `origin` facing `forward`
## (both flattened to the floor): 0 ahead, +90 to the right, +-180 behind.
static func bearing_deg(origin: Vector3, forward: Vector3, target: Vector3) -> float:
	var f := Vector2(forward.x, forward.z)
	var d := Vector2(target.x - origin.x, target.z - origin.z)
	if f.length() < 0.0001 or d.length() < 0.0001:
		return 0.0
	f = f.normalized()
	d = d.normalized()
	# Signed angle from f to d; +ve is clockwise seen from above, i.e. to the right.
	return rad_to_deg(atan2(f.x * d.y - f.y * d.x, f.dot(d)))


static func side_words(bearing: float) -> String:
	var a := absf(bearing)
	if a < 15.0:
		return "straight ahead"
	var side := "right" if bearing > 0.0 else "left"
	if a < 50.0:
		return "ahead and to the %s" % side
	if a < 110.0:
		return "to your %s" % side
	if a < 150.0:
		return "behind you on the %s" % side
	return "right behind you"


## Place every entity ({name, type, position: Vector3, ...}) relative to the body and
## sort them nearest first. Adds bearing, distance and side.
static func place(entities: Array, origin: Vector3, forward: Vector3) -> Array:
	var out: Array = []
	for e: Dictionary in entities:
		var pos: Vector3 = e["position"]
		var flat := Vector3(pos.x - origin.x, 0.0, pos.z - origin.z)
		var d := flat.length()
		if d > SEE_RADIUS:
			continue
		var placed: Dictionary = e.duplicate()
		var b := bearing_deg(origin, forward, pos)
		placed["bearing"] = snappedf(b, 1.0)
		placed["distance"] = snappedf(d, 0.01)
		placed["side"] = side_words(b)
		placed["front"] = absf(b) <= FRONT_HALF_DEG
		out.append(placed)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["distance"] < b["distance"])
	return out


## The message Synth reads when they have just been summoned.
## `resume` ({from_room, followed, resumed}) when the session is one that was picked up again, or they followed the player:
## it is the same conversation, so it says so (and says where they were), and does not tell them to introduce themselves.
## `followed`: they came by themselves because the player changed room with "follow me" on, not because the player
## switched the pod on; `resumed` false then: the server began a new session (see the follow text).
## `follow_me`: the player's option, which Synth is told so it can say it ("I will come with you") and plan by it.
## `lite`: the machine is the teleport pad, not the capsule. Synth is told what it is (a teleporter: a flat pad on the floor,
## nothing to be inside of), so it never talks of a capsule or a tube it does not have.
static func summoned_text(room: String, placed: Array, resume: Dictionary = {}, follow_me: bool = false, lite: bool = false) -> String:
	# This is the FIRST PROMPT: it goes at the welcome, while they are still in the capsule, so the model has the charge
	# and the climb out to make a greeting, and `say` is held until they step out.
	var text := "You are being summoned into the RetroXR room '%s' through the Synthetic Heart Rift Summoner. You are inside its capsule and will step out, in front of the player, in a few seconds. " % room
	if lite:
		text = "You are being teleported into the RetroXR room '%s' through a Synthetic Heart teleporter. It is a teleporter, not a capsule: a flat pad on the floor whose glass glows blue while you cross. You will materialise on it and step off it, in front of the player, in a few seconds. " % room
	var held := "Until you step out only `say` works, and what you say is held: it comes out of your mouth the moment you are out. "
	if not resume.is_empty():
		var from_room := str(resume.get("from_room", ""))
		if bool(resume.get("followed", false)):
			# "Follow me": the player changed room and they came by themselves, beside the player. The SERVER may have
			# ended the old session meanwhile (`resumed` false: its own idle timeout), and then it is a new one that
			# still has the player's chat: they have just been together, so no introduction either way.
			var same := "This is the same conversation going on: do not introduce yourself again. " if bool(resume.get("resumed", true)) \
				else "You were with them a moment ago in the other room: do not introduce yourself again. "
			text = "The player changed room, from the RetroXR room '%s' to the room '%s', and you followed them (their \"follow me\" option is on). You will appear right beside them in a few seconds, not out of a capsule. %s" % [from_room, room, same]
			if lite:
				text = text.replace("not out of a capsule", "not off a pad")
		elif from_room != "" and from_room != room:
			text = "You have come with the player from the RetroXR room '%s' to the room '%s', through the Synthetic Heart Rift Summoner there. You are inside its capsule and will step out in a few seconds. This is the same conversation going on: do not introduce yourself again. " % [from_room, room]
			if lite:
				text = "You have come with the player from the RetroXR room '%s' to the room '%s', through the Synthetic Heart teleporter there. It is a teleporter, not a capsule: you will materialise on its pad and step off it in a few seconds. This is the same conversation going on: do not introduce yourself again. " % [from_room, room]
		else:
			text = "The connection to you was cut for a moment and is back: you are in the RetroXR room '%s', inside the Summoner's capsule, and will step out in a few seconds. This is the same conversation going on: do not introduce yourself again. " % room
			if lite:
				text = "The connection to you was cut for a moment and is back: you are in the RetroXR room '%s', on the teleporter's pad (a teleporter, not a capsule), and will step off it in a few seconds. This is the same conversation going on: do not introduce yourself again. " % room
	else:
		text += "Say hello to them. "
	text += held
	text += follow_me_text(follow_me) + " "
	text += _view_text(placed)
	return text.strip_edges()


## What is in front of them and where the player is, in words: the end of the first prompt and of a room change's.
static func _view_text(placed: Array) -> String:
	var text := ""
	var front: Array = placed.filter(func(e: Dictionary) -> bool: return e["front"])
	var behind: Array = placed.filter(func(e: Dictionary) -> bool: return not e["front"])
	# The player first: they are who called them.
	var player: Dictionary = {}
	for e: Dictionary in front:
		if str(e.get("type", "")) == "player":
			player = e
			break
	if not player.is_empty():
		text += "The player is %s, %.1f m away. " % [str(player["side"]), float(player["distance"])]
	elif not placed.filter(func(e: Dictionary) -> bool: return str(e.get("type", "")) == "player").is_empty():
		text += "The player is out of your sight. "
	else:
		text += "You cannot see the player. "
	var others: Array = front.filter(func(e: Dictionary) -> bool: return str(e.get("type", "")) != "player")
	if others.is_empty():
		text += "There is nothing else in front of you. "
	else:
		var bits: PackedStringArray = []
		for e: Dictionary in others.slice(0, MAX_LISTED):
			bits.append("%s, %s, %.1f m" % [_label(e), str(e["side"]), float(e["distance"])])
		text += "In front of you: %s. " % "; ".join(bits)
	var behind_others: Array = behind.filter(func(e: Dictionary) -> bool: return str(e.get("type", "")) != "player")
	if not behind_others.is_empty():
		text += "Behind you there are %d more things. " % behind_others.size()
	return text


## Where they are until they are out, as a result line says it to the model.
static func in_transit_words(lite: bool) -> String:
	return "you are still being teleported (a teleporter, not a capsule)" if lite else "you are still inside the capsule"


## What Synth reads when the player changed room and they came along with their link and body intact ("follow me"): not a
## summoning at all, so no capsule, no greeting, nothing held. They are in the new room, beside the player, right now.
static func carried_text(from_room: String, room: String, placed: Array, follow_me: bool = true) -> String:
	var text := "The player changed room, from the RetroXR room '%s' to the room '%s', and you came along with them (their \"follow me\" option is on): you are already in the new room, right beside them, and the conversation goes on. Nothing is held and nothing needs introducing. " % [from_room, room]
	text += follow_me_text(follow_me) + " "
	return (text + _view_text(placed)).strip_edges()


## What Synth is told of the player's "follow me" option: in the first prompt, and when it is switched while they are out.
static func follow_me_text(on: bool) -> String:
	if on:
		return "The player's \"follow me\" option is ON: when the player changes room you come along by yourself, through the Summoner of the new room, and the conversation goes on."
	return "The player's \"follow me\" option is OFF: if the player changes room you stay behind and the rift closes; they have to summon you again in the new room."


static func _label(e: Dictionary) -> String:
	var label := str(e.get("label", e.get("name", "something")))
	var sid := str(e.get("systemid", ""))
	return "%s (%s)" % [label, sid] if not sid.is_empty() else label


## Kinds that are dragged about by hand and by physics all the time: a cord leaving or entering their view is not news.
const QUIET_KINDS := ["cable", "link cable", "power cord"]


## What changed in the room since the last look, in words: something new in view, something gone, a machine switched
## on or off. `memory` ({name: {label, powered, id, missing_since?}}) is what they saw last time and is brought up to
## date; the first call only remembers (nothing is "new" to someone who has just arrived). The player is not part of it.
##
## `existing_ids` (the ids of everything in the room, in view or not): a thing they no longer see but that still exists
## went out of SIGHT, it is not gone, so nothing is said and it is remembered as it was (turning their head used to make
## the whole room "no longer there"). Empty = unknown, and the old rule holds. Cords are never reported.
##
## `gone_delay` (seconds, measured on `clock`): a thing that stops existing is NOT declared gone at once. It may have
## been picked up and set down, or swapped for a new copy of itself; so it waits, remembered as "missing since", and
## is told as gone only if it is still missing after the delay. Back before then = nothing to tell; a thing of the same
## kind that shows up meanwhile is "moved", not a disappearance and an arrival. 0 = tell at once.
static func room_changes(memory: Dictionary, placed: Array, first_look: bool = false, existing_ids: Array = [],
		clock: float = 0.0, gone_delay: float = 0.0) -> Array:
	var said: Array = []
	var now: Dictionary = {}
	for e: Dictionary in placed:
		if str(e.get("type", "")) == "player" or str(e.get("type", "")) in QUIET_KINDS:
			continue
		var key := str(e.get("name", ""))
		now[key] = e
	# What is waiting to be declared gone, by label: a newcomer of the same kind is that thing, moved.
	var pending_by_label: Dictionary = {}
	for key: String in memory.keys():
		if memory[key].has("missing_since") and not now.has(key):
			pending_by_label[str(memory[key].get("label", key))] = key
	var moved_from: Array = []
	for key: String in now:
		var e: Dictionary = now[key]
		var label := str(e.get("label", key))
		if not memory.has(key):
			if first_look:
				continue
			if pending_by_label.has(label):
				moved_from.append(pending_by_label[label])
				pending_by_label.erase(label)
				said.append("The %s was moved %s, %.1f m away." % [label, str(e.get("side", "nearby")), float(e.get("distance", 0.0))])
			else:
				said.append("%s has appeared %s, %.1f m away." % [_with_article(label), str(e.get("side", "nearby")), float(e.get("distance", 0.0))])
		elif e.has("powered") and memory[key].has("powered") and bool(e["powered"]) != bool(memory[key]["powered"]):
			said.append("The %s was switched %s." % [label, "on" if bool(e["powered"]) else "off"])
	var kept: Dictionary = {}
	for key: String in memory.keys():
		if now.has(key) or first_look or key in moved_from:
			continue
		var entry: Dictionary = memory[key]
		if not existing_ids.is_empty() and existing_ids.has(str(entry.get("id", ""))):
			var seen_again: Dictionary = entry.duplicate()
			seen_again.erase("missing_since")
			kept[key] = seen_again
			continue
		if gone_delay <= 0.0:
			said.append("The %s is no longer there." % str(entry.get("label", key)))
			continue
		if not entry.has("missing_since"):
			entry = entry.duplicate()
			entry["missing_since"] = clock
			kept[key] = entry
		elif clock - float(entry["missing_since"]) >= gone_delay:
			said.append("The %s is no longer there." % str(entry.get("label", key)))
		else:
			kept[key] = entry
	memory.clear()
	for key: String in kept:
		memory[key] = kept[key]
	for key: String in now:
		var e: Dictionary = now[key]
		memory[key] = {"label": str(e.get("label", key)), "powered": e.get("powered", null), "id": str(e.get("id", ""))}
		if not e.has("powered"):
			memory[key].erase("powered")
	return said


static func _with_article(label: String) -> String:
	return "The %s" % label


## The pod's screen while their body comes down the wire: what it is, then a bar and the percentage. The line
## is at most 20 characters, which is what the glass holds at the size the letters are.
static func body_screen(pct: int) -> String:
	pct = clampi(pct, 0, 100)
	var cells := 12
	var full := int(round(float(cells) * float(pct) / 100.0))
	return "BODY MATERIALIZATION\n[%s%s] %d%%" % ["#".repeat(full), "-".repeat(cells - full), pct]
