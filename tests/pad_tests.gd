## The lite Summoner (a teleport pad): registered through the game's own ModApi, built from its own parts, lit only while
## Synth is being teleported and dark again once they have stepped off it. A scene run (the Summoner is a pickable, which
## needs the game's autoloads):
##   godot --headless --path RetroXR res://mods/xargon.synth_rift/tests/pad_tests.tscn
extends Node

const PAD_SCENE := "res://mods/xargon.synth_rift/scenes/rift_pad.tscn"
const TUBE_SCENE := "res://mods/xargon.synth_rift/scenes/rift_summoner.tscn"
const IDLE := 0
const CHARGING := 1
const ARRIVING := 2
const OPEN := 3
const LEAVING := 4

var _cases := 0
var _failed := 0


func _check(ok: bool, what: String) -> void:
	_cases += 1
	if not ok:
		_failed += 1
		print("[rift-pad] FAIL ", what)


func _ready() -> void:
	_run.call_deferred()


func _glow(pad: Node) -> float:
	return float((pad.get("_pad_mat") as ShaderMaterial).get_shader_parameter("glow"))


## `seconds` of the pad's own tick, in the steps a frame has.
func _tick(pad: Node, seconds: float) -> void:
	for i in int(seconds / 0.05):
		pad.call("_pad_tick", 0.05)


func _run() -> void:
	var json: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://mods/xargon.synth_rift/mod.json"))
	var manifest := ModManifest.parse(json as Dictionary)
	_check(manifest.error.is_empty() and manifest.id == "xargon.synth_rift", "the manifest is valid and named xargon.synth_rift (%s)" % manifest.error)
	var api := ModApi.new(manifest, ModHooks.new(get_tree()))
	(load(manifest.entry) as GDScript).new().call("register", api)
	_check(not api.failed(), "it registers without a failure (%s)" % api.errors_text())
	for type in ["xargon.synth_rift:rift_summoner", "xargon.synth_rift:rift_pad"]:
		_check(ScenePersistence.is_mod_object(type) and load(ScenePersistence.mod_object_scene(type)) is PackedScene, "%s is registered and its scene loads" % type)
	var labels := []
	for item: Dictionary in SpawnCatalog.mod_spawnables():
		labels.append(item["label"])
	_check("Synthetic Heart Rift Pad (lite)" in labels and "Synthetic Heart Rift Summoner" in labels, "both are on the SPAWN menu")

	var tube := (load(TUBE_SCENE) as PackedScene).instantiate()
	add_child(tube)
	_check(not bool(tube.get("lite")) and tube.get("_pad_mat") == null and tube.get_node_or_null("Shell") != null and tube.get_node_or_null("Beam") != null,
		"the tube is as it was: not lite, a shell, a beam, no pad glass")
	tube.queue_free()

	var pad := (load(PAD_SCENE) as PackedScene).instantiate()
	add_child(pad)
	pad.set_process(false)
	await get_tree().process_frame
	_check(bool(pad.get("lite")) and pad.get("_pad_mat") is ShaderMaterial, "the pad scene is lite and holds the glass's material")
	for part in ["Ring", "BrassLine", "Studs", "Slots", "Glass", "Plinth", "Bracket", "SummonButton"]:
		_check(pad.get_node_or_null(part) != null, "the pad has its %s" % part)
	_check(pad.get_node_or_null("Shell") == null and pad.get_node_or_null("Hood") == null, "and none of the tube")
	var screen := pad.get_node("SummonButton") as VRButton
	_check(screen != null and not screen.require_trigger, "the screen is the button, touched like the tube's")
	var label := screen.get_node("Label") as Label3D
	_check(label.visible and label.text.contains("TOUCH TO SUMMON"), "its words are shown (%s)" % label.text.replace("\n", " / "))
	_check(screen.position.z > 0.2 and screen.position.z < 0.29 and absf(screen.position.x) < 0.01 and screen.transform.basis.y.z > 0.5 and screen.transform.basis.y.y > 0.5,
		"it sits on the ring's rim at the front and faces outward and up (%s)" % str(screen.position))
	_check(screen.get_node_or_null("ScreenGlass") != null and pad.get_node_or_null("PlinthCollision") != null, "a glass in it and a plinth that collides")
	var logo := pad.get_node_or_null("Glass/Logo") as MeshInstance3D
	_check(logo != null and (logo.material_override as StandardMaterial3D).albedo_texture != null and logo.position.y > 0.03 and logo.get_aabb().size.x > 0.15,
		"Synthetic Heart's logo lies on the middle of the glass, a picture and not a blank patch")
	_check(pad.get_node("Glass/Dome") is MeshInstance3D and pad.get_node("Glass/Dome").get_parent() != screen, "the disc is only glass, not the button")
	_check(((pad.get("_lamp_nodes") as Array).is_empty()) and (pad.get("_beam") as MeshInstance3D).mesh == null, "no lamp to colour and a beam that draws nothing")
	var bounds := (pad.get_node("Ring") as MeshInstance3D).get_aabb()
	_check(absf(bounds.size.x - 0.58) < 0.01 and bounds.size.y < 0.05, "it is 58 cm across and under 5 cm high (%s)" % str(bounds.size))
	_check(is_equal_approx((pad as RigidBody3D).center_of_mass.y, 0.01), "its weight is low, not at the tube's 35 cm")

	# Dark until Synth is on the way, alight while they cross, dark again once out.
	_check(_glow(pad) == 0.0, "idle: the glass is dark")
	_tick(pad, 1.0)
	_check(_glow(pad) == 0.0, "idle for a second: still dark")
	pad.set("_phase", CHARGING)
	pad.set("_charge_t", 1.4)
	_tick(pad, 0.5)
	_check(_glow(pad) > 0.3 and _glow(pad) < 1.0, "charging: it climbs (%.2f)" % _glow(pad))
	pad.set("_phase", ARRIVING)
	_tick(pad, 1.0)
	_check(is_equal_approx(_glow(pad), 1.0), "arriving: the whole glass is alight (%.2f)" % _glow(pad))
	pad.call("_flash")
	_tick(pad, 0.05)
	_check(_glow(pad) > 1.3, "the arrival throws a flash over it (%.2f)" % _glow(pad))
	_tick(pad, 1.0)
	_check(is_equal_approx(_glow(pad), 1.0), "and the flash dies away on its own (%.2f)" % _glow(pad))
	pad.set("_phase", OPEN)
	_tick(pad, 0.3)
	_check(_glow(pad) > 0.0 and _glow(pad) < 1.0, "open: it fades, it does not snap off (%.2f)" % _glow(pad))
	_tick(pad, 1.5)
	_check(_glow(pad) == 0.0, "open: dark once they are out")
	pad.set("_phase", LEAVING)
	_tick(pad, 1.0)
	_check(is_equal_approx(_glow(pad), 1.0), "sent back: it lights for the crossing home")
	pad.set("_phase", IDLE)
	_tick(pad, 2.0)
	_check(_glow(pad) == 0.0, "and is dark again when the rift is closed")
	pad.queue_free()
	await get_tree().process_frame
	print("[rift-pad] %d cases, %d failed" % [_cases, _failed])
	get_tree().quit(1 if _failed > 0 or _cases == 0 else 0)
