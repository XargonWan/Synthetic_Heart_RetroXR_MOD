## Photographs the lite pad: dark when idle, alight while Synth crosses (charging, arriving), going out once open. WINDOWED, never
## --headless (the dummy renderer returns a correctly sized blank picture).
##
##   OUT=/some/folder godot --path RetroXR --resolution 640x480 --position 20,20 \
##       res://mods/xargon.synth_rift/tests/pad_render_probe.tscn
extends Node

const SCENE := "res://mods/xargon.synth_rift/scenes/rift_pad.tscn"

var _summoner: Node = null
var _cam: Camera3D = null


func _ready() -> void:
	for o in LoadingOverlay.owners():
		LoadingOverlay.end(o)
	LoadingOverlay.suspend()
	var out := OS.get_environment("OUT")
	if out.is_empty():
		out = "user://pad"
	DirAccess.make_dir_recursive_absolute(out)

	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(10, 10)
	ground.mesh = plane
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.32, 0.30, 0.28)
	ground.material_override = gm
	add_child(ground)

	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.12, 0.12, 0.14)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.55, 0.57, 0.65)
	e.ambient_light_energy = 0.8
	e.glow_enabled = true
	env.environment = e
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -35, 0)
	sun.light_energy = 1.1
	add_child(sun)
	if not OS.get_environment("DARK").is_empty():
		# A dim room like the one in a headset: no sun, almost no ambient, one weak lamp, two walls in a corner behind.
		sun.visible = false
		e.ambient_light_energy = 0.03
		e.background_color = Color(0.02, 0.02, 0.025)
		e.glow_enabled = false
		gm.albedo_color = Color(0.12, 0.05, 0.05)
		var lamp := OmniLight3D.new()
		lamp.position = Vector3(1.8, 2.3, 1.8)
		lamp.light_energy = 0.7
		lamp.omni_range = 7.0
		lamp.shadow_enabled = true
		add_child(lamp)
		for wall: Vector3 in [Vector3(0, 1.2, -0.7), Vector3(-0.7, 1.2, 0)]:
			var w := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(4.0, 2.4, 0.1) if wall.z != 0.0 else Vector3(0.1, 2.4, 4.0)
			w.mesh = bm
			var wmat := StandardMaterial3D.new()
			wmat.albedo_color = Color(0.2, 0.2, 0.22)
			w.material_override = wmat
			w.position = wall
			add_child(w)

	_summoner = (load(SCENE) as PackedScene).instantiate()
	add_child(_summoner)
	_summoner.position = Vector3(0, 0, 0)
	_summoner.freeze = true
	# A person's size next to it: 1.7 m, on the +Z side where the front is.
	var person := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = 0.22
	cap.height = 1.7
	person.mesh = cap
	person.position = Vector3(0.9, 0.85, 0.9)
	add_child(person)

	_cam = Camera3D.new()
	_cam.fov = 45
	add_child(_cam)
	_cam.current = true

	var from := Vector3(0.0, 0.85, 1.25)
	var at := Vector3(0, 0.02, 0)
	await _shoot(out, "0_idle_dark", from, at)
	# Charging: the glass climbs as the charge does.
	_summoner.charge_seconds = 2.8
	_summoner._phase = 1
	_summoner._charge_t = 1.4
	await _settle(0.6)
	await _shoot(out, "1_charging_half", from, at)
	_summoner._charge_t = 2.7
	await _settle(0.6)
	await _shoot(out, "2_charging_full", from, at)
	# Arriving: the whole glass, and the flash of Synth materialising.
	_summoner._phase = 2
	_summoner._flash()
	await _settle(0.05)
	await _shoot(out, "3_arrival_flash", from, at)
	await _settle(0.8)
	await _shoot(out, "4_arriving_alight", from, at)
	# Out: it goes dark by itself.
	_summoner._phase = 3
	await _settle(0.5)
	await _shoot(out, "5_open_fading", from, at)
	await _settle(2.0)
	await _shoot(out, "6_open_dark", from, at)
	print("[probe] glow at the end: %.3f" % _summoner._pad_glow)
	# From the side and from above, to read the ring.
	_summoner._phase = 2
	await _settle(1.0)
	await _shoot(out, "7_side", Vector3(0.9, 0.12, 0.9), at)
	await _shoot(out, "8_top", Vector3(0.0, 1.6, 0.25), at)
	get_tree().quit(0)


## Let `seconds` of the pad's own ticks pass.
func _settle(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _shoot(out: String, shot: String, from: Vector3, at: Vector3) -> void:
	_cam.position = from
	_cam.look_at(at)
	for i in 3:
		await get_tree().process_frame
	var img := get_viewport().get_texture().get_image()
	var path := "%s/%s.png" % [out, shot]
	img.save_png(path)
	print("[probe] %s %s (%dx%d)" % [shot, path, img.get_width(), img.get_height()])
