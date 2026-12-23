extends Node3D
## Round modifiers: rolls the roulette result and owns everything each modifier
## puts in the world, from air mines to weather.

const LevelScript := preload("res://scripts/level.gd")
const KrakenScript := preload("res://scripts/kraken.gd")

signal detonated
## A fragment struck the flier; impact is its velocity relative to them.
signal shrapnel_hit(impact: Vector3)
## A slow fragment knocked the flier without doing real damage.
signal shrapnel_bump(impact: Vector3)
## The pressure wave reached the flier; strength runs from 0 to 1.
signal shockwave(strength: float)
## A proximity beep; closeness runs from 0 at the edge of range to 1 at the mine.
signal beeped(closeness: float)
## A kraken burst out of the sea.
signal kraken_rose(at: Vector3)
## A tentacle swatted the flier.
signal kraken_smack(strength: float)

enum Mod { MINES, CLOUD, HURRICANE, MAGNET, KRAKEN }

const NAMES := {
	Mod.MINES: "AIR MINES",
	Mod.CLOUD: "THICK CLOUD",
	Mod.HURRICANE: "HURRICANE",
	Mod.MAGNET: "MAGNET",
	Mod.KRAKEN: "KRAKEN",
}
const BLURBS := {
	Mod.MINES: "Open wings are a target",
	Mod.CLOUD: "Trust your instruments",
	Mod.HURRICANE: "Hold on to something",
	Mod.MAGNET: "Touch a target and you stick",
	Mod.KRAKEN: "Something stirs by the targets",
}
const ANY_CHANCE := 2.0 / 3.0
## Players pick how many spins to take, from 1 to this; each one multiplies
## the round's score and stacks another roll of the wheel.
const MAX_SPINS := 5
## Thick Cloud's banks, and how many more each repeat adds.
const CLOUD_BANKS := 12
const CLOUD_BANKS_MORE := 6
## Roughly where flights go: off the kicker, high, then down to the targets.
const CLOUD_LINE_FROM := Vector3(0, 210, 210)
const CLOUD_LINE_TO := Vector3(0, 20, -420)
const MINE_COUNT := 26
## Mines hang between the ramp and the far targets, up to the launch height.
const MINE_NEAR := -500.0
const MINE_FAR_FROM_LIP := 60.0
const MINE_SCALE := 3.0
## Each mine has its own fuse, somewhere in this range.
const FUSE_MIN := 22.0
const FUSE_MAX := 45.0
const SHOCK_SPEED := 90.0
const SHOCK_RANGE := 95.0
const SHARD_COUNT := 360
## Only these big chunks can take the wings; the rest of the junk just bumps.
const HEAVY_SHARDS := 28
const SHAPE_COUNT := 1
const PER_SHAPE := SHARD_COUNT / SHAPE_COUNT
const BUFFER_STRIDE := 16  # 12 for the transform, 4 for the colour.
## Plain casing metal, with a few still glowing hot.
const SHARD_COLORS := [
	Color(0.22, 0.23, 0.26), Color(0.32, 0.33, 0.36), Color(0.45, 0.45, 0.48), Color(0.28, 0.24, 0.22),
	Color(1.0, 0.55, 0.15),
]
const SHARD_SPEED_MIN := 28.0
const SHARD_SPEED_MAX := 58.0
const SHARD_LIFE := 4.5
## Tumbling is only refreshed one frame in this many, per shard, to save time.
const SPIN_EVERY := 6
const SHARD_DRAG := 0.35
const SHARD_GRAVITY := 12.0  # Same as the flier's.
## Impacts slower than this (relative to the flier, m/s) only bump.
const BUMP_SPEED := 65.0
## How close a fragment must pass. Open wings make a far bigger target.
const HIT_RADIUS_OPEN := 3.6
const HIT_RADIUS_CLOSED := 2.0
const BEEP_RANGE := 130.0

