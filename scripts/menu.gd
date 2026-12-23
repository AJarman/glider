extends CanvasLayer
## Welcome page, pause menu and controls panel. Runs while the tree is paused.

const FONT := preload("res://assets/fonts/DelaGothicOne-Regular.ttf")
const HumanoidScript := preload("res://scripts/humanoid.gd")
const ScoreCode := preload("res://scripts/score_code.gd")
const Rumble := preload("res://scripts/rumble.gd")
const MAX_PLAYERS := 4
const NAME_LENGTH := 10
const CRIMSON := Color(0.78, 0.05, 0.13)
const INK := Color(0.05, 0.06, 0.1)
const DIM_TITLE := 0.35
const DIM_PAUSE := 0.6
## Action, keyboard, gamepad, touch. {names} fill in from the connected pad.
const CONTROLS := [
	["Push / speed up", "W or UP", "Stick or D-pad up", "Left thumb up"],
	["Steer / roll", "A D or LEFT RIGHT", "Stick or D-pad left, right", "Left thumb left, right"],
	["Pull up (hold to loop)", "S or DOWN", "Stick or D-pad down", "Left thumb down"],
	["Wings", "SPACE", "{wings} or shoulder buttons", "WINGS button"],
	["Tumble (hold; pull up to flip backwards)", "SHIFT or E", "{tumble} or right trigger", "TUMBLE button"],
	["Choose spins (score x1 to x5)", "A D or LEFT RIGHT", "Stick or D-pad left, right", "Left thumb left, right"],
	["Skip / next / spin", "ENTER or SPACE", "{next}", "GO button"],
	["Change flier", "C", "{flier}", "FLIER button"],
	["Look around", "I J K L", "Right stick", "Drag right side"],
	["Retry round", "R", "{retry}", "RETRY button"],
	["Pause", "ESC or P", "{pause}", "II button"],
]

var game: Node
var hud: Node
var _dim: ColorRect
## Shades the left of the screen behind the title menu; the crash reel plays
## on the right.
var _title_shade: TextureRect
var _title: Control
var _title_list: VBoxContainer
var _pause: Control
var _pause_list: VBoxContainer
var _retry: Button
var _controls: PanelContainer
var _grid: GridContainer
var _back: Button
var _notice: Label
var _return_focus: Button
var _setup: Control
var _rows: VBoxContainer
var _add: Button
var _go: Button
## Who's playing, kept between games: [{"name", "look"}].
var _roster: Array = [{"name": "PLAYER 1", "look": 0}]
## Game length, also kept between games.
var _rounds := 5
var _rounds_button: Button
## The flier picker, run once per player after setup.
var _pick: Control
var _pick_head: Label
var _pick_sub: Label
var _cards: Array[Button] = []
var _pick_player := 0
var _vibration_buttons: Array[Button] = []
var _results: Control
var _results_sub: Label
var _results_grid: GridContainer
var _again: Button


func _ready() -> void:
	Rumble.load_setting()
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = Theme.new()
	root.theme.default_font = FONT
	add_child(root)

	_dim = ColorRect.new()
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim.color = Color(INK, DIM_TITLE)
	_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_dim)

	_title_shade = TextureRect.new()
	_title_shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_title_shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title_shade.stretch_mode = TextureRect.STRETCH_SCALE
	var shade := GradientTexture2D.new()
	shade.width = 256
	shade.height = 4
	shade.gradient = Gradient.new()
	shade.gradient.offsets = PackedFloat32Array([0.0, 0.4, 0.62])
	shade.gradient.colors = PackedColorArray([Color(INK, 0.7), Color(INK, 0.55), Color(INK, 0.0)])
	_title_shade.texture = shade
	root.add_child(_title_shade)

	_title = _screen(root)
	# Down the left, leaving the right of the screen for the crash reel.
	_title.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	_title.grow_horizontal = Control.GROW_DIRECTION_END
	_title.offset_left = 72.0
	_label(_title, "GLIDER", 132, Color.WHITE, 22)
	var build := _build_tag()
	if build != "":
		_label(_title, build, 22, Color(1, 0.85, 0.3), 6)
	_rule(_title)
	_title_list = _list(_title)
	_button(_title_list, "START", _on_start)
	_button(_title_list, "CONTROLS", _open_controls)
	_vibration_buttons.append(_button(_title_list, "", _toggle_vibration))
	_quit_button(_title_list)

	_pause = _screen(root)
	_label(_pause, "PAUSED", 76, Color.WHITE, 16)
	_rule(_pause)
	_pause_list = _list(_pause)
	_button(_pause_list, "RESUME", resume)
	_retry = _button(_pause_list, "RETRY ROUND", _on_retry)
	_button(_pause_list, "CONTROLS", _open_controls)
	_vibration_buttons.append(_button(_pause_list, "", _toggle_vibration))
	_button(_pause_list, "QUIT TO TITLE", game.quit_to_title)
	_quit_button(_pause_list)

	_build_setup(root)
	_build_pick(root)
	_build_results(root)
	_build_controls(root)

	_notice = Label.new()
	_notice.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_notice.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_notice.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_notice.offset_bottom = -56.0
	_notice.add_theme_font_size_override("font_size", 20)
	_notice.add_theme_color_override("font_outline_color", INK)
	_notice.add_theme_constant_override("outline_size", 8)
	_notice.modulate.a = 0.0
	root.add_child(_notice)

	_update_vibration_text()
	Input.joy_connection_changed.connect(_on_joy_connection_changed)
	for device in Input.get_connected_joypads():
		_on_joy_connection_changed(device, true)
	_show(null)


