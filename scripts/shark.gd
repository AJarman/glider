extends Node3D
## A shark that turns up when a flier is floundering in the sea: its fin cuts
## in from far off, circles them, closing in, then it breaches jaws first and
## drags them under.

signal bit

## Where it first shows, and how fast it comes in to start circling.
const FAR := 62.0
const APPROACH_SPEED := 17.0
## Circling: from this radius in to the last, over this long.
const START_RADIUS := 15.0
const END_RADIUS := 4.5
const CIRCLE_FOR := 2.4
const SWIM_SPEED := 8.0
const LUNGE_FOR := 0.5
## Body length; the model is built along -Z (nose) to +Z (tail).
const LENGTH := 3.6
const GREY := Color(0.2, 0.24, 0.29)
const BELLY := Color(0.86, 0.87, 0.88)
const STATIONS := 16
const AROUND := 12

## What it's after: a Node3D floundering at the surface.
var prey: Node3D
var _time := 0.0
var _phase := 0
var _angle := 0.0
var _dir := 1.0
var _bitten := false
var _model: Node3D
var _tail: Node3D
var _jaw: Node3D
var _wake := 0.0
var _from := Vector3.ZERO
var _lunge_from := Vector3.ZERO


func _ready() -> void:
	_model = Node3D.new()
	add_child(_model)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.45
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var hull := MeshInstance3D.new()
	hull.mesh = _hull()
	hull.material_override = mat
	_model.add_child(hull)
	# Back just at the waterline, so the fin and a stripe of back show.
	_model.position.y = -0.38

	# Dorsal fin: tall, raked back.
	_fin(_model, [Vector3(0, 0.36, -0.35), Vector3(0, 1.25, 0.15), Vector3(0, 0.36, 0.35)], GREY, mat)
	# Pectorals, swept down and back.
	for s in [-1.0, 1.0]:
		_fin(_model, [Vector3(0.3 * s, -0.12, -0.55), Vector3(1.05 * s, -0.42, 0.05), Vector3(0.3 * s, -0.12, -0.1)], GREY, mat)
	# Crescent tail, the top lobe longer, on its own joint to swish.
	_tail = Node3D.new()
	_tail.position = Vector3(0, 0.02, LENGTH * 0.5 - 0.08)
	_model.add_child(_tail)
	_fin(_tail, [Vector3(0, 0.05, -0.15), Vector3(0, 0.95, 0.55), Vector3(0, 0.05, 0.12)], GREY, mat)
	_fin(_tail, [Vector3(0, -0.02, -0.12), Vector3(0, -0.6, 0.38), Vector3(0, -0.02, 0.12)], GREY, mat)
	# Eyes.
	var eye_mesh := SphereMesh.new()
	eye_mesh.radius = 0.05
	eye_mesh.height = 0.1
	var eye_mat := StandardMaterial3D.new()
	eye_mat.albedo_color = Color(0.02, 0.02, 0.03)
	for s in [-1.0, 1.0]:
		var eye := MeshInstance3D.new()
		eye.mesh = eye_mesh
		eye.material_override = eye_mat
		eye.position = Vector3(0.22 * s, 0.1, -LENGTH * 0.5 + 0.55)
		_model.add_child(eye)
	# The mouth, under the snout: dark red with a row of teeth, shown gaping
	# when it breaches.
	_jaw = Node3D.new()
	_jaw.position = Vector3(0, -0.18, -LENGTH * 0.5 + 0.5)
	_model.add_child(_jaw)
	var gape := MeshInstance3D.new()
	var gm := CylinderMesh.new()
	gm.top_radius = 0.3
	gm.bottom_radius = 0.3
	gm.height = 0.04
	gm.radial_segments = 14
	gape.mesh = gm
	gape.scale = Vector3(1.0, 1.0, 0.7)
	var red := StandardMaterial3D.new()
	red.albedo_color = Color(0.45, 0.04, 0.06)
	gape.material_override = red
	_jaw.add_child(gape)
	var tooth := PrismMesh.new()
	tooth.size = Vector3(0.07, 0.11, 0.03)
	var white := StandardMaterial3D.new()
	white.albedo_color = Color(0.97, 0.96, 0.9)
	for k in 11:
		var a := lerpf(-1.25, 1.25, k / 10.0)
		var t := MeshInstance3D.new()
		t.mesh = tooth
		t.material_override = white
		t.position = Vector3(sin(a) * 0.27, 0.06, -cos(a) * 0.19)
		t.rotation.y = -a
		_jaw.add_child(t)
	_jaw.visible = false


## A lofted body: blunt snout, thick chest, tapering to the tail; grey on
## top, counter-shaded white underneath.
func _hull() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings: Array = []
	for i in STATIONS + 1:
		var t := float(i) / STATIONS
		var r := 0.0
		if t < 0.3:
			r = 0.46 * pow(sin(t / 0.3 * PI * 0.5), 0.6)
		else:
			r = lerpf(0.46, 0.06, pow((t - 0.3) / 0.7, 1.1))
		var z := lerpf(-LENGTH * 0.5, LENGTH * 0.5, t)
		var ring: Array = []
		for k in AROUND:
			var a := TAU * k / AROUND
			# Wider than tall, and a little flatter underneath.
			var y := cos(a) * r * (0.85 if cos(a) > 0.0 else 0.7)
			ring.append(Vector3(sin(a) * r * 1.05, y, z))
		rings.append(ring)
	for i in STATIONS:
		for k in AROUND:
			var k2 := (k + 1) % AROUND
			var quad := [rings[i][k], rings[i + 1][k], rings[i + 1][k2], rings[i][k2]]
			for idx in [0, 1, 2, 0, 2, 3]:
				var v: Vector3 = quad[idx]
				st.set_color(GREY if v.y > -0.08 else BELLY)
				st.add_vertex(v)
	st.generate_normals()
	return st.commit()


