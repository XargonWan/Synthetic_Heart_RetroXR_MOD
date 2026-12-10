## RiftProtocol — the frames spoken with Synthetic Heart over the rift socket.
##
## Pure: no nodes, no network, so the tests can read it. The same protocol is
## documented from Synth's side in extensions/retroxr/guide.md (official plugins repository).
##
##   mod -> synth   hello / event / state / action_result / request_assets / audio
##   synth -> mod   welcome / action / assets / transcript / error
extends RefCounted

const PROTOCOL := 1
## Where a server with the RetroXR extension (it needs the VRM renderer extension too) answers.
const SOCKET_PATH := "/x/official/retroxr/ws/rift"
## Where a server with the older built-in Rift Vessel plugin answers. The frames are the same on both.
const LEGACY_SOCKET_PATH := "/api/vessel/retroxr/ws"

## Verbs Synth may ask for. Anything else is answered "unknown_verb": the body
## never plays, and nothing here writes input to a console.
const CORE_VERBS: Array[String] = ["say", "move", "look", "use", "follow", "unfollow", "status",
	# One thing put into or onto another (a cartridge in a console). Opt-in on the server: a world must declare it.
	"combine"]
const WORLD_VERBS: Array[String] = [
	"look_at", "touch", "pick_up", "put_down", "hand_over", "sit", "emote", "inspect",
	# What they do on their own once asked; the result comes later, as an event (SynthRoutines).
	"search", "explore", "watch", "bring", "stop",
	# Working a machine: switch it on or off, volume, rewind, eject, a cartridge or tape put in. Never a game (SynthUse).
	"operate",
]
## Verbs only the CORE sends, to build a walk (plugins/rift_vessel/exploration.py): `survey` answers what can be walked to,
## what is out of sight and what is in the way; `look_around` turns on the spot and names what comes into view. The model is
## never offered them (Synth's connector does not list them) and never asks for them; they are accepted here all the same.
const INTERNAL_VERBS: Array[String] = ["survey", "look_around"]
## Animations RetroXR will ask the skin for (the body is idle until it has them).
const WANTED_ANIMATIONS: Array[String] = ["idle", "walk", "turn_left", "turn_right", "talk", "think", "greet", "write", "computer", "touch", "sit", "gaming", "crouch", "give"]


## What this mod can really carry out. Synth is shown ONLY these (the hello says so): a verb they are
## offered and the body cannot do is a turn wasted on an error, which is how the first session went.
## Add a verb here when SynthBody.act does it, and not before.
const IMPLEMENTED_VERBS: Array[String] = [
	"say", "move", "look", "status", "follow", "unfollow", "look_at", "inspect", "emote",
	"search", "explore", "watch", "pick_up", "put_down", "hand_over", "bring", "stop", "operate", "combine",
	"survey", "look_around",
]


static func is_known_verb(verb: String) -> bool:
	return CORE_VERBS.has(verb) or WORLD_VERBS.has(verb) or INTERNAL_VERBS.has(verb)


## "http://host:8080", "https://host", "ws://host:8080/" or a bare "host:8080"
## all name the same server. Returns the full socket URL, token included.
static func socket_url(server: String, token: String = "", legacy: bool = false) -> String:
	var s := server.strip_edges()
	if s.is_empty():
		return ""
	var secure := false
	if s.begins_with("https://") or s.begins_with("wss://"):
		secure = true
		s = s.substr(s.find("://") + 3)
	elif s.contains("://"):
		s = s.substr(s.find("://") + 3)
	s = s.rstrip("/")
	if s.contains("/"):
		s = s.substr(0, s.find("/"))
	if s.is_empty():
		return ""
	var url := ("wss://" if secure else "ws://") + s + (LEGACY_SOCKET_PATH if legacy else SOCKET_PATH)
	if not token.is_empty():
		url += "?token=" + token.uri_encode()
	return url


