## SummonerPad -- the "lite" Rift Summoner: a teleport pad lying on the floor.
##
## The big Summoner is a capsule a person fits in. This is the same machine without the tube: a dark metal
## ring with brass studs and a thin brass line, round a disc that is dark glass until Synth is being
## teleported, glows cloudy blue while they cross, and goes dark again once they have stepped off it. About half the
## base of the tube (R_OUT 0.29 m against 0.57 m). The origin is on the floor, in the middle.
##
## It builds the SAME contract as SummonerModel (lamp, beam, beam_mat, button, screen_mat, screen_label) so the Summoner
## runs it with one switch and no second code path, plus `pad_mat`, the glass the Summoner lights. What the pad has no
## use for is there and draws nothing: the beam has no mesh. The button is the SCREEN, the tube's own: a small display on the
## rim of the ring, looking out and tilted up to a person standing in front (a fingertip over it, or a click on a desktop). The disc is
## only glass: it lights while Synth crosses and is dark otherwise, and nothing on it is touched. The screen sits on the ring's
## rim at the front, looking outward.
##
## Everything is a DIRECT child of the host, because PickableHighlight outlines its parent's direct MeshInstance3D children
## (the glass is under the button, so it is not outlined: the ring is).
extends RefCounted

const SummonerModel := preload("res://mods/xargon.synth_rift/scripts/summoner_model.gd")

const R_OUT := 0.29
const R_RING_IN := 0.226
const RING_H := 0.030
## The glass is a shallow dome, so light and highlights run off it like the picture.
const DOME_H := 0.012
const GLASS_R := 0.226
const FLOOR_Y := 0.0
## What the pad lies on: floor to the top of the dome, in metres.
const TOTAL_HEIGHT := RING_H + DOME_H

const RING_COLOR := Color(0.26, 0.27, 0.285)
const BRASS_COLOR := Color(0.72, 0.5, 0.18)
const SLOT_COLOR := Color(0.05, 0.05, 0.055)
const STUDS := 6
const SLOTS := 3

## Synthetic Heart's logo, lying in the middle of the glass: the cyan-only picture of the tube's flanks, added over the glass (so
## black is nothing), a side across. It is lit by itself, dark glass or alight, like the trim.
const LOGO_SIZE := 0.17
## Its colour is the picture's own cyan, a little under full so it reads as a standby light and does not drown in the blue.
const LOGO_TINT := Color(0.8, 0.8, 0.8)

## The screen is the tube's (12 x 7 cm), set on the rim of the ring at the pad's front (+Z, like the tube's), its face looking
## out over the edge and tilted up toward a person standing in front.
const SCREEN_SIZE := Vector2(0.12, 0.07)
const SCREEN_TILT_DEG := 40.0
## Its middle: over the ring's band, its lower edge just above the ring's top.
const SCREEN_Z := R_OUT - 0.04
const SCREEN_Y := RING_H + 0.042

const GLASS_SHADER := """shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx;

// 0 = dark glass, 1 = the whole disc alight; above 1 is the flash of an arrival.
uniform float glow = 0.0;
uniform vec3 deep_blue : source_color = vec3(0.18, 0.52, 1.0);
uniform vec3 pale : source_color = vec3(0.86, 0.96, 1.0);

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash(i);
	float b = hash(i + vec2(1.0, 0.0));
	float c = hash(i + vec2(0.0, 1.0));
	float d = hash(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float cloud(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * vnoise(p);
		p = p * 2.03 + vec2(17.1, 9.2);
		a *= 0.5;
	}
	return v;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = clamp(length(p), 0.0, 1.0);
	float n = cloud(p * 2.2 + vec2(TIME * 0.07, -TIME * 0.05));
	float m = cloud(p * 3.1 - vec2(TIME * 0.04, TIME * 0.06));
	float body = clamp(n * 0.7 + m * 0.5, 0.0, 1.0);
	// Brighter toward the middle, like the picture; a little darker at the rim so the ring reads.
	float core = clamp(1.0 - r, 0.0, 1.0);
	vec3 lit = mix(deep_blue, pale, clamp(core * core * 1.4 + body * 0.35, 0.0, 1.0));
	vec3 dark = vec3(0.012, 0.02, 0.03) + vec3(0.0, 0.01, 0.02) * body;
	float g = clamp(glow, 0.0, 1.0);
	ALBEDO = mix(dark, lit * 0.35, g);
	EMISSION = lit * (0.55 + 0.7 * body) * glow * (1.0 - 0.25 * r);
	ROUGHNESS = mix(0.15, 0.6, g);
	SPECULAR = 0.6;
}
"""