func _input(event: InputEvent) -> void:
	# The HUD sleeps with the tree, but prompts must still follow the player.
	if get_tree().paused:
		hud._input(event)
	if event.is_echo():
		return
	if _controls.visible:
		if event.is_action_pressed("pause") or event.is_action_pressed("ui_cancel"):
			_close_controls()
			get_viewport().set_input_as_handled()
	elif _setup.visible:
		if event.is_action_pressed("ui_cancel"):
			show_title()
			get_viewport().set_input_as_handled()
		elif event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_START:
			_on_go()
			get_viewport().set_input_as_handled()
	elif _pick.visible:
		if event.is_action_pressed("ui_cancel"):
			_pick_back()
			get_viewport().set_input_as_handled()
	elif _results.visible:
		pass
	elif _title.visible:
		if event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_START:
			_on_start()
			get_viewport().set_input_as_handled()
	elif event.is_action_pressed("pause"):
		if get_tree().paused:
			resume()
		else:
			_open_pause()
		get_viewport().set_input_as_handled()


func show_title() -> void:
	_dim.color.a = DIM_TITLE
	_show(_title)
	_title_list.get_child(0).grab_focus()


func resume() -> void:
	get_tree().paused = false
	_show(null)


func _open_pause() -> void:
	get_tree().paused = true
	Rumble.stop()
	_dim.color.a = DIM_PAUSE
	_retry.visible = game.can_retry()
	_show(_pause)
	_pause_list.get_child(0).grab_focus()


func _on_start() -> void:
	_dim.color.a = DIM_TITLE
	_fill_rows()
	_show(_setup)
	_go.grab_focus()


func _on_go() -> void:
	for i in _roster.size():
		if _roster[i].name.strip_edges() == "":
			_roster[i].name = "PLAYER %d" % (i + 1)
	_open_pick(0)


func _build_pick(root: Control) -> void:
	_pick = _screen(root)
	_pick_head = _label(_pick, "", 52, Color.WHITE, 12)
	_pick_sub = _label(_pick, "PICK YOUR FLIER", 22, Color(1, 0.85, 0.3), 0)
	_rule(_pick)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	_pick.add_child(row)
	for i in HumanoidScript.LOOKS.size():
		_cards.append(_card(row, i))
	for i in _cards.size():
		var c := _cards[i]
		c.focus_neighbor_left = _cards[posmod(i - 1, _cards.size())].get_path()
		c.focus_neighbor_right = _cards[posmod(i + 1, _cards.size())].get_path()
	var back := _button(_pick, "BACK", _pick_back)
	back.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	for c in _cards:
		c.focus_neighbor_bottom = back.get_path()
	back.focus_neighbor_top = _cards[0].get_path()