var player: Node3D
var level: Node3D
var active: Array = []
var _mines: Array[Node3D] = []
var _lamps := {}  # mine -> its own lamp material
var _fuses := {}  # mine -> distance it bursts at
var _shocks: Array[Dictionary] = []
var _warning: OmniLight3D
var _beep_wait := 0.0
var _flash := 0.0
## Thick Cloud's banks: centre and radius.
var _banks: Array[Vector4] = []
var _bank_nodes: Array[Node3D] = []
var _weather: Array[CPUParticles3D] = []
var _time := 0.0
var _clouds: Array[ShardCloud] = []
var _krakens: Array[Node3D] = []


## One mine's real fragments: every shard you see can actually hit you.
class ShardCloud:
	var pos := PackedVector3Array()
	var vel := PackedVector3Array()
	var age := 0.0
	var frame := 0
	var size := PackedFloat32Array()
	var dead := PackedByteArray()
	var meshes: Array[MultiMeshInstance3D] = []
	## Every shard's transform and colour, sent to the GPU in one go each frame.
	var buffer := PackedFloat32Array()

	func slot(i: int) -> int:
		return (i % SHAPE_COUNT * PER_SHAPE + i / SHAPE_COUNT) * BUFFER_STRIDE

	func place(i: int, xf: Transform3D) -> void:
		var o := slot(i)
		var b := xf.basis
		buffer[o] = b.x.x
		buffer[o + 1] = b.y.x
		buffer[o + 2] = b.z.x
		buffer[o + 3] = xf.origin.x
		buffer[o + 4] = b.x.y
		buffer[o + 5] = b.y.y
		buffer[o + 6] = b.z.y
		buffer[o + 7] = xf.origin.y
		buffer[o + 8] = b.x.z
		buffer[o + 9] = b.y.z
		buffer[o + 10] = b.z.z
		buffer[o + 11] = xf.origin.z

	func move(i: int, at: Vector3) -> void:
		var o := slot(i)
		buffer[o + 3] = at.x
		buffer[o + 7] = at.y
		buffer[o + 11] = at.z

	func paint(i: int, color: Color) -> void:
		var o := slot(i) + 12
		buffer[o] = color.r
		buffer[o + 1] = color.g
		buffer[o + 2] = color.b
		buffer[o + 3] = color.a

	func upload() -> void:
		var span := PER_SHAPE * BUFFER_STRIDE
		for k in SHAPE_COUNT:
			meshes[k].multimesh.buffer = buffer.slice(k * span, (k + 1) * span)

	func free_meshes() -> void:
		for m in meshes:
			m.queue_free()


## One spin: a modifier, or -1 for none.
static func roll(rng: RandomNumberGenerator) -> int:
	if rng.randf() < ANY_CHANCE:
		return rng.randi_range(0, Mod.size() - 1)
	return -1


## How many times a modifier came up: doubles hit harder.
func count(m: int) -> int:
	return active.count(m)


func has(m: int) -> bool:
	return m in active


func apply(mods: Array, rng: RandomNumberGenerator) -> void:
	clear()
	active = mods
	player.sticky = has(Mod.MAGNET)
	level.set_storm(1.0 if has(Mod.HURRICANE) else 0.0)
	if has(Mod.MINES):
		_spawn_mines(rng)
	if has(Mod.CLOUD):
		_add_clouds()
	if has(Mod.KRAKEN):
		_spawn_krakens(rng, count(Mod.KRAKEN))


func clear() -> void:
	active = []
	level.set_storm(0.0)
	for m in _mines:
		m.queue_free()
	_mines.clear()
	_lamps.clear()
	_fuses.clear()
	for sh in _shocks:
		sh.mesh.queue_free()
	_shocks.clear()
	for c in _clouds:
		c.free_meshes()
	_clouds.clear()
	if _warning:
		_warning.queue_free()
		_warning = null
	for w in _weather:
		w.queue_free()
	_weather.clear()
	for b in _bank_nodes:
		b.queue_free()
	_bank_nodes.clear()
	_banks.clear()
	for k in _krakens:
		k.queue_free()
	_krakens.clear()
	player.sticky = false