## Build every part under `host`. Returns the Summoner's contract (see SummonerModel.build) and `pad_mat`.
static func build(host: Node3D) -> Dictionary:
	var ring_mat := StandardMaterial3D.new()
	ring_mat.albedo_color = RING_COLOR
	ring_mat.metallic = 0.45
	ring_mat.roughness = 0.55
	ring_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var brass_mat := StandardMaterial3D.new()
	brass_mat.albedo_color = BRASS_COLOR
	brass_mat.metallic = 0.85
	brass_mat.roughness = 0.35
	var slot_mat := StandardMaterial3D.new()
	slot_mat.albedo_color = SLOT_COLOR
	slot_mat.roughness = 0.8

	# The ring: a bevelled band, stepped down toward the glass.
	var ring_profile := PackedVector2Array([
		Vector2(R_OUT, 0.0), Vector2(R_OUT, 0.016), Vector2(R_OUT - 0.012, RING_H),
		Vector2(R_RING_IN + 0.010, RING_H), Vector2(R_RING_IN, RING_H - 0.008), Vector2(R_RING_IN, 0.0)])
	_part(host, "Ring", _lathe(ring_profile, Vector2((R_OUT + R_RING_IN) * 0.5, RING_H * 0.5)), ring_mat)
	# The brass line between ring and glass, and the studs and dark slots set in the ring.
	var line_profile := PackedVector2Array([
		Vector2(R_RING_IN + 0.012, RING_H), Vector2(R_RING_IN + 0.012, RING_H + 0.002),
		Vector2(R_RING_IN + 0.016, RING_H + 0.002), Vector2(R_RING_IN + 0.016, RING_H)])
	_part(host, "BrassLine", _lathe(line_profile, Vector2(R_RING_IN + 0.014, RING_H)), brass_mat)
	_part(host, "Studs", _studs(), brass_mat)
	_part(host, "Slots", _slots(), slot_mat)

	# The glass: a shallow dome in a shader of its own.
	var pad_mat := ShaderMaterial.new()
	var shader := Shader.new()
	shader.code = GLASS_SHADER
	pad_mat.shader = shader
	pad_mat.set_shader_parameter("glow", 0.0)
	_glass(host, pad_mat)
	var screen_mat := StandardMaterial3D.new()
	screen_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	screen_mat.albedo_color = Color(0.9, 0.15, 0.1)
	var button := _screen(host, ring_mat, screen_mat)

	# What the Summoner drives and the pad does not use: a beam that draws nothing.
	var beam_mat := StandardMaterial3D.new()
	beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	beam_mat.albedo_color = Color(0.4, 1.0, 0.7, 0.0)
	var beam := MeshInstance3D.new()
	beam.name = "Beam"
	beam.visible = false
	host.add_child(beam)
	return {"lamp": [] as Array[MeshInstance3D], "beam": beam, "beam_mat": beam_mat,
		"button": button, "screen_mat": screen_mat, "screen_label": button.get_node("Label"), "pad_mat": pad_mat}


## The disc's glass, under a plain node so PickableHighlight (which outlines its parent's direct meshes) outlines the ring and
## not the glass. It takes no touch: the screen is the button.
static func _glass(host: Node3D, glass_mat: Material) -> void:
	var holder := Node3D.new()
	holder.name = "Glass"
	host.add_child(holder)
	var cap := MeshInstance3D.new()
	cap.name = "Dome"
	cap.mesh = _dome()
	cap.material_override = glass_mat
	cap.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(cap)
	_logo(holder)


## The logo as a flat patch just above the middle of the dome. Read from the pack at run time like the tube's; without the picture
## the glass is bare and the pad works as ever. The top of the picture points away from a person standing in front (-Z).
static func _logo(holder: Node3D) -> void:
	var tex := SummonerModel.load_png_texture(SummonerModel.LOGO_GLOW_PATH)
	if tex == null:
		return
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_texture = tex
	mat.albedo_color = LOGO_TINT
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mat.render_priority = 1
	var quad := PlaneMesh.new()
	quad.size = Vector2(LOGO_SIZE, LOGO_SIZE)
	var patch := MeshInstance3D.new()
	patch.name = "Logo"
	patch.mesh = quad
	patch.material_override = mat
	patch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	patch.position = Vector3(0.0, RING_H - 0.004 + DOME_H + 0.0015, 0.0)
	holder.add_child(patch)