## One flier's card: name, kind, rating bars and a line on how it flies.
func _card(parent: Control, i: int) -> Button:
	var look: Dictionary = HumanoidScript.LOOKS[i]
	var t: Dictionary = HumanoidScript.TRAITS[look["trait"]]
	var b := Button.new()
	b.custom_minimum_size = Vector2(250, 330)
	b.add_theme_stylebox_override("normal", _card_box(Color(INK, 0.85), Color(look["suit"], 0.0)))
	b.add_theme_stylebox_override("hover", _card_box(Color(INK, 0.9), Color(look["suit"], 0.8)))
	b.add_theme_stylebox_override("pressed", _card_box(Color(CRIMSON, 0.9), look["trim"]))
	b.add_theme_stylebox_override("focus", _card_box(Color(0, 0, 0, 0), look["trim"]))
	b.pressed.connect(_choose.bind(i))
	b.focus_entered.connect(func() -> void: game.player.body.set_look(i))
	b.mouse_entered.connect(b.grab_focus)
	parent.add_child(b)
	var v := VBoxContainer.new()
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 16)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_theme_constant_override("separation", 8)
	b.add_child(v)
	var stripe := ColorRect.new()
	stripe.color = look["suit"]
	stripe.custom_minimum_size = Vector2(0, 10)
	stripe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(stripe)
	_label(v, String(look["name"]).to_upper(), 34, Color.WHITE, 8)
	var kind := _label(v, t["title"], 20, look["trim"], 0)
	kind.add_theme_color_override("font_outline_color", INK)
	kind.add_theme_constant_override("outline_size", 6)
	for stat: String in t["bars"]:
		var line := HBoxContainer.new()
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		line.add_theme_constant_override("separation", 4)
		v.add_child(line)
		var name := Label.new()
		name.text = stat
		name.custom_minimum_size.x = 88
		name.add_theme_font_size_override("font_size", 15)
		name.add_theme_color_override("font_color", Color(0.75, 0.78, 0.85))
		line.add_child(name)
		for k in 5:
			var pip := ColorRect.new()
			pip.custom_minimum_size = Vector2(22, 12)
			pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
			pip.color = look["trim"] if k < t["bars"][stat] else Color(1, 1, 1, 0.12)
			line.add_child(pip)
	var hint := Label.new()
	hint.text = t["hint"]
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.custom_minimum_size = Vector2(218, 0)
	hint.add_theme_font_size_override("font_size", 14)
	hint.add_theme_color_override("font_color", Color(0.9, 0.92, 0.96))
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(hint)
	return b


