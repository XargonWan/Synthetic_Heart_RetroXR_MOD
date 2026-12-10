## RiftOptions2D -- the Summoner's menu: where Synth lives, and the rift's state.
## Loaded into RiftOptionsPanel's SubViewport via XRToolsViewport2DIn3D.
##
## Emits:
##   settings_changed(server, token)  -- a field was committed (Enter, or focus left it)
##   power_pressed                    -- the Open/Close button
##   follow_me_toggled(on)            -- "Follow me": Synth comes along when the player changes room
##   forget_chat_pressed              -- "Forget the chat": the panel asks the Summoner, then calls chat_forgotten()
##   close_requested                  -- the X
extends Control

signal close_requested
signal settings_changed(server: String, token: String)
signal power_pressed
signal forget_chat_pressed
signal follow_me_toggled(on: bool)

const RiftSettings := preload("res://mods/xargon.synth_rift/scripts/rift_settings.gd")
const BodyCache := preload("res://mods/xargon.synth_rift/scripts/body_cache.gd")

const COLOR_BG := Color(0.08, 0.08, 0.16, 0.96)
const COLOR_ROW := Color(0.65, 0.65, 0.80)
const COLOR_OK := Color(0.45, 1.0, 0.65)
const COLOR_WARN := Color(1.0, 0.80, 0.35)

var _server_edit: LineEdit = null
var _token_edit: LineEdit = null
var _show_btn: Button = null
var _status: Label = null
var _power: Button = null
var _forget_btn: Button = null
var _last_server := ""
var _last_token := ""


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_ui()


func _build_ui() -> void:
	var margin := MenuStyle.panel_root(self, COLOR_BG, 10, 12)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	margin.add_child(root)

	MenuStyle.close_button(MenuStyle.title_row(root, "Synthetic Heart Rift"),
		func() -> void: close_requested.emit())
	root.add_child(HSeparator.new())

	_status = Label.new()
	_status.text = "Off"
	_status.add_theme_font_size_override("font_size", 18)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(_status)

	_server_edit = _field_row(root, "Server", "192.168.1.10:8080")
	_token_edit = _field_row(root, "Password", "none (only if Synth asks for one)")
	_token_edit.secret = true

	_show_btn = Button.new()
	_show_btn.toggle_mode = true
	_show_btn.text = "Show password"
	_show_btn.custom_minimum_size = Vector2(0, 36)
	_show_btn.toggled.connect(func(on: bool) -> void:
		_token_edit.secret = not on
		_show_btn.text = "Hide password" if on else "Show password")
	root.add_child(_show_btn)

	_power = Button.new()
	_power.text = "Open the rift"
	_power.custom_minimum_size = Vector2(0, 46)
	_power.add_theme_font_size_override("font_size", 20)
	_power.pressed.connect(func() -> void:
		_commit()
		power_pressed.emit())
	root.add_child(_power)

	# Synth comes along when the player changes room (the Summoner of the next room opens the rift by itself). On by default.
	var follow := CheckButton.new()
	follow.text = "Follow me to other rooms"
	follow.button_pressed = RiftSettings.follow_me_on()
	follow.toggled.connect(func(on: bool) -> void: follow_me_toggled.emit(on))
	root.add_child(follow)

	# What they see can go to Synth as a picture (watching the TV, looking around): the player's to allow.
	var pictures := CheckButton.new()
	pictures.text = "Let them send pictures of what they see"
	pictures.button_pressed = RiftSettings.pictures_on()
	pictures.toggled.connect(func(on: bool) -> void: RiftSettings.set_pictures(on))
	root.add_child(pictures)

	# Their body is made once per skin and kept (see BodyCache); this lets the player throw it away, e.g. to free the space.
	var cache_btn := Button.new()
	cache_btn.text = "Forget Synth's saved body"
	cache_btn.custom_minimum_size = Vector2(0, 34)
	cache_btn.pressed.connect(func() -> void:
		var n := BodyCache.clear()
		cache_btn.text = "Forgotten (%d)" % n)
	root.add_child(cache_btn)

	# What was said stays said (Synth remembers the chat from one summon to the next): this is how the player wipes it,
	# in the mod's log and on Synth's side.
	_forget_btn = Button.new()
	_forget_btn.text = "Forget the chat with Synth"
	_forget_btn.custom_minimum_size = Vector2(0, 34)
	_forget_btn.pressed.connect(func() -> void: forget_chat_pressed.emit())
	root.add_child(_forget_btn)


## The answer to the button: Synth was told at once (`told_now`) or will be the moment the rift opens.
func chat_forgotten(told_now: bool) -> void:
	if _forget_btn != null:
		_forget_btn.text = "Chat forgotten" if told_now else "Chat forgotten (Synth is told when the rift opens)"


func _field_row(parent: Container, caption: String, placeholder: String) -> LineEdit:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)
	var lbl := Label.new()
	lbl.text = caption
	lbl.add_theme_font_size_override("font_size", 18)
	lbl.add_theme_color_override("font_color", COLOR_ROW)
	lbl.custom_minimum_size = Vector2(100, 0)
	row.add_child(lbl)
	var edit := LineEdit.new()
	edit.placeholder_text = placeholder
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	edit.custom_minimum_size = Vector2(0, 38)
	edit.add_theme_font_size_override("font_size", 18)
	edit.text_submitted.connect(func(_t: String) -> void: _commit())
	edit.focus_exited.connect(_commit)
	row.add_child(edit)
	return edit


## Fill the fields and the state line. Safe to call every time the menu opens.
func populate(server: String, token: String, is_on: bool, status: String, ok: bool) -> void:
	if _server_edit == null:
		return
	if not _server_edit.has_focus():
		_server_edit.text = server
	if not _token_edit.has_focus():
		_token_edit.text = token
	_last_server = server
	_last_token = token
	set_status(status, ok, is_on)


func set_status(status: String, ok: bool, is_on: bool) -> void:
	if _status == null:
		return
	_status.text = status
	_status.add_theme_color_override("font_color", COLOR_OK if ok else COLOR_WARN)
	_power.text = "Close the rift" if is_on else "Open the rift"


func _commit() -> void:
	var server := _server_edit.text.strip_edges()
	var token := _token_edit.text
	if server == _last_server and token == _last_token:
		return
	_last_server = server
	_last_token = token
	settings_changed.emit(server, token)