## One kraken per roll. They wait unseen until late in the flight, then each
## turns up beside a target the flier is heading for (the nearest first).
func _spawn_krakens(_rng: RandomNumberGenerator, n: int) -> void:
	for i in mini(n, level.targets.size()):
		var k: Node3D = KrakenScript.new()
		k.player = player
		add_child(k)
		k.global_position = Vector3(0, 0, 5000)
		k.rose.connect(func() -> void: kraken_rose.emit(k.global_position))
		k.smacked.connect(_on_kraken_smack)
		_krakens.append(k)


## Below this height, still flying, the krakens pick their spots.
const KRAKEN_ALTITUDE := 140.0
## ...and heading for a target within this distance.
const KRAKEN_NEAR := 130.0


func _place_krakens() -> void:
	if _krakens.is_empty() or _krakens[0].placed:
		return
	if not (player.mode == player.Mode.AIR and player.has_launched) or player.global_position.y > KRAKEN_ALTITUDE:
		return
	# Where the flier is heading, a couple of seconds on.
	var ahead: Vector3 = player.global_position + player.velocity * 2.5
	var picks: Array = level.targets.duplicate()
	picks.sort_custom(func(a: Node3D, b: Node3D) -> bool:
		return Vector2(a.global_position.x - ahead.x, a.global_position.z - ahead.z).length() < Vector2(b.global_position.x - ahead.x, b.global_position.z - ahead.z).length())
	# Only once they're really closing on one.
	var first: Node3D = picks[0]
	if Vector2(first.global_position.x - ahead.x, first.global_position.z - ahead.z).length() > KRAKEN_NEAR:
		return
	var way := Vector3(player.velocity.x, 0, player.velocity.z)
	way = way.normalized() if way.length() > 1.0 else Vector3.FORWARD
	for i in _krakens.size():
		var t: Node3D = picks[i]
		var r: float = t.get("radius") if t.get("radius") != null else 15.0
		# Off to one side of the line in, a little short of the deck.
		var side := way.cross(Vector3.UP) * (1.0 if randf() < 0.5 else -1.0)
		var at: Vector3 = t.global_position + side * (r + 12.0) - way * randf_range(0.0, 10.0)
		var k := _krakens[i]
		k.global_position = Vector3(at.x, 0.0, at.z)
		k.face(player.global_position)
		k.placed = true


func _on_kraken_smack(from: Vector3, strength: float) -> void:
	if player.mode != player.Mode.AIR:
		return
	player.shove(from, strength)
	kraken_smack.emit(strength)


## Hurricane wind for the round, and the rain blown along it.
func start_storm(wind: Vector3) -> void:
	_add_rain(wind)


func update(delta: float, cam_pos: Vector3) -> void:
	_time += delta
	for w in _weather:
		w.global_position = cam_pos
	_update_clouds(delta)
	_update_shocks(delta)
	_place_krakens()
	if _mines.is_empty():
		return
	var armed: bool = player.mode == player.Mode.AIR and player.has_launched
	var nearest: Node3D = null
	var near_dist := INF
	for i in _mines.size():
		var m := _mines[i]
		m.position.y += sin(_time * 1.3 + i) * 0.4 * delta
		m.rotate_y(0.5 * delta)
		_lamps[m].emission_energy_multiplier = 1.5 + 3.5 * maxf(sin(_time * 4.0 + i), 0.0)
		var d := m.global_position.distance_to(player.global_position)
		if d < near_dist:
			near_dist = d
			nearest = m
	_flash *= exp(-12.0 * delta)
	_warning.light_energy = 0.0
	if not armed or near_dist > BEEP_RANGE:
		return
	if near_dist < _fuses[nearest]:
		_detonate(nearest)
		return

	# Like a parking sensor: the closer the nearest mine, the faster it shrieks.
	var closeness := clampf(1.0 - (near_dist - FUSE_MIN) / (BEEP_RANGE - FUSE_MIN), 0.0, 1.0)
	_beep_wait -= delta
	if _beep_wait <= 0.0:
		_beep_wait = lerpf(0.75, 0.07, closeness * closeness)
		_flash = 1.0
		beeped.emit(closeness)
	_lamps[nearest].emission_energy_multiplier = 3.0 + 22.0 * _flash
	_warning.global_position = nearest.global_position
	_warning.light_energy = 12.0 * _flash


