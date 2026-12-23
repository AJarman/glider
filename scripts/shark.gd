extends Node3D
## A shark that turns up when a flier is floundering in the sea: its fin
## circles them, closing in, then it lunges and drags them under.

signal bit

## Seconds from the splash to the lunge, and how long the lunge takes.
const CIRCLE_FOR := 2.7
const LUNGE_FOR := 0.45
const START_RADIUS := 18.0
const END_RADIUS := 4.5
const SWIM_SPEED := 7.0
const GREY := Color(0.14, 0.16, 0.2)
const BELLY := Color(0.5, 0.52, 0.55)

## What it's after: a Node3D floundering at the surface.
var prey: Node3D
var _time := 0.0
var _angle := 0.0
var _dir := 1.0
var _bitten := false
var _model: Node3D
var _tail: Node3D
var _wake := 0.0


func _ready() -> void:
	_model = Node3D.new()
	add_child(_model)
	# Body along -Z, just under the surface, so only the fin breaks it.
	var hull := CapsuleMesh.new()
	hull.radius = 0.42
	hull.height = 3.0
	var body := _part(hull, GREY)
	body.rotation.x = PI / 2
	body.scale = Vector3(0.85, 1.0, 1.0)
	body.position = Vector3(0, -0.62, 0)
	var under := _part(hull, BELLY)
	under.rotation.x = PI / 2
	under.scale = Vector3(0.75, 0.95, 0.8)
	under.position = Vector3(0, -0.8, 0.05)
	var fin := PrismMesh.new()
	fin.size = Vector3(0.75, 0.8, 0.08)
	fin.left_to_right = 0.85
	var dorsal := _part(fin, GREY)
	dorsal.rotation.y = PI / 2
	dorsal.position = Vector3(0, 0.12, 0.1)
	_tail = Node3D.new()
	_tail.position = Vector3(0, -0.45, 1.5)
	_model.add_child(_tail)
	var tail_fin := PrismMesh.new()
	tail_fin.size = Vector3(0.6, 0.9, 0.06)
	tail_fin.left_to_right = 1.0
	var tail := _part(tail_fin, GREY, _tail)
	tail.rotation = Vector3(0, PI / 2, 0)
	tail.position = Vector3(0, 0.15, 0.25)


func _part(mesh: Mesh, color: Color, parent: Node3D = _model) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.5
	m.material_override = mat
	parent.add_child(m)
	return m


## Starts it circling the prey from somewhere out of the way.
func start(target: Node3D) -> void:
	prey = target
	_time = 0.0
	_bitten = false
	_angle = randf() * TAU
	_dir = 1.0 if randf() < 0.5 else -1.0
	_place(START_RADIUS, 0.0)


func _physics_process(delta: float) -> void:
	if prey == null or not is_instance_valid(prey):
		return
	_time += delta
	var c := prey.global_position
	c.y = 0.0
	_tail.rotation.y = sin(_time * 9.0) * 0.45
	if _time < CIRCLE_FOR:
		var r := lerpf(START_RADIUS, END_RADIUS, smoothstep(0.0, CIRCLE_FOR, _time))
		_angle += _dir * SWIM_SPEED / r * delta
		_place(r, delta)
	elif _time < CIRCLE_FOR + LUNGE_FOR:
		# Straight in.
		var k := (_time - CIRCLE_FOR) / LUNGE_FOR
		var from := c + Vector3(cos(_angle), 0, sin(_angle)) * END_RADIUS
		var at := from.lerp(c, k * k)
		_face(at - global_position)
		global_position = at
	else:
		if not _bitten:
			_bitten = true
			bit.emit()
		# Down it goes, with its catch.
		global_position = global_position.lerp(c + Vector3.DOWN * 4.0, 1.0 - exp(-2.0 * delta))
		_model.rotation.x = lerpf(_model.rotation.x, -0.9, 1.0 - exp(-4.0 * delta))
	_wake -= delta
	if _wake <= 0.0 and global_position.y > -0.5:
		_wake = 0.12
		_splash(global_position, 5, 0.8, 2.0, Color(0.9, 0.97, 1.0), 0.1)


func _place(r: float, _delta: float) -> void:
	var c := prey.global_position
	var at := Vector3(c.x + cos(_angle) * r, 0.0, c.z + sin(_angle) * r)
	_face(at - global_position)
	global_position = at


func _face(d: Vector3) -> void:
	d.y = 0.0
	if d.length() > 0.001:
		_model.global_basis = Basis.looking_at(d.normalized(), Vector3.UP)


## A burst of droplets at the surface.
func _splash(at: Vector3, amount: int, speed_min: float, speed_max: float, color: Color, size: float) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.amount = amount
	p.lifetime = 1.0
	p.explosiveness = 0.95
	p.direction = Vector3.UP
	p.spread = 35.0
	p.initial_velocity_min = speed_min
	p.initial_velocity_max = speed_max
	p.gravity = Vector3(0, -12, 0)
	var drop := SphereMesh.new()
	drop.radius = size
	drop.height = size * 2.0
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	drop.material = mat
	p.mesh = drop
	get_parent().add_child(p)
	p.global_position = Vector3(at.x, 0.2, at.z)
	p.emitting = true
	p.finished.connect(p.queue_free)


## The lunge's eruption: spray and blood.
func burst(at: Vector3) -> void:
	_splash(at, 60, 4.0, 11.0, Color(0.9, 0.97, 1.0), 0.18)
	_splash(at, 40, 2.0, 7.0, Color(0.6, 0.02, 0.04), 0.16)