## Where the screen's face points: out over the edge (+Z), tilted up.
static func screen_normal() -> Vector3:
	var up := deg_to_rad(SCREEN_TILT_DEG)
	return Vector3(0.0, sin(up), cos(up))


## The tube's screen on the ring's rim: a VRButton whose +Y is the face (a fingertip over it in VR, the reticle's click
## on a desktop), a dark glass with scanlines inset in the backlit cap, and the words the Summoner writes ("SUMMON", the
## stage it is at). The block under it carries a box of collision, so a thing set down on the ring does not pass through it.
static func _screen(host: Node3D, plinth_mat: Material, screen_mat: Material) -> Area3D:
	var n := screen_normal()
	var tangent := Vector3.RIGHT
	var basis := Basis(tangent, n, tangent.cross(n))
	var at := Vector3(0.0, SCREEN_Y, SCREEN_Z)

	# A low block on the ring under the screen, and the bracket the glass sits in.
	var plinth := _part(host, "Plinth", _box(Vector3(SCREEN_SIZE.x + 0.01, 0.03, 0.05)), plinth_mat,
		Vector3(0.0, RING_H + 0.015, SCREEN_Z))
	var bracket := _part(host, "Bracket", _box(Vector3(SCREEN_SIZE.x + 0.025, 0.018, SCREEN_SIZE.y + 0.025)), plinth_mat)
	bracket.transform = Transform3D(basis, at)
	var stand := CollisionShape3D.new()
	stand.name = "PlinthCollision"
	var stand_box := BoxShape3D.new()
	stand_box.size = Vector3(SCREEN_SIZE.x + 0.02, 0.075, 0.07)
	stand.shape = stand_box
	stand.position = Vector3(0.0, RING_H + 0.0375, SCREEN_Z)
	host.add_child(stand)

	var button := VRButton.new()
	button.name = "SummonButton"
	button.trigger_radius = 0.04
	button.depress_depth = 0.004
	button.transform = Transform3D(basis, at + n * 0.012)
	var cap := MeshInstance3D.new()
	cap.name = "ButtonMesh"
	cap.mesh = _box(Vector3(SCREEN_SIZE.x, 0.006, SCREEN_SIZE.y))
	cap.material_override = screen_mat
	cap.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	button.add_child(cap)
	var shape := CollisionShape3D.new()
	shape.name = "CollisionShape3D"
	var box := BoxShape3D.new()
	box.size = Vector3(SCREEN_SIZE.x + 0.02, 0.03, SCREEN_SIZE.y + 0.02)
	shape.shape = box
	button.add_child(shape)
	var glass := MeshInstance3D.new()
	glass.name = "ScreenGlass"
	var pane := PlaneMesh.new()
	pane.size = Vector2(SCREEN_SIZE.x - 0.012, SCREEN_SIZE.y - 0.012)
	glass.mesh = pane
	glass.material_override = SummonerModel._glass_material()
	glass.position = Vector3(0, 0.0032, 0)
	button.add_child(glass)
	var label := Label3D.new()
	label.name = "Label"
	label.text = "SUMMON"
	label.font_size = 48
	label.pixel_size = 0.00017
	label.line_spacing = -4.0
	label.modulate = SummonerModel.LABEL_OFF
	label.shaded = false
	label.double_sided = false
	label.outline_size = 0
	label.position = Vector3(0, 0.0045, 0)
	label.basis = Basis.looking_at(Vector3(0, -1, 0), basis.inverse() * Vector3.UP)
	button.add_child(label)
	host.add_child(button)
	return button


static func _box(size: Vector3) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = size
	return m