func _card_box(fill: Color, border: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = fill
	s.border_color = border
	s.set_border_width_all(4 if border.a > 0.0 else 0)
	s.draw_center = fill.a > 0.0
	s.set_corner_radius_all(6)
	return s


func _open_pick(i: int) -> void:
	_pick_player = i
	_pick_head.text = String(_roster[i].name)
	_pick_sub.text = "PICK YOUR FLIER" if _roster.size() == 1 else "PICK YOUR FLIER  (%d OF %d)" % [i + 1, _roster.size()]
	_show(_pick)
	_cards[clampi(_roster[i].look, 0, _cards.size() - 1)].grab_focus()


func _choose(look: int) -> void:
	_roster[_pick_player].look = look
	if _pick_player + 1 < _roster.size():
		_open_pick(_pick_player + 1)
	else:
		_show(null)
		game.start_game(_roster, _rounds)


func _pick_back() -> void:
	if _pick_player > 0:
		_open_pick(_pick_player - 1)
	else:
		_on_start()


## Shows the final standings, best first. rows: [{"name", "total", "code"}].
func show_results(rows: Array, rounds: int) -> void:
	_results_sub.text = "%d ROUNDS" % rounds
	for c in _results_grid.get_children():
		_results_grid.remove_child(c)
		c.queue_free()
	for h in ["", "PLAYER", "SCORE", "CODE"]:
		_cell(h, Color(0.7, 0.72, 0.78), _results_grid)
	for i in rows.size():
		var r: Dictionary = rows[i]
		var col := Color(1, 0.95, 0.4) if i == 0 else Color.WHITE
		_cell("#%d" % (i + 1), col, _results_grid, 26)
		_cell(r.name, col, _results_grid, 26)
		_cell(str(r.total), col, _results_grid, 26)
		_cell(r.code, Color(0.6, 0.95, 1.0), _results_grid, 26)
	_dim.color.a = DIM_PAUSE
	_show(_results)
	_again.grab_focus()


func _build_setup(root: Control) -> void:
	_setup = _screen(root)
	_label(_setup, "WHO'S FLYING?", 60, Color.WHITE, 14)
	_rule(_setup)
	_rows = _list(_setup)
	var list := _list(_setup)
	_rounds_button = _button(list, "", _cycle_rounds.bind(1))
	_rounds_button.gui_input.connect(_on_rounds_input)
	_update_rounds_text()
	_add = _button(list, "ADD PLAYER", _add_player)
	_go = _button(list, "NEXT: PICK FLIERS", _on_go)
	_button(list, "BACK", show_title)


func _update_rounds_text() -> void:
	_rounds_button.text = "< %d ROUNDS >" % _rounds


func _cycle_rounds(step: int) -> void:
	var options := ScoreCode.ROUND_OPTIONS
	_rounds = options[posmod(options.find(_rounds) + step, options.size())]
	_update_rounds_text()


func _on_rounds_input(e: InputEvent) -> void:
	if e.is_action_pressed("ui_left"):
		_cycle_rounds(-1)
		_rounds_button.accept_event()
	elif e.is_action_pressed("ui_right"):
		_cycle_rounds(1)
		_rounds_button.accept_event()


func _toggle_vibration() -> void:
	Rumble.set_enabled(not Rumble.enabled)
	_update_vibration_text()
	Rumble.pulse(0.4, 0.4, 0.2)


func _update_vibration_text() -> void:
	for b in _vibration_buttons:
		b.text = "VIBRATION: %s" % ("ON" if Rumble.enabled else "OFF")


func _fill_rows() -> void:
	for c in _rows.get_children():
		_rows.remove_child(c)
		c.queue_free()
	for i in _roster.size():
		var p: Dictionary = _roster[i]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		_rows.add_child(row)
		var edit := LineEdit.new()
		edit.text = p.name
		edit.max_length = NAME_LENGTH
		edit.custom_minimum_size = Vector2(380, 50)
		edit.add_theme_font_size_override("font_size", 24)
		edit.add_theme_stylebox_override("normal", _button_box(Color(INK, 0.8)))
		edit.add_theme_stylebox_override("focus", _button_box(CRIMSON))
		edit.select_all_on_focus = true
		edit.text_changed.connect(_on_name_changed.bind(edit, p))
		row.add_child(edit)
		if _roster.size() > 1:
			_small_button(row, "X", _remove_player.bind(i)).custom_minimum_size.x = 54
	_add.visible = _roster.size() < MAX_PLAYERS


func _on_name_changed(text: String, edit: LineEdit, p: Dictionary) -> void:
	var caret := edit.caret_column
	edit.text = text.to_upper()
	edit.caret_column = caret
	p.name = edit.text








func _add_player() -> void:
	var n := _roster.size()
	_roster.append({"name": "PLAYER %d" % (n + 1), "look": n % HumanoidScript.LOOKS.size()})
	_fill_rows()
	if _add.visible:
		_add.grab_focus()
	else:
		_go.grab_focus()


func _remove_player(i: int) -> void:
	_roster.remove_at(i)
	_fill_rows()
	_go.grab_focus()


func _build_results(root: Control) -> void:
	_results = _screen(root)
	_label(_results, "RESULTS", 76, Color.WHITE, 16)
	_results_sub = _label(_results, "", 24, Color(1, 0.95, 0.4), 8)
	_rule(_results)
	_results_grid = GridContainer.new()
	_results_grid.columns = 4
	_results_grid.add_theme_constant_override("h_separation", 36)
	_results_grid.add_theme_constant_override("v_separation", 8)
	_results.add_child(_results_grid)
	_label(_results, "Keep your code: it proves your score", 18, Color(0.85, 0.87, 0.92), 6)
	var list := _list(_results)
	_again = _button(list, "PLAY AGAIN", _play_again)
	_button(list, "CHANGE PLAYERS", _on_start)
	_button(list, "QUIT TO TITLE", game.quit_to_title)


func _play_again() -> void:
	_show(null)
	game.start_game(_roster, _rounds, false)


func _small_button(parent: Control, text: String, pressed: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 50)
	b.add_theme_font_size_override("font_size", 22)
	b.add_theme_stylebox_override("normal", _button_box(Color(INK, 0.8)))
	b.add_theme_stylebox_override("hover", _button_box(Color(CRIMSON, 0.7)))
	b.add_theme_stylebox_override("pressed", _button_box(CRIMSON))
	b.add_theme_stylebox_override("focus", _button_box(CRIMSON))
	if pressed.is_valid():
		b.pressed.connect(pressed)
	parent.add_child(b)
	return b


func _on_retry() -> void:
	resume()
	game._start_round(false)


func _open_controls() -> void:
	_return_focus = get_viewport().gui_get_focus_owner() as Button
	_fill_controls()
	_controls.visible = true
	_title.visible = false
	_pause.visible = false
	_title_shade.visible = false
	_dim.visible = true
	_back.grab_focus()


func _close_controls() -> void:
	_controls.visible = false
	_show(_pause if get_tree().paused else _title)
	if _return_focus:
		_return_focus.grab_focus()


func _show(screen: Control) -> void:
	_title.visible = screen == _title
	_pause.visible = screen == _pause
	_setup.visible = screen == _setup
	_pick.visible = screen == _pick
	_results.visible = screen == _results
	_controls.visible = false
	_dim.visible = screen != null and screen != _title
	_title_shade.visible = screen == _title


func _on_joy_connection_changed(device: int, connected: bool) -> void:
	if not connected or Input.is_joy_known(device):
		return
	_notice.text = "Unrecognised controller: buttons may differ. See Controls in the menu."
	_notice.modulate.a = 1.0
	var t := create_tween()
	t.tween_interval(5.0)
	t.tween_property(_notice, "modulate:a", 0.0, 0.6)


func _fill_controls() -> void:
	for c in _grid.get_children():
		_grid.remove_child(c)
		c.queue_free()
	# Phones and tablets have neither keyboard nor pad, so just the touch column.
	if hud.touch:
		_grid.columns = 2
		_cell("", Color.WHITE)
		_cell("TOUCH", Color(1, 0.95, 0.4))
		for row: Array in CONTROLS:
			_cell(row[0], Color.WHITE)
			_cell(row[3], Color.WHITE)
		return
	_grid.columns = 3
	var names: Dictionary = hud.pad_names()
	var pad_on: bool = hud.gamepad
	_cell("", Color.WHITE)
	_cell("KEYBOARD", Color(1, 0.95, 0.4) if not pad_on else Color(0.7, 0.72, 0.78))
	_cell("GAMEPAD", Color(1, 0.95, 0.4) if pad_on else Color(0.7, 0.72, 0.78))
	for row: Array in CONTROLS:
		_cell(row[0], Color.WHITE)
		_cell(row[1], Color.WHITE if not pad_on else Color(0.7, 0.72, 0.78))
		_cell(row[2].format(names), Color.WHITE if pad_on else Color(0.7, 0.72, 0.78))


func _cell(text: String, color: Color, grid: GridContainer = null, size := 20) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	(grid if grid else _grid).add_child(l)


func _build_controls(root: Control) -> void:
	_controls = PanelContainer.new()
	var box := StyleBoxFlat.new()
	box.bg_color = Color(INK, 0.94)
	box.border_color = CRIMSON
	box.set_border_width_all(4)
	box.set_content_margin_all(28)
	_controls.add_theme_stylebox_override("panel", box)
	_controls.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_controls.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_controls.grow_vertical = Control.GROW_DIRECTION_BOTH
	root.add_child(_controls)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 18)
	_controls.add_child(stack)
	_label(stack, "CONTROLS", 40, Color.WHITE, 10)
	_grid = GridContainer.new()
	_grid.columns = 3
	_grid.add_theme_constant_override("h_separation", 36)
	_grid.add_theme_constant_override("v_separation", 8)
	stack.add_child(_grid)
	_back = _button(stack, "BACK", _close_controls)