func _detonate(mine: Node3D) -> void:
	_mines.erase(mine)
	_lamps.erase(mine)
	_fuses.erase(mine)
	_explosion(mine.global_position)
	_start_shock(mine.global_position)
	mine.queue_free()
	detonated.emit()


func _spawn_mines(rng: RandomNumberGenerator) -> void:
	var shell := StandardMaterial3D.new()
	shell.albedo_color = Color(0.1, 0.11, 0.13)
	shell.metallic = 0.7
	shell.roughness = 0.35
	var lamp_mat := StandardMaterial3D.new()
	lamp_mat.albedo_color = Color(1.0, 0.1, 0.05)
	lamp_mat.emission_enabled = true
	lamp_mat.emission = Color(1.0, 0.1, 0.05)
	_warning = OmniLight3D.new()
	_warning.light_color = Color(1.0, 0.12, 0.05)
	_warning.omni_range = 40.0
	_warning.light_energy = 0.0
	add_child(_warning)
	var body := SphereMesh.new()
	body.radius = 1.3
	body.height = 2.6
	body.radial_segments = 16
	body.rings = 8
	var spike := CylinderMesh.new()
	spike.top_radius = 0.0
	spike.bottom_radius = 0.22
	spike.height = 0.8
	spike.radial_segments = 8
	var lamp := SphereMesh.new()
	lamp.radius = 0.35
	lamp.height = 0.7
	lamp.radial_segments = 10
	lamp.rings = 5
	for i in MINE_COUNT * count(Mod.MINES):
		var m := Node3D.new()
		add_child(m)
		m.global_position = Vector3(rng.randf_range(-60, 60), rng.randf_range(14, LevelScript.LIP.y), rng.randf_range(MINE_NEAR, LevelScript.LIP.z - MINE_FAR_FROM_LIP))
		m.scale = Vector3.ONE * MINE_SCALE
		_fuses[m] = rng.randf_range(FUSE_MIN, FUSE_MAX)
		_mesh(m, body, shell, Transform3D.IDENTITY)
		var light: StandardMaterial3D = lamp_mat.duplicate()
		_lamps[m] = light
		# Lamps all round, so one always faces you.
		for dir: Vector3 in [Vector3.UP, Vector3.DOWN, Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
			_mesh(m, lamp, light, Transform3D(Basis.IDENTITY, dir * 1.2))
		for k in 10:
			# Spread the spikes evenly over the sphere.
			var y := 1.0 - (k + 0.5) / 5.0
			var ang := k * 2.4
			var dir := Vector3(cos(ang), 0, sin(ang)) * sqrt(1.0 - y * y) + Vector3.UP * y
			var side := Vector3.RIGHT if absf(dir.x) < 0.9 else Vector3.BACK
			var x := side.cross(dir).normalized()
			_mesh(m, spike, shell, Transform3D(Basis(x, dir, x.cross(dir)), dir * 1.5))
		_mines.append(m)


func _mesh(parent: Node3D, mesh: Mesh, mat: Material, xf: Transform3D) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.transform = xf
	parent.add_child(mi)


## An expanding bubble of pressure: it hits when it reaches you, harder up close.
func _start_shock(at: Vector3) -> void:
	var bubble := SphereMesh.new()
	bubble.radius = 1.0
	bubble.height = 2.0
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(1.0, 0.9, 0.75, 0.18)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var mi := MeshInstance3D.new()
	mi.mesh = bubble
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.scale = Vector3.ONE * 0.1
	add_child(mi)
	mi.global_position = at
	_shocks.append({"pos": at, "radius": 0.0, "mesh": mi, "mat": mat, "felt": false})


func _update_shocks(delta: float) -> void:
	for sh: Dictionary in _shocks.duplicate():
		sh.radius += SHOCK_SPEED * delta
		sh.mesh.scale = Vector3.ONE * sh.radius
		sh.mat.albedo_color.a = 0.18 * (1.0 - sh.radius / SHOCK_RANGE)
		var d: float = sh.pos.distance_to(player.global_position)
		if not sh.felt and sh.radius >= d:
			sh.felt = true
			if player.mode == player.Mode.AIR:
				var strength := pow(clampf(1.0 - d / SHOCK_RANGE, 0.0, 1.0), 2.0)
				player.shove(sh.pos, strength)
				shockwave.emit(strength)
		if sh.radius >= SHOCK_RANGE:
			sh.mesh.queue_free()
			_shocks.erase(sh)


func _shard_meshes() -> Array[Mesh]:
	# One plain chunk of casing, in lots of sizes and spins.
	var chunk := BoxMesh.new()
	chunk.size = Vector3(1.3, 0.45, 0.9)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.metallic = 0.3
	mat.roughness = 0.5
	mat.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
	chunk.surface_set_material(0, mat)
	return [chunk]


func _throw_shards(at: Vector3) -> void:
	var cloud := ShardCloud.new()
	for shape in _shard_meshes():
		var mi := MultiMeshInstance3D.new()
		mi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		mi.multimesh = MultiMesh.new()
		mi.multimesh.transform_format = MultiMesh.TRANSFORM_3D
		mi.multimesh.use_colors = true
		mi.multimesh.mesh = shape
		mi.multimesh.instance_count = PER_SHAPE
		mi.custom_aabb = AABB(Vector3.ONE * -2000.0, Vector3.ONE * 4000.0)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		cloud.meshes.append(mi)
	cloud.pos.resize(SHARD_COUNT)
	cloud.vel.resize(SHARD_COUNT)
	cloud.size.resize(SHARD_COUNT)
	cloud.dead.resize(SHARD_COUNT)
	cloud.dead.fill(0)
	cloud.buffer.resize(SHARD_COUNT * BUFFER_STRIDE)
	for i in SHARD_COUNT:
		# Uniform over the sphere, so the odds fall with distance squared.
		var y := randf_range(-1.0, 1.0)
		var ang := randf() * TAU
		var dir := Vector3(cos(ang), 0, sin(ang)) * sqrt(1.0 - y * y) + Vector3.UP * y
		cloud.pos[i] = at
		cloud.vel[i] = dir * randf_range(SHARD_SPEED_MIN, SHARD_SPEED_MAX)
		cloud.size[i] = randf_range(0.9, 1.1) if i < HEAVY_SHARDS else randf_range(0.2, 0.45)
		cloud.paint(i, SHARD_COLORS[randi() % SHARD_COLORS.size()])
	_clouds.append(cloud)


func _update_clouds(delta: float) -> void:
	var target: Vector3 = player.global_position
	var radius: float = HIT_RADIUS_OPEN if player.wings_open else HIT_RADIUS_CLOSED
	var drag := exp(-SHARD_DRAG * delta)
	var hidden := Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), Vector3.ZERO)
	for c: ShardCloud in _clouds.duplicate():
		c.age += delta
		c.frame += 1
		for i in SHARD_COUNT:
			if c.dead[i] == 1:
				continue
			var from := c.pos[i]
			var v := c.vel[i] * drag
			v.y -= SHARD_GRAVITY * delta
			var to := from + v * delta
			c.pos[i] = to
			c.vel[i] = v
			if to.y < 0.0:
				c.dead[i] = 1
				c.place(i, hidden)
				if i < HEAVY_SHARDS:
					level.add_ripple(to, 0.35)
				continue
			if (c.frame + i) % SPIN_EVERY == 0 or c.frame == 1:
				var spin := Basis.from_euler(Vector3(c.age * 5.0 + i, i, c.age * 3.0)).scaled(Vector3.ONE * c.size[i])
				c.place(i, Transform3D(spin, to))
			else:
				c.move(i, to)
			if from.distance_squared_to(target) > 900.0:
				continue
			var d := Geometry3D.get_closest_point_to_segment(target, from, to).distance_to(target)
			if d < radius * c.size[i]:
				c.dead[i] = 1
				c.place(i, hidden)
				_strike(v, i < HEAVY_SHARDS, c.size[i])
		c.upload()
		if c.age >= SHARD_LIFE or c.dead.count(1) == SHARD_COUNT:
			c.free_meshes()
			_clouds.erase(c)


