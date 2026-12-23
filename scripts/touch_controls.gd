extends CanvasLayer
## On-screen controls for phones and tablets (iPhone, Android): a floating
## stick on the left thumb, a big WINGS / GO button on the right, flier,
## retry and pause buttons, and a drag on the right half to look around.
## Shows itself once the screen is touched, and hides again for keys or a pad.

## Pixels of drag for a full stick push.
const STICK_RADIUS := 90.0
const STICK_DEAD := 0.18
const LOOK_RANGE := 140.0
const INK := Color(0.05, 0.06, 0.1, 0.45)
const RIM := Color(1, 1, 1, 0.75)
const CRIMSON := Color(0.78, 0.05, 0.13, 0.75)
const FONT := preload("res://assets/fonts/DelaGothicOne-Regular.ttf")
const STICK_ACTIONS := ["left", "right", "up", "down"]
const LOOK_ACTIONS := ["look_left", "look_right", "look_up", "look_down"]

class Pad extends Control:
	var owner_layer: Node

	func _draw() -> void:
		owner_layer.draw_pad(self)


## Set by game.gd.
var game: Node
var hud: Node
var _pad: Pad
var _rotate: Label
## Touch index -> what it's doing: "stick", "look", or a button name.
var _touches := {}
var _stick_origin := Vector2.ZERO
var _stick_pos := Vector2.ZERO
var _stick_index := -1
var _look_origin := Vector2.ZERO
var _look_index := -1
var _look := Vector2.ZERO
## name -> [centre, radius, label, actions]
var _buttons := {}
var _held := {}
var _active := false


func _ready() -> void:
	layer = 5
	process_mode = Node.PROCESS_MODE_ALWAYS
	_pad = Pad.new()
	_pad.owner_layer = self
	_pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_pad)

	_rotate = Label.new()
	_rotate.text = "Turn your phone sideways to play"
	_rotate.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_rotate.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_rotate.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_rotate.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_rotate.add_theme_font_size_override("font_size", 44)
	_rotate.add_theme_color_override("font_outline_color", Color.BLACK)
	_rotate.add_theme_constant_override("outline_size", 12)
	_rotate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rotate.visible = false
	add_child(_rotate)

	if OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios"):
		hud.set_touch(true)


func _layout() -> void:
	var s := _pad.size
	var big := 74.0
	var wings_label := "WINGS" if _in_flight() else "GO"
	_buttons = {
		"wings": [Vector2(s.x - 330.0, s.y - 120.0), big, wings_label, ["wings", "next"]],
		"flier": [Vector2(s.x - 470.0, s.y - 70.0), 44.0, "FLIER", ["flier"]],
		"tumble": [Vector2(s.x - 150.0, s.y - 200.0), 58.0, "TUMBLE", ["tumble"]],
		"restart": [Vector2(s.x * 0.5 + 100.0, 56.0), 36.0, "RETRY", ["restart"]],
		"pause": [Vector2(s.x * 0.5 + 186.0, 56.0), 36.0, "II", ["pause"]],
	}


func _in_flight() -> bool:
	return game != null and (game.state == game.State.RAMP or game.state == game.State.FLIGHT)


## Controls show only while a round is on screen and nothing is paused.
func _should_show() -> bool:
	return hud.touch and hud.visible and not get_tree().paused


func _process(_delta: float) -> void:
	var show := _should_show()
	if show != _active:
		_active = show
		if not show:
			_release_all()
	_pad.visible = _active
	var vp := _pad.size
	_rotate.visible = hud.touch and vp.y > vp.x
	if _active:
		_layout()
		_apply_stick()
		_apply_look()
		_pad.queue_redraw()


func _input(event: InputEvent) -> void:
	if not _active:
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			_on_down(event.index, event.position)
		else:
			_on_up(event.index)
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		if event.index == _stick_index:
			_stick_pos = event.position
		elif event.index == _look_index:
			_look = ((event.position - _look_origin) / LOOK_RANGE).limit_length(1.0)
		get_viewport().set_input_as_handled()


