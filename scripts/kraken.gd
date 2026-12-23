extends Node3D
## A kraken lurking beside a target. As a flier closes in, late in the flight,
## it bursts up out of the sea and swings its tentacles at them; a hit swats
## them across the sky.

signal rose
signal smacked(from: Vector3, strength: float)

## Horizontal distance from the flier at which it surfaces.
const WAKE_RANGE := 150.0
const RISE_FOR := 1.6
const TENTACLES := 7
const SEGMENTS := 14
const SEG_LENGTH := 4.5
## A tentacle swings at a flier this close to its base.
const REACH := SEGMENTS * SEG_LENGTH * 1.05
const STRIKE_FOR := 0.75
const COOLDOWN := 1.6
## How close to a tentacle counts as a hit, by its thickness.
const HIT_PAD_OPEN := 3.5
const HIT_PAD_CLOSED := 2.0
const SKIN := Color(0.55, 0.12, 0.2)
const SUCKERS := Color(0.95, 0.75, 0.7)
const HIDDEN_DEPTH := 30.0

var player: Node3D
var awake := false
## Set once it has picked its spot beside a target; until then it waits.
var placed := false
var _rise := 0.0
var _time := 0.0
var _body: Node3D
## Per tentacle: base node, segment nodes, phase, strike state.
var _arms: Array[Dictionary] = []
var _smack_wait := 0.0


func _ready() -> void:
	_body = Node3D.new()
	add_child(_body)
	var skin := StandardMaterial3D.new()
	skin.albedo_color = SKIN
	skin.roughness = 0.35
	skin.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
	# The mantle: a huge tapered dome, leaning back.
	var mantle := MeshInstance3D.new()
	var dome := SphereMesh.new()
	dome.radius = 9.0
	dome.height = 30.0
	dome.radial_segments = 20
	dome.rings = 10
	mantle.mesh = dome
	mantle.material_override = skin
	mantle.position = Vector3(0, 12.0, 2.5)
	mantle.rotation.x = 0.25
	_body.add_child(mantle)
	# Head bulge where the eyes sit.
	var head := MeshInstance3D.new()
	var hm := SphereMesh.new()
	hm.radius = 7.5
	hm.height = 12.0
	head.mesh = hm
	head.material_override = skin
	head.position = Vector3(0, 3.0, 0)
	_body.add_child(head)
	var eye_white := StandardMaterial3D.new()
	eye_white.albedo_color = Color(1.0, 0.85, 0.2)
	eye_white.emission_enabled = true
	eye_white.emission = Color(1.0, 0.7, 0.1)
	eye_white.emission_energy_multiplier = 0.8
	var pupil := StandardMaterial3D.new()
	pupil.albedo_color = Color(0.02, 0.02, 0.02)
	for s in [-1.0, 1.0]:
		var eye := MeshInstance3D.new()
		var em := SphereMesh.new()
		em.radius = 1.8
		em.height = 3.6
		eye.mesh = em
		eye.material_override = eye_white
		eye.position = Vector3(4.8 * s, 4.4, -5.0)
		_body.add_child(eye)
		var slit := MeshInstance3D.new()
		var sm := BoxMesh.new()
		sm.size = Vector3(0.5, 2.6, 0.5)
		slit.mesh = sm
		slit.material_override = pupil
		slit.position = Vector3(5.1 * s, 4.4, -6.6)
		_body.add_child(slit)

	var under := StandardMaterial3D.new()
	under.albedo_color = SUCKERS
	for i in TENTACLES:
		var a := TAU * i / TENTACLES
		var base := Node3D.new()
		base.position = Vector3(cos(a) * 6.0, 0.0, sin(a) * 6.0)
		_body.add_child(base)
		var segs: Array[Node3D] = []
		var parent: Node3D = base
		for k in SEGMENTS:
			var seg := Node3D.new()
			if k > 0:
				seg.position = Vector3(0, 0, -SEG_LENGTH)
			parent.add_child(seg)
			var r0 := lerpf(2.3, 0.35, float(k) / SEGMENTS)
			var r1 := lerpf(2.3, 0.35, float(k + 1) / SEGMENTS)
			var piece := MeshInstance3D.new()
			var cyl := CylinderMesh.new()
			cyl.top_radius = r1
			cyl.bottom_radius = r0
			cyl.height = SEG_LENGTH * 1.08
			cyl.radial_segments = 10
			cyl.rings = 1
			piece.mesh = cyl
			piece.material_override = skin
			piece.rotation.x = -PI / 2
			piece.position = Vector3(0, 0, -SEG_LENGTH * 0.5)
			seg.add_child(piece)
			# A row of suckers down the underside.
			var sucker := MeshInstance3D.new()
			var sp := SphereMesh.new()
			sp.radius = r0 * 0.4
			sp.height = r0 * 0.5
			sucker.mesh = sp
			sucker.material_override = under
			sucker.position = Vector3(0, -r0 * 0.85, -SEG_LENGTH * 0.5)
			seg.add_child(sucker)
			segs.append(seg)
			parent = seg
		_arms.append({"base": base, "segs": segs, "out": a, "phase": randf() * TAU,
			"strike": -1.0, "wait": randf_range(0.0, 0.8), "goal": Vector3.ZERO, "from": Vector3.ZERO})
	_body.position.y = -HIDDEN_DEPTH
	visible = false