## The two ways in, the one to try first and the one to fall back to: the extension's route and the older plugin's, in the
## order `legacy_first` asks (a server that only had the old one answered it last time). Empty strings when there is no address.
static func socket_urls(server: String, token: String = "", legacy_first: bool = false) -> Array:
	var current := socket_url(server, token, false)
	var old := socket_url(server, token, true)
	if current.is_empty():
		return ["", ""]
	return [old, current] if legacy_first else [current, old]


## Where the same server answers plain requests: "https://host:8000/" or "wss://host:8000" ->
## "https://host:8000"; "host:8080", "http://host:8080" or "ws://host:8080" -> "http://host:8080".
static func http_base(server: String) -> String:
	var s := server.strip_edges()
	if s.is_empty():
		return ""
	var secure := s.begins_with("https://") or s.begins_with("wss://")
	if s.contains("://"):
		s = s.substr(s.find("://") + 3)
	s = s.rstrip("/")
	if s.contains("/"):
		s = s.substr(0, s.find("/"))
	return ("https://" if secure else "http://") + s if not s.is_empty() else ""


## Where their face map (persona.json) may be, best first: the one the server names, then beside the model, then in their
## skin's folder. A model served from /avatars/ has none beside it (the 404 that left their face on the wrong names).
static func persona_urls(assets: Dictionary, model_url: String) -> Array:
	var urls: Array = []
	var named: Variant = assets.get("persona")
	if named is Dictionary and not str((named as Dictionary).get("url", "")).is_empty():
		urls.append(str((named as Dictionary)["url"]))
	if not model_url.is_empty():
		urls.append(model_url.get_base_dir() + "/persona.json")
	var skin := str(assets.get("skin", ""))
	if not skin.is_empty():
		urls.append("/skins/%s/persona.json" % skin)
	var seen: Array = []
	for u: Variant in urls:
		if not seen.has(u):
			seen.append(u)
	return seen


## A path with each segment percent-encoded and the slashes kept: "/skins/My Skin/a b.fbx".
static func encode_path(path: String) -> String:
	var parts := path.split("/")
	var out: PackedStringArray = []
	for part: String in parts:
		out.append(part.uri_encode())
	return "/".join(out)


## The host part of a socket URL ("wss://synth.local:8000/x?t=1" -> "synth.local").
static func host_of(url: String) -> String:
	var s := url
	if s.contains("://"):
		s = s.substr(s.find("://") + 3)
	for stop: String in ["/", "?", "#"]:
		if s.contains(stop):
			s = s.substr(0, s.find(stop))
	if s.begins_with("["):  # [::1]:8000
		return s.substr(1, maxi(s.find("]") - 1, 0))
	if s.contains(":"):
		s = s.substr(0, s.find(":"))
	return s


## A machine on this one or this network: loopback, a private range, a link-local address,
## `.local`, or a bare name with no dot. No public authority signs a certificate for any of
## these, so a Synth there serves a self-signed one.
static func is_private_host(host: String) -> bool:
	var h := host.to_lower()
	if h.is_empty():
		return false
	if h == "localhost" or h == "::1" or h.ends_with(".local") or h.ends_with(".lan") or h.ends_with(".home.arpa"):
		return true
	if not h.contains(".") and not h.contains(":"):
		return true
	var parts := h.split(".")
	var numeric := parts.size() == 4
	for part: String in parts:
		numeric = numeric and part.is_valid_int()
	if numeric:
		var a := int(parts[0])
		var b := int(parts[1])
		return a == 127 or a == 10 or (a == 192 and b == 168) or (a == 172 and b >= 16 and b <= 31) \
			or (a == 169 and b == 254)
	return h.begins_with("fe80:") or h.begins_with("fc") or h.begins_with("fd")


## Whether to accept a certificate nobody vouches for: a wss:// socket to a local or private
## address. A public host is verified like any other, so a password never goes to a stranger.
static func trusts_unverified_tls(url: String) -> bool:
	return url.begins_with("wss://") and is_private_host(host_of(url))