## Hard hits from big chunks take open wings; everything else only shoves.
func _strike(shard_vel: Vector3, heavy: bool, shard_size: float) -> void:
	if player.mode != player.Mode.AIR:
		return
	var impact: Vector3 = shard_vel - player.velocity
	if not heavy or not player.wings_open or impact.length() < BUMP_SPEED:
		player.bump(impact * shard_size)
		shrapnel_bump.emit(impact)
	else:
		player.blast(player.global_position - impact.normalized())
		shrapnel_hit.emit(impact)


func _sparks(at: Vector3) -> void:
	# White-hot, and only for show: the shards are what can hurt you.
	var spark := BoxMesh.new()
	spark.size = Vector3(0.05, 1.3, 0.05)
	var hot := StandardMaterial3D.new()
	hot.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hot.albedo_color = Color(1.0, 0.8, 0.4)
	spark.material = hot
	var s := _burst(at, 40, 0.5, 20.0, 60.0, spark)
	s.set_particle_flag(CPUParticles3D.PARTICLE_FLAG_ALIGN_Y_TO_VELOCITY, true)
	s.gravity = Vector3(0, -10, 0)


func _burst(at: Vector3, amount: int, life: float, speed_min: float, speed_max: float, mesh: Mesh) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.amount = amount
	p.lifetime = life
	p.explosiveness = 1.0
	p.spread = 180.0
	p.initial_velocity_min = speed_min
	p.initial_velocity_max = speed_max
	p.mesh = mesh
	add_child(p)
	p.global_position = at
	p.emitting = true
	p.finished.connect(p.queue_free)
	return p


