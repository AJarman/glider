extends Node
## The title screen's attract reel: the flier is hurled at the target decks
## from just out of shot, a fixed camera watches it hit, time slows for the
## impact, then it cuts to the next one. All live physics with the real flier
## and ragdoll, so no two crashes are quite the same and it costs no download.

const PlayerScript := preload("res://scripts/player.gd")

## Each shot: which target, where on it (from its top centre), the heading
## (degrees, 0 = away from the ramp), the dive (degrees below level), the
## speed at impact (m/s), and the camera, placed from the impact point in the
## frame of travel (x right, y up, z further along).
const SHOTS := [
	{"t": 0, "aim": Vector3(-5, 0, 3), "yaw": 25.0, "dive": 55.0, "speed": 60.0, "cam": Vector3(-11, 1.8, 6)},
	{"t": 3, "aim": Vector3(0, 5, 0), "yaw": -70.0, "dive": 18.0, "speed": 52.0, "cam": Vector3(44, 8.0, -30)},
	{"t": 4, "aim": Vector3(-3, 0, 0), "yaw": 95.0, "dive": 14.0, "speed": 46.0, "cam": Vector3(9, 1.6, 7)},
	{"t": 1, "aim": Vector3(0, 0, 0), "yaw": 160.0, "dive": 62.0, "speed": 64.0, "cam": Vector3(-14, 5.0, 3)},
	{"t": 5, "aim": Vector3(2, 0, 1), "yaw": -40.0, "dive": 40.0, "speed": 58.0, "cam": Vector3(-9, 2.0, 8)},
]
## Every so often a flier gets it right: glides in slow and shallow, wings
## out, and runs it out on its feet.
const LANDING := {"t": 0, "aim": Vector3(0, 0, 14), "yaw": 0.0, "dive": 9.0, "speed": 19.0, "cam": Vector3(-7, 1.8, 36), "land": true}
## One shot in this many is a good landing.
const LANDING_EVERY := 5
## How far right of centre the action sits, clear of the menu on the left
## (as a share of the distance to it).
const FRAME := 0.42
## Seconds of flight in shot before the impact.
const LEAD := 1.3
## Seconds on the wreckage before the next shot.
const HOLD := 4.5
## The last moments before impact play slowed right down, for this long (real
## seconds) from SLOW_AT before the hit.
const SLOW := 0.2
const SLOW_AT := 0.35
const SLOW_FOR := 2.4
## Each shot fades up from, and back down to, dark over this long.
const FADE := 0.5

var game: Node
var player: PlayerScript
var cam: Camera3D
var level: Node3D

var active := false
var _shot := -1
var _count := 0
## The shot playing, crash or landing.
var _s: Dictionary = {}
var _time := 0.0
var _crash_time := -1.0
var _slow_until := 0
var _slowed := false
var _impact := Vector3.ZERO
var _cam_at := Vector3.ZERO
var _right := Vector3.RIGHT
var _fade: ColorRect


func _ready() -> void:
	# Steer the flier before it moves each step.
	process_physics_priority = -10
	player.crashed.connect(_on_crashed)
	player.landed_clean.connect(_on_landed)
	# Under the menu, over the world.
	var layer := CanvasLayer.new()
	layer.layer = 1
	add_child(layer)
	_fade = ColorRect.new()
	_fade.color = Color(0.05, 0.06, 0.1, 0.0)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(_fade)


func start() -> void:
	active = true
	_shot = randi() % SHOTS.size() - 1
	_next()


func stop() -> void:
	if not active:
		return
	active = false
	_fade.color.a = 0.0
	Engine.time_scale = 1.0
	player.input_override = null