func _screen(root: Control) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	v.grow_horizontal = Control.GROW_DIRECTION_BOTH
	v.grow_vertical = Control.GROW_DIRECTION_BOTH
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 16)
	root.add_child(v)
	return v


func _list(parent: Control) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	parent.add_child(v)
	return v


## Builds from any branch but main say so on the title, e.g. "DEV · 1a2b3c4".
## CI writes build_info.txt as "<branch> <commit>"; local runs have none.
func _build_tag() -> String:
	var f := FileAccess.open("res://build_info.txt", FileAccess.READ)
	if f == null:
		return ""
	var parts := f.get_as_text().strip_edges().split(" ", false)
	if parts.is_empty() or parts[0] == "main" or parts[0] == "master":
		return ""
	return " · ".join(PackedStringArray([parts[0].to_upper()] + Array(parts.slice(1))))


func _label(parent: Control, text: String, size: int, color: Color, outline: int) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", CRIMSON)
	l.add_theme_constant_override("outline_size", outline)
	parent.add_child(l)
	return l


func _rule(parent: Control) -> void:
	var r := ColorRect.new()
	r.color = CRIMSON
	r.custom_minimum_size = Vector2(0, 6)
	parent.add_child(r)


func _button(parent: Control, text: String, pressed: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(340, 54)
	b.add_theme_font_size_override("font_size", 26)
	b.add_theme_stylebox_override("normal", _button_box(Color(INK, 0.8)))
	b.add_theme_stylebox_override("hover", _button_box(Color(CRIMSON, 0.7)))
	b.add_theme_stylebox_override("pressed", _button_box(CRIMSON))
	b.add_theme_stylebox_override("focus", _button_box(CRIMSON))
	b.pressed.connect(pressed)
	parent.add_child(b)
	return b


func _button_box(color: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.skew = Vector2(0.2, 0)
	return s


func _quit_button(parent: Control) -> void:
	if not OS.has_feature("web"):
		_button(parent, "QUIT GAME", get_tree().quit)