## The glass: a shallow cap, its UV the disc laid flat (the shader's clouds are drawn in it).
static func _dome() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs := 48
	var rings := 8
	var base_y := RING_H - 0.004
	for ri in rings:
		var r0 := GLASS_R * float(ri) / rings
		var r1 := GLASS_R * float(ri + 1) / rings
		for si in segs:
			var a0 := TAU * float(si) / segs
			var a1 := TAU * float(si + 1) / segs
			var p: Array[Vector3] = []
			for corner: Array in [[r0, a0], [r1, a0], [r1, a1], [r0, a1]]:
				var r: float = corner[0]
				var a: float = corner[1]
				p.append(Vector3(cos(a) * r, base_y + DOME_H * (1.0 - pow(r / GLASS_R, 2.0)), sin(a) * r))
			for idx: int in [0, 1, 2, 0, 2, 3]:
				var v := p[idx]
				var rr := Vector2(v.x, v.z).length()
				# d(height)/d(r) of the cap, so the shading follows the dome and not its facets.
				var slope := -2.0 * DOME_H * rr / (GLASS_R * GLASS_R)
				var out := Vector2(v.x, v.z).normalized() if rr > 0.0001 else Vector2.ZERO
				st.set_normal(Vector3(-slope * out.x, 1.0, -slope * out.y).normalized())
				st.set_uv(Vector2(v.x / GLASS_R, v.z / GLASS_R) * 0.5 + Vector2(0.5, 0.5))
				st.add_vertex(v)
	return st.commit()


## Brass studs set in the ring.
static func _studs() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r := (R_OUT - 0.012 + R_RING_IN + 0.012) * 0.5 + 0.004
	for i in STUDS:
		var a := TAU * (float(i) + 0.5) / STUDS
		var stud := CylinderMesh.new()
		stud.top_radius = 0.0105
		stud.bottom_radius = 0.0115
		stud.height = 0.008
		stud.radial_segments = 16
		stud.rings = 1
		st.append_from(stud, 0, Transform3D(Basis(), Vector3(cos(a) * r, RING_H + 0.001, sin(a) * r)))
	return st.commit()


## Dark engraved slots, laid along the ring.
static func _slots() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r := (R_OUT - 0.012 + R_RING_IN + 0.012) * 0.5 + 0.004
	for i in SLOTS:
		var a := TAU * (float(i) + 0.15) / SLOTS + 0.35
		var box := BoxMesh.new()
		box.size = Vector3(0.060, 0.0012, 0.006)
		# Tangent to the ring: the box's long side (X) turned to the direction of travel.
		var basis := Basis(Vector3.UP, -a - PI * 0.5)
		st.append_from(box, 0, Transform3D(basis, Vector3(cos(a) * r, RING_H + 0.0006, sin(a) * r)))
	return st.commit()


## A solid of revolution about Y from a closed profile of (radius, height) points. Every facet of the profile keeps its
## own flat normal, so the bevels read as bevels. `inside` is a point within the profile: a normal that points toward it
## is turned round, whichever way the profile was written.
static func _lathe(profile: PackedVector2Array, inside: Vector2, segs: int = 64) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := profile.size()
	for i in n:
		var p0 := profile[i]
		var p1 := profile[(i + 1) % n]
		var d := p1 - p0
		if d.length() < 0.00001:
			continue
		var nrm := Vector2(d.y, -d.x).normalized()
		if nrm.dot((p0 + p1) * 0.5 - inside) < 0.0:
			nrm = -nrm
		for s in segs:
			var a0 := TAU * float(s) / segs
			var a1 := TAU * float(s + 1) / segs
			var corners := [
				Vector3(cos(a0) * p0.x, p0.y, sin(a0) * p0.x), Vector3(cos(a1) * p0.x, p0.y, sin(a1) * p0.x),
				Vector3(cos(a1) * p1.x, p1.y, sin(a1) * p1.x), Vector3(cos(a0) * p1.x, p1.y, sin(a0) * p1.x)]
			var normals := [
				Vector3(cos(a0) * nrm.x, nrm.y, sin(a0) * nrm.x), Vector3(cos(a1) * nrm.x, nrm.y, sin(a1) * nrm.x),
				Vector3(cos(a1) * nrm.x, nrm.y, sin(a1) * nrm.x), Vector3(cos(a0) * nrm.x, nrm.y, sin(a0) * nrm.x)]
			for idx: int in [0, 1, 2, 0, 2, 3]:
				st.set_normal((normals[idx] as Vector3).normalized())
				st.add_vertex(corners[idx])
	return st.commit()


static func _part(host: Node3D, part_name: String, mesh: Mesh, mat: Material, at: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = part_name
	mi.mesh = mesh
	if mat != null:
		mi.material_override = mat
	mi.position = at
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	host.add_child(mi)
	return mi