func _on_down(index: int, pos: Vector2) -> void:
	for b: String in _buttons:
		var spec: Array = _buttons[b]
		# A little extra reach, so a thumb on the rim still counts.
		if pos.distance_to(spec[0]) <= spec[1] * 1.25:
			_touches[index] = b
			_press(b, spec[3])
			return
	if pos.x < _pad.size.x * 0.5:
		if _stick_index == -1:
			_touches[index] = "stick"
			_stick_index = index
			_stick_origin = pos
			_stick_pos = pos
	elif _look_index == -1:
		_touches[index] = "look"
		_look_index = index
		_look_origin = pos
		_look = Vector2.ZERO


func _on_up(index: int) -> void:
	var what: String = _touches.get(index, "")
	_touches.erase(index)
	if what == "stick":
		_stick_index = -1
	elif what == "look":
		_look_index = -1
		_look = Vector2.ZERO
	elif what in _held:
		_release(what)


func _press(b: String, actions: Array) -> void:
	_held[b] = actions
	for a: String in actions:
		var e := InputEventAction.new()
		e.action = a
		e.pressed = true
		e.strength = 1.0
		Input.parse_input_event(e)
	Input.vibrate_handheld(15, 0.4)


func _release(b: String) -> void:
	for a: String in _held[b]:
		var e := InputEventAction.new()
		e.action = a
		e.pressed = false
		Input.parse_input_event(e)
	_held.erase(b)


func _release_all() -> void:
	for b: String in _held.keys():
		_release(b)
	_touches.clear()
	_stick_index = -1
	_look_index = -1
	_look = Vector2.ZERO
	for a: String in STICK_ACTIONS + LOOK_ACTIONS:
		Input.action_release(a)


func _stick() -> Vector2:
	if _stick_index == -1:
		return Vector2.ZERO
	return ((_stick_pos - _stick_origin) / STICK_RADIUS).limit_length(1.0)


## Each axis drives its pair of actions, so the game reads the stick like a pad's.
func _drive(v: Vector2, actions: Array) -> void:
	var amounts := [-v.x, v.x, -v.y, v.y]
	for i in 4:
		var s: float = amounts[i]
		if s > STICK_DEAD:
			Input.action_press(actions[i], s)
		elif Input.is_action_pressed(actions[i]):
			Input.action_release(actions[i])


func _apply_stick() -> void:
	_drive(_stick(), STICK_ACTIONS)


func _apply_look() -> void:
	_drive(_look, LOOK_ACTIONS)


func draw_pad(c: Control) -> void:
	var font: Font = FONT
	var s := c.size
	# The stick: where the thumb went down, or a ghost to show where it lives.
	var base := _stick_origin if _stick_index != -1 else Vector2(200.0, s.y - 170.0)
	var alpha := 1.0 if _stick_index != -1 else 0.45
	c.draw_circle(base, STICK_RADIUS, Color(INK, INK.a * alpha))
	c.draw_arc(base, STICK_RADIUS, 0, TAU, 48, Color(RIM, RIM.a * alpha), 3.0)
	c.draw_circle(base + _stick() * STICK_RADIUS, 38.0, Color(1, 1, 1, 0.55 * alpha))
	for b: String in _buttons:
		var spec: Array = _buttons[b]
		var held := b in _held
		c.draw_circle(spec[0], spec[1], CRIMSON if held else INK)
		c.draw_arc(spec[0], spec[1], 0, TAU, 48, RIM, 3.0)
		var size := int(spec[1] * (0.42 if spec[2].length() <= 2 else 0.36))
		var text: String = spec[2]
		var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		var at: Vector2 = spec[0] + Vector2(-w * 0.5, size * 0.35)
		c.draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 6, Color(0, 0, 0, 0.8))
		c.draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color.WHITE)