func _explosion(at: Vector3) -> void:
	_throw_shards(at)
	_sparks(at)
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.amount = 120
	p.lifetime = 0.9
	p.explosiveness = 1.0
	p.spread = 180.0
	p.initial_velocity_min = 6.0
	p.initial_velocity_max = 40.0
	p.damping_min = 12.0
	p.damping_max = 20.0
	p.gravity = Vector3(0, 2, 0)
	p.scale_amount_min = 1.5
	p.scale_amount_max = 5.0
	var ramp := Gradient.new()
	ramp.colors = PackedColorArray([Color(1, 0.95, 0.6), Color(1, 0.45, 0.1), Color(0.15, 0.13, 0.12, 0)])
	ramp.offsets = PackedFloat32Array([0.0, 0.35, 1.0])
	p.color_ramp = ramp
	var ball := SphereMesh.new()
	ball.radius = 0.45
	ball.height = 0.9
	ball.radial_segments = 8
	ball.rings = 4
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ball.material = mat
	p.mesh = ball
	add_child(p)
	p.global_position = at
	p.emitting = true
	p.finished.connect(p.queue_free)

	var flash := OmniLight3D.new()
	flash.light_color = Color(1.0, 0.65, 0.3)
	flash.light_energy = 24.0
	flash.omni_range = 70.0
	add_child(flash)
	flash.global_position = at
	var t := flash.create_tween()
	t.tween_property(flash, "light_energy", 0.0, 0.45)
	t.tween_callback(flash.queue_free)