func _next() -> void:
	_count += 1
	var s: Dictionary
	if _count % LANDING_EVERY == 0:
		s = LANDING
	else:
		_shot = (_shot + 1) % SHOTS.size()
		s = SHOTS[_shot]
	_s = s
	_time = 0.0
	_crash_time = -1.0
	_slow_until = 0
	_slowed = false
	Engine.time_scale = 1.0
	game.blood.clear()
	player.body.set_look(_count)
	_impact = _aim_point(s)

	var yaw := deg_to_rad(s.yaw)
	var dive := deg_to_rad(s.dive)
	var flat := Vector3(sin(yaw), 0, -cos(yaw))
	var vel: Vector3 = (flat * cos(dive) + Vector3.DOWN * sin(dive)) * float(s.speed)
	# Run the fall backwards from the impact: where it was LEAD seconds before,
	# and how fast it was going then.
	var g: float = player.gravity
	var from := _impact - vel * LEAD + Vector3.UP * 0.5 * g * LEAD * LEAD
	player.throw(from, vel + Vector3.UP * g * LEAD)
	player.input_override = Vector2.ZERO
	if s.has("land"):
		player.soft_landing = true
		player.set_wings(true)

	_right = flat.cross(Vector3.UP)
	var c: Vector3 = s.cam
	_cam_at = _impact + _right * c.x + Vector3.UP * c.y + flat * c.z
	cam.fov = 34.0 if s.has("land") else 60.0
	cam.cut(_cam_at, _framed(_impact.lerp(from, 0.2)))


func _aim_point(s: Dictionary) -> Vector3:
	var t: Node3D = level.targets[s.t]
	return t.global_position + s.aim


## A point to look at that puts p on the right of the screen.
func _framed(p: Vector3) -> Vector3:
	var to := p - _cam_at
	var right := to.cross(Vector3.UP).normalized()
	return p - right * to.length() * FRAME


func _physics_process(delta: float) -> void:
	if not active or player.mode != PlayerScript.Mode.AIR:
		return
	# Drag and the body's lift pull the dive a little off the sum: ease it back
	# onto the line that arrives on time, so it never misses.
	var left := LEAD - _time
	if left < 0.08:
		return
	_impact = _aim_point(_s)
	var want: Vector3 = (_impact - player.global_position) / left + Vector3.UP * 0.5 * player.gravity * left
	player.velocity = player.velocity.lerp(want, 1.0 - exp(-6.0 * delta))


func _process(delta: float) -> void:
	if not active:
		return
	_time += delta
	if not _slowed and _time > LEAD - SLOW_AT:
		_slowed = true
		_slow_until = Time.get_ticks_msec() + int(SLOW_FOR * 1000.0)
	if _slow_until > 0:
		var left := float(_slow_until - Time.get_ticks_msec()) / 1000.0
		if left <= 0.0:
			_slow_until = 0
			Engine.time_scale = 1.0
		else:
			# Snap to slow motion, then ease back up to speed.
			Engine.time_scale = lerpf(1.0, SLOW, clampf(left / (SLOW_FOR * 0.6), 0.0, 1.0))

	var on: Vector3 = player.focus()
	# In flight, mostly the impact point, so the flier dives into shot; after,
	# the body, but kept down near the deck and the blood when it bounces.
	var look := _impact.lerp(on, 0.3)
	if _s.has("land"):
		look = on + Vector3.UP * 0.6
	elif _crash_time >= 0.0:
		look = _impact.lerp(on, 0.65)
		look.y = minf(look.y, _impact.y + 3.0)
	cam.tour = [_cam_at, _framed(look)]

	var end := _crash_time + HOLD if _crash_time >= 0.0 else LEAD + 2.5
	_fade.color.a = clampf(maxf(1.0 - _time / FADE, (_time - (end - FADE)) / FADE), 0.0, 1.0)
	if _time > end:
		_next()


func _on_landed() -> void:
	if active and _crash_time < 0.0:
		_crash_time = _time


func _on_crashed(_at: Vector3, _normal: Vector3, _vel: Vector3) -> void:
	if not active or _crash_time >= 0.0:
		return
	_crash_time = _time
	cam.shake(0.5)