## `follow_me`: the player's "follow me" option. It is told to Synth twice, so it can say it in the prompt without a server
## change: as a `follow_me` entry of `capabilities` (which the Rift Vessel already hands the model) and as this field.
static func hello(room: String, capabilities: Array, animations: Array, mod_version: String,
		resume: String = "", follow_me: bool = false) -> Dictionary:
	var caps := capabilities.duplicate()
	if follow_me and not caps.has("follow_me"):
		caps.append("follow_me")
	var frame := _hello_frame(room, caps, animations, mod_version)
	frame["follow_me"] = follow_me
	# Welcomed before and the socket dropped (a room change, a lost network): name the session to pick it up.
	if not resume.is_empty():
		frame["resume"] = resume
	return frame


static func _hello_frame(room: String, capabilities: Array, animations: Array, mod_version: String) -> Dictionary:
	return {
		"verbs": IMPLEMENTED_VERBS,
		"type": "hello",
		"protocol": PROTOCOL,
		"room": room,
		"mod_version": mod_version,
		"capabilities": capabilities,
		"animations": animations,
		# The first prompt (`summoned`) goes at the welcome, not once they are out: the server then waits for an `out` frame
		# to end the introduction, and the mod holds what is said until then.
		"early_summon": true,
	}


static func event(event_type: String, summary: String, actor: String = "",
		salience: float = -1.0, data: Dictionary = {}) -> Dictionary:
	var frame: Dictionary = {"type": "event", "event_type": event_type, "summary": summary, "data": data}
	if not actor.is_empty():
		frame["actor"] = actor
	if salience >= 0.0:
		frame["salience"] = salience
	return frame


static func state(position: Vector3, holding: String, extra: Dictionary) -> Dictionary:
	return {
		"type": "state",
		"state": {"position": vec(position), "holding": holding, "extra": extra},
	}


## What the body is doing, for the `state` frame's `extra.body`: the server holds its next "what do you want to do?"
## until `settled`, so a beat never lands on an action still playing nor waits long after it ended. Older servers
## ignore the field, and a server that does not get it counts the body as settled.
static func body_status(settled: bool, busy: bool, speaking: bool) -> Dictionary:
	return {"settled": settled, "busy": busy, "speaking": speaking}


static func result(id: int, ok: bool, detail: String = "", data: Dictionary = {}) -> Dictionary:
	return {"type": "action_result", "id": id, "ok": ok, "detail": detail, "data": data}


## A clip of the player's voice (`wav` bytes) for Synth to hear. `id` comes back on the `transcript` frame.
## The base64 text of a long clip is large: callers cap the length (VoiceRecorder.MAX_SECONDS).
static func audio(id: int, wav: PackedByteArray, actor: String = "player") -> Dictionary:
	return {"type": "audio", "id": id, "format": "wav", "data": Marshalls.raw_to_base64(wav), "actor": actor}


static func request_assets(animations: Array) -> Dictionary:
	return {"type": "request_assets", "animations": animations}


static func vec(v: Vector3) -> Dictionary:
	return {"x": snappedf(v.x, 0.01), "y": snappedf(v.y, 0.01), "z": snappedf(v.z, 0.01)}


## A frame from the wire, or {} when it is not one (not JSON, not an object, no type).
static func parse(text: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		return {}
	var frame: Dictionary = parsed
	if not (frame.get("type") is String) or String(frame["type"]).is_empty():
		return {}
	return frame


## A point Synth named in a payload: {x,y,z} (or "x,y,z") -> Vector3, otherwise null.
static func point_of(payload: Dictionary) -> Variant:
	var src: Variant = payload.get("position", payload)
	if src is Dictionary:
		var d: Dictionary = src
		if d.has("x") and d.has("z"):
			return Vector3(float(d["x"]), float(d.get("y", 0.0)), float(d["z"]))
	var target: Variant = payload.get("target")
	if target is String:
		var parts := String(target).split(",")
		if parts.size() == 3 and String(parts[0]).is_valid_float() and String(parts[2]).is_valid_float():
			return Vector3(float(parts[0]), float(parts[1]), float(parts[2]))
	return null