## The sea bursting up as it surfaces.
func _erupt() -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.amount = 160
	p.lifetime = 2.2
	p.explosiveness = 0.9
	p.direction = Vector3.UP
	p.spread = 25.0
	p.initial_velocity_min = 10.0
	p.initial_velocity_max = 30.0
	p.gravity = Vector3(0, -12, 0)
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 7.0
	p.scale_amount_min = 0.6
	p.scale_amount_max = 2.0
	var drop := SphereMesh.new()
	drop.radius = 0.5
	drop.height = 1.0
	drop.radial_segments = 6
	drop.rings = 3
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.9, 0.97, 1.0)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	drop.material = mat
	p.mesh = drop
	get_parent().add_child(p)
	p.global_position = global_position + Vector3.UP * 0.5
	p.emitting = true
	p.finished.connect(p.queue_free)


## Faces it at where the fliers come from.
func face(toward: Vector3) -> void:
	var d := toward - global_position
	d.y = 0.0
	if d.length() > 0.01:
		global_basis = Basis.looking_at(d.normalized(), Vector3.UP)


func _physics_process(delta: float) -> void:
	if player == null or not placed:
		return
	_time += delta
	var flying: bool = player.mode == player.Mode.AIR and player.has_launched
	var p: Vector3 = player.global_position
	if not awake:
		if flying and Vector2(p.x - global_position.x, p.z - global_position.z).length() < WAKE_RANGE:
			awake = true
			visible = true
			_erupt()
			rose.emit()
		return
	_rise = minf(_rise + delta / RISE_FOR, 1.0)
	# Bursts up fast, then wallows.
	var lift := 1.0 - pow(1.0 - _rise, 3.0)
	_body.position.y = lerpf(-HIDDEN_DEPTH, -1.5, lift) + sin(_time * 0.8) * 0.6
	_smack_wait = maxf(_smack_wait - delta, 0.0)
	for arm in _arms:
		_move_arm(arm, delta, p, flying)


## Where to swing from and through: high behind, then through where the
## flier will be when the swat lands.
func _track(arm: Dictionary, root: Vector3, p: Vector3) -> void:
	var lead: Vector3 = p + player.velocity * STRIKE_FOR * 0.45
	arm.goal = lead
	var away := root - lead
	away.y = 0.0
	arm.from = root + away.normalized() * 10.0 + Vector3.UP * REACH * 0.85


func _move_arm(arm: Dictionary, delta: float, p: Vector3, flying: bool) -> void:
	var base: Node3D = arm.base
	var segs: Array[Node3D] = arm.segs
	var root := base.global_position
	arm.wait = maxf(arm.wait - delta, 0.0)
	var t := _time + float(arm.phase)
	var near := flying and _rise >= 1.0 and root.distance_to(p) < REACH
	if float(arm.strike) < 0.0 and near and arm.wait <= 0.0:
		# Wind up high and behind, then whip through where the flier will be.
		arm.strike = 0.0
		_track(arm, root, p)
	var aim: Vector3
	var curl := 0.0
	if float(arm.strike) >= 0.0:
		arm.strike = float(arm.strike) + delta / STRIKE_FOR
		var k: float = arm.strike
		# Keeps its eye on the flier until the swing comes down.
		if k < 0.35:
			_track(arm, root, p)
		if k >= 1.0:
			arm.strike = -1.0
			arm.wait = COOLDOWN
			k = 1.0
		# Raise, then a fast swat through the target and on past it.
		var swing := smoothstep(0.35, 0.85, k)
		var past: Vector3 = arm.goal + (arm.goal - arm.from) * 0.4
		aim = (arm.from as Vector3).lerp(past, swing)
		curl = lerpf(-0.12, 0.1, swing)
	else:
		# Idle: reaching up and out, writhing.
		var outward := Vector3(cos(float(arm.out)), 0, sin(float(arm.out)))
		outward = global_basis * outward
		aim = root + outward * 28.0 + Vector3.UP * (34.0 + 8.0 * sin(t * 0.7))
		curl = 0.12 * sin(t * 1.1)
	var dir := aim - root
	if dir.length() > 0.01:
		var up := Vector3.UP if absf(dir.normalized().y) < 0.98 else Vector3.FORWARD
		var want := Basis.looking_at(dir.normalized(), up)
		base.global_basis = base.global_basis.slerp(want, 1.0 - exp(-(14.0 if float(arm.strike) >= 0.0 else 3.0) * delta)).orthonormalized()
	for k in segs.size():
		var seg := segs[k]
		if k == 0:
			continue
		var wave := sin(t * 2.2 - k * 0.55) * 0.09
		seg.rotation = Vector3(curl + wave, sin(t * 1.4 - k * 0.4) * 0.07, 0)

	# Swats only count mid-swing.
	if float(arm.strike) > 0.35 and _smack_wait <= 0.0 and flying:
		var pad: float = HIT_PAD_OPEN if player.wings_open else HIT_PAD_CLOSED
		var prev := root
		for k in segs.size():
			var tip := segs[k].global_transform * Vector3(0, 0, -SEG_LENGTH)
			var r := lerpf(2.3, 0.35, float(k) / SEGMENTS)
			if Geometry3D.get_closest_point_to_segment(p, prev, tip).distance_to(p) < r + pad:
				_smack_wait = 1.0
				var swing_dir: Vector3 = ((arm.goal as Vector3) - (arm.from as Vector3)).normalized()
				smacked.emit(p - swing_dir * 3.0, lerpf(1.6, 0.9, float(k) / SEGMENTS))
				return
			prev = tip