## Thick Cloud: banks of it hanging over the course, dense inside and clear
## between, so the view comes and goes. Two sit low over the targets.
func _add_clouds() -> void:
	var fade := Gradient.new()
	fade.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0)])
	var soft := GradientTexture2D.new()
	soft.gradient = fade
	soft.fill = GradientTexture2D.FILL_RADIAL
	soft.fill_from = Vector2(0.5, 0.5)
	soft.fill_to = Vector2(1.0, 0.5)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = soft
	mat.disable_receive_shadows = true
	var quad := QuadMesh.new()
	# Big puffs, so a bank reads as one mass of cloud rather than blobs.
	quad.size = Vector2(90, 90)
	quad.material = mat
	var alpha := Gradient.new()
	alpha.colors = PackedColorArray([Color(1, 1, 1, 0), Color(0.93, 0.95, 0.97, 0.6), Color(0.93, 0.95, 0.97, 0.6), Color(1, 1, 1, 0)])
	alpha.offsets = PackedFloat32Array([0.0, 0.2, 0.8, 1.0])

	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var n := count(Mod.CLOUD)
	for i in CLOUD_BANKS + CLOUD_BANKS_MORE * (n - 1):
		var at: Vector3
		if i < 2:
			var t: Node3D = level.targets[rng.randi_range(0, level.targets.size() - 2)]
			at = t.global_position + Vector3(rng.randf_range(-25, 25), rng.randf_range(10, 20), rng.randf_range(-25, 25))
		elif i % 3 != 0:
			# Strung along the usual line from the lip down to the targets.
			var u := rng.randf()
			at = CLOUD_LINE_FROM.lerp(CLOUD_LINE_TO, u) + Vector3(rng.randf_range(-80, 80), rng.randf_range(-40, 40), rng.randf_range(-30, 30))
		else:
			at = Vector3(rng.randf_range(-160, 160), rng.randf_range(30, 240), rng.randf_range(-560, 260))
		var r := rng.randf_range(42.0, 65.0)
		_banks.append(Vector4(at.x, at.y, at.z, r))
		var p := CPUParticles3D.new()
		p.amount = 18
		p.lifetime = 12.0
		p.preprocess = 12.0
		p.local_coords = false
		p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		p.emission_sphere_radius = r * 0.55
		p.spread = 180.0
		p.initial_velocity_min = 0.3
		p.initial_velocity_max = 1.2
		p.gravity = Vector3.ZERO
		p.color_ramp = alpha
		p.mesh = quad
		p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		p.position = at
		add_child(p)
		_bank_nodes.append(p)


## How deep in cloud a point is: 0 in clear air, 1 in the heart of a bank.
func cloud_cover(at: Vector3) -> float:
	var deepest := 0.0
	for b in _banks:
		var d := at.distance_to(Vector3(b.x, b.y, b.z))
		deepest = maxf(deepest, 1.0 - smoothstep(b.w * 0.45, b.w * 1.05, d))
	return deepest


func _add_rain(wind: Vector3) -> void:
	var streak := BoxMesh.new()
	streak.size = Vector3(0.025, 2.2, 0.025)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.8, 0.88, 1.0, 0.4)
	streak.material = mat
	var p := _weather_particles(500, 1.0)
	p.emission_box_extents = Vector3(55, 30, 55)
	p.direction = (wind.normalized() * 1.6 + Vector3.DOWN).normalized()
	p.spread = 3.0
	p.initial_velocity_min = 42.0
	p.initial_velocity_max = 55.0
	p.gravity = Vector3.ZERO
	p.set_particle_flag(CPUParticles3D.PARTICLE_FLAG_ALIGN_Y_TO_VELOCITY, true)
	p.mesh = streak


func _weather_particles(amount: int, lifetime: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = amount
	p.lifetime = lifetime
	p.preprocess = lifetime
	p.local_coords = false
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)
	_weather.append(p)
	return p