func _fin(parent: Node3D, pts: Array, color: Color, mat: Material) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for p: Vector3 in pts:
		st.set_color(color)
		st.add_vertex(p)
	st.generate_normals()
	var m := MeshInstance3D.new()
	m.mesh = st.commit()
	m.material_override = mat
	parent.add_child(m)


## Sets it coming from far out, on whichever side, to circle the prey.
func start(target: Node3D) -> void:
	prey = target
	_time = 0.0
	_phase = 0
	_bitten = false
	_jaw.visible = false
	_model.rotation = Vector3.ZERO
	_model.position.y = -0.38
	_angle = randf() * TAU
	_dir = 1.0 if randf() < 0.5 else -1.0
	var c := _centre()
	_from = c + Vector3(cos(_angle), 0, sin(_angle)) * FAR
	global_position = _from


func _centre() -> Vector3:
	var c := prey.global_position
	c.y = 0.0
	return c


func _physics_process(delta: float) -> void:
	if prey == null or not is_instance_valid(prey):
		return
	_time += delta
	var c := _centre()
	_tail.rotation.y = sin(_time * (14.0 if _phase == 0 else 9.0)) * 0.4
	match _phase:
		0:
			# Cutting in towards the circle, aiming a little to one side.
			var goal := c + Vector3(cos(_angle), 0, sin(_angle)) * START_RADIUS
			var to := goal - global_position
			if to.length() < APPROACH_SPEED * delta * 1.5:
				_phase = 1
				_time = 0.0
			else:
				var step := to.normalized() * APPROACH_SPEED * delta
				_face(step)
				global_position += step
		1:
			var r := lerpf(START_RADIUS, END_RADIUS, smoothstep(0.0, CIRCLE_FOR, _time))
			_angle += _dir * SWIM_SPEED / r * delta
			var at := c + Vector3(cos(_angle), 0, sin(_angle)) * r
			_face(at - global_position)
			global_position = at
			if _time >= CIRCLE_FOR:
				_phase = 2
				_time = 0.0
				_lunge_from = global_position
				_jaw.visible = true
		2:
			# Breaches at them, head up and jaws wide.
			var k := clampf(_time / LUNGE_FOR, 0.0, 1.0)
			var at := _lunge_from.lerp(c, k * k)
			_face(at - global_position)
			global_position = at
			_model.rotation.x = lerpf(0.0, 0.55, smoothstep(0.0, 0.7, k))
			_model.position.y = lerpf(-0.38, 0.35, smoothstep(0.0, 0.8, k))
			_jaw.rotation.x = lerpf(0.0, 0.6, k)
			if k >= 1.0:
				_phase = 3
				_time = 0.0
				if not _bitten:
					_bitten = true
					bit.emit()
		3:
			# Down it goes, with its catch.
			_jaw.rotation.x = lerpf(_jaw.rotation.x, 0.0, 1.0 - exp(-6.0 * delta))
			global_position = global_position.lerp(c + Vector3.DOWN * 4.5, 1.0 - exp(-1.8 * delta))
			_model.rotation.x = lerpf(_model.rotation.x, -0.8, 1.0 - exp(-3.0 * delta))
	_wake -= delta
	if _wake <= 0.0 and global_position.y > -0.6 and _phase < 3:
		_wake = 0.08 if _phase == 0 else 0.12
		var fin := global_position + _model.global_basis.z * -0.1
		_splash(fin, 5, 0.8, 2.2, Color(0.9, 0.97, 1.0), 0.1)


func _face(d: Vector3) -> void:
	d.y = 0.0
	if d.length() > 0.001:
		global_basis = Basis.looking_at(d.normalized(), Vector3.UP)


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
	drop.radial_segments = 6
	drop.rings = 3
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
	_splash(at, 70, 4.0, 12.0, Color(0.9, 0.97, 1.0), 0.18)
	_splash(at, 90, 2.0, 9.0, Color(0.6, 0.02, 0.04), 0.17)
	_splash(at, 40, 5.0, 13.0, Color(0.5, 0.01, 0.03), 0.1)
	# A cloud of blood spreading across the water.
	var pool := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = 1.0
	disc.bottom_radius = 1.0
	disc.height = 0.02
	disc.radial_segments = 24
	pool.mesh = disc
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.45, 0.02, 0.04, 0.75)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pool.material_override = mat
	get_parent().add_child(pool)
	pool.global_position = Vector3(at.x, 0.06, at.z)
	pool.scale = Vector3(0.5, 1, 0.5)
	var tw := pool.create_tween().set_parallel(true)
	tw.tween_property(pool, "scale", Vector3(7, 1, 7), 5.0).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_property(mat, "albedo_color:a", 0.0, 6.0).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(pool.queue_free)
