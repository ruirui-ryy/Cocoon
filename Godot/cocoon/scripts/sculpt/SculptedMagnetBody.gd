extends CollisionShape3D

enum Kind { RAMP, ARC_WALL, SPIRE }

const BACK_DROP := 0.85
const ARC_STEPS := 32
const ARC_PREVIEW_STEPS := 20
const RAMP_CURVE_POWER := 1.80
const QUARTER_PIPE_BLEND := 0.30

var kind: int = Kind.RAMP
var is_preset := false
enum MagnetState { RAW = 0, HARDENED = 1, VOLATILE = 2, REPULSOR = 3 }

var magnet_state: int = MagnetState.RAW
var resonance_timer: float = 0.0
var hardened := false
var unstable := false
var aabb := AABB()
var origin_local := Vector3.ZERO
var approx_volume := 12.0
var approx_radius := 6.0

var _visual: MeshInstance3D
var _mesh: ArrayMesh
var _arrays: Array
var _terrain: StaticBody3D
var _strip_bounds: Array[AABB] = []
var _strip_index_count := 0
var _erupt_elapsed := 0.0
var _erupt_duration := 0.0
var _erupt_base_y := 0.0

var _spine := PackedVector2Array()
var _laterals := PackedVector2Array()
var _bases := PackedFloat32Array()
var _length := 0.0
var _rise := 0.0
var _top_y := 0.0
var _crest_start := 0.0
var _crest_end := 0.0
var _flat_width := 0.0
var _outer_width := 0.0
var _negative_width := 0.0
var _positive_width := 0.0
var _curve_sign := 0.0
var _spire_power := 1.85


static func build_preview_mesh(spec: Dictionary, terrain: StaticBody3D) -> ArrayMesh:
	var preview = new()
	preview._configure(spec, terrain, true)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, preview._build_arrays(true))
	preview.free()
	return mesh


func build(spec: Dictionary, terrain: StaticBody3D, material: Material, render_visual: bool) -> void:
	_configure(spec, terrain, false)
	_arrays = _build_arrays(false)
	var vertices: PackedVector3Array = _arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = _arrays[Mesh.ARRAY_INDEX]
	var faces := PackedVector3Array()
	faces.resize(indices.size())
	for i in indices.size():
		faces[i] = vertices[indices[i]]
	var concave := ConcavePolygonShape3D.new()
	concave.set_faces(faces)
	concave.backface_collision = false
	shape = concave
	if render_visual:
		_mesh = ArrayMesh.new()
		_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _arrays)
		_visual = MeshInstance3D.new()
		_visual.mesh = _mesh
		_visual.material_override = material
		add_child(_visual)
		_visual.set_instance_shader_parameter(&"magnet_state", magnet_state)
		_visual.set_instance_shader_parameter(&"resonance_glow", 0.0)
	set_process(false)


func _configure(spec: Dictionary, terrain: StaticBody3D, preview: bool = false) -> void:
	_terrain = terrain
	kind = spec.kind
	if kind == Kind.RAMP:
		var a: Vector2 = spec.a_xz
		var b: Vector2 = spec.b_xz
		var span := a.distance_to(b)
		var direction := (b - a) / span
		_crest_start = maxf(span - 0.35, span * 0.86)
		_crest_end = span + 0.25
		_length = _crest_end + BACK_DROP
		_flat_width = spec.half_width * 0.84
		_outer_width = spec.half_width + 0.65
		_spine = PackedVector2Array([a, a + direction * _length])
		_top_y = spec.top_y
		_rise = _top_y - spec.base_y
		if spec.has("spine_base_y") and (spec.spine_base_y as PackedFloat32Array).size() >= 2:
			_bases = spec.spine_base_y
		else:
			_bases = PackedFloat32Array([spec.base_y, spec.base_y])
	elif kind == Kind.SPIRE:
		var center_xz: Vector2 = spec.center_xz
		_spine = PackedVector2Array([center_xz])
		_bases = PackedFloat32Array([spec.base_y])
		_rise = spec.height
		_outer_width = maxf(spec.radius, 0.5)
		_flat_width = _outer_width * 0.25
		_length = _outer_width * 2.0
		_spire_power = float(spec.get("power", 1.85))
		_laterals = PackedVector2Array([Vector2.RIGHT])
		_negative_width = _outer_width
		_positive_width = _outer_width
		return
	else:
		var points: PackedVector2Array = spec.spine_xz
		var base_heights: PackedFloat32Array = spec.spine_base_y
		var distances := PackedFloat32Array([0.0])
		for i in range(1, points.size()):
			_length += points[i].distance_to(points[i - 1])
			distances.append(_length)
		var segment := 0
		var arc_steps := ARC_PREVIEW_STEPS if preview else ARC_STEPS
		for i in arc_steps + 1:
			var distance := _length * i / arc_steps
			while segment < points.size() - 2 and distances[segment + 1] <= distance:
				segment += 1
			var t := inverse_lerp(distances[segment], distances[segment + 1], distance)
			_spine.append(points[segment].lerp(points[segment + 1], t))
			_bases.append(lerpf(base_heights[segment], base_heights[segment + 1], t))
		_rise = spec.wall_height
		_curve_sign = signf(spec.get("curve_sign", 0.0))
		_flat_width = maxf(spec.half_thickness * 0.65, 0.55)
		_outer_width = arc_apron_width(_rise, spec.half_thickness)
		if is_zero_approx(_curve_sign):
			_outer_width = _flat_width + maxf(_rise * 0.58, spec.half_thickness * 2.1)
	for i in _spine.size():
		var direction := (_spine[mini(i + 1, _spine.size() - 1)] - _spine[maxi(0, i - 1)]).normalized()
		_laterals.append(Vector2(-direction.y, direction.x))
	_negative_width = _outer_width
	_positive_width = _outer_width
	if kind == Kind.ARC_WALL:
		# Keep the inside bank from folding across itself on tight curves.
		for i in _spine.size() - 1:
			var delta := _spine[i + 1] - _spine[i]
			var turn := _laterals[i + 1] - _laterals[i]
			var turn_rate := turn.cross(_laterals[i])
			var run := minf(delta.cross(_laterals[i]), delta.cross(_laterals[i + 1]))
			if absf(turn_rate) > 0.000001:
				var limit := maxf(run * 0.9 / absf(turn_rate), 0.05)
				if turn_rate > 0.0:
					_negative_width = minf(_negative_width, limit)
				else:
					_positive_width = minf(_positive_width, limit)
		if _curve_sign > 0.0:
			_negative_width = minf(_negative_width, _positive_width * 0.45)
		elif _curve_sign < 0.0:
			_positive_width = minf(_positive_width, _negative_width * 0.45)


static func arc_apron_width(height: float, half_thickness: float) -> float:
	return maxf(half_thickness * 0.65, 0.55) + maxf(height * 0.72, half_thickness * 2.1)


static func ramp_profile(t: float) -> float:
	return pow(clampf(t, 0.0, 1.0), RAMP_CURVE_POWER)


static func ramp_profile_derivative(t: float) -> float:
	return RAMP_CURVE_POWER * pow(clampf(t, 0.0, 1.0), RAMP_CURVE_POWER - 1.0)


func eval_ramp_weight(u: float, v_abs: float) -> float:
	if u <= 0.0 or u >= _length or v_abs >= _outer_width:
		return 0.0
	var long_w := 1.0
	if u < _crest_start:
		var t := clampf(u / maxf(_crest_start, 0.05), 0.0, 1.0)
		long_w = ramp_profile(t)
	elif u > _crest_end:
		long_w = 0.5 + 0.5 * cos((u - _crest_end) / BACK_DROP * PI)
	var lat_w := 0.5 + 0.5 * cos(clampf((v_abs - _flat_width) / (_outer_width - _flat_width), 0.0, 1.0) * PI)
	return long_w * lat_w


func _weight(u: float, v: float) -> float:
	var side := absf(v)
	if kind == Kind.RAMP:
		return eval_ramp_weight(u, side)
	var end_taper := clampf(_length * 0.22, 4.8, 7.2)
	var exit_taper := end_taper if is_zero_approx(_curve_sign) else clampf(_length * 0.12, 3.2, 4.8)
	var end_t := clampf(minf(u / end_taper, (_length - u) / exit_taper), 0.0, 1.0)
	if end_t <= 0.0:
		return 0.0
	var end_h := pow(0.5 - 0.5 * cos(end_t * PI), 1.35)
	if not is_zero_approx(_curve_sign):
		var bank := clampf((_outer_width - side) / (_outer_width - _flat_width), 0.0, 1.0)
		if v * _curve_sign >= 0.0:
			# Round the steep bank into the flat lip over its last 10%.
			var shoulder := maxf(bank - 0.9, 0.0)
			var t := (bank - shoulder * shoulder * 5.0) / 0.95 * 0.985
			var quarter := (1.0 - sqrt(maxf(0.0, 1.0 - t * t))) / (1.0 - sqrt(1.0 - 0.985 * 0.985))
			var power := pow(t / 0.985, 2.35)
			return end_h * lerpf(power, quarter, QUARTER_PIPE_BLEND)
		return end_h * smoothstep(0.0, 1.0, bank)
	var end_w := lerpf(0.22, 1.0, sqrt(end_t))
	var eff_flat := _flat_width * end_w
	var eff_outer := maxf(_outer_width * end_w, eff_flat + 0.25)
	if side >= eff_outer:
		return 0.0
	if side <= eff_flat:
		return end_h * (0.96 + 0.04 * cos(side / maxf(eff_flat, 0.01) * PI * 0.5))
	# Match the dome at its shoulder so the bank has no height discontinuity.
	return end_h * 0.96 * pow(clampf((eff_outer - side) / maxf(eff_outer - eff_flat, 0.05), 0.0, 1.0), 2.2)


func _surface_y(base: float, ground: float, weight: float) -> float:
	if kind == Kind.RAMP:
		var crest_y := maxf(_top_y, ground + 0.35)
		return lerpf(ground, crest_y, weight)
	var peak_y := maxf(base + _rise, ground + _rise * 0.35)
	return lerpf(ground, peak_y, weight) - _skirt_depth() * (1.0 - smoothstep(0.0, 0.08, weight))


func _skirt_depth() -> float:
	return 0.25 if kind == Kind.SPIRE or (kind == Kind.ARC_WALL and is_zero_approx(_curve_sign)) else 0.0


func _ramp_base_y(u: float) -> float:
	# The sampled span ends at the tip, before the rounded back.
	var sample := clampf(u / (_crest_end - 0.25), 0.0, 1.0) * (_bases.size() - 1)
	var segment := mini(floori(sample), _bases.size() - 2)
	return lerpf(_bases[segment], _bases[segment + 1], sample - segment)


func _effective_ground(base: float, ground: float, elevated: bool) -> float:
	# Only elevated supports should raise the low side of a cross-slope.
	return maxf(ground, base - 0.15) if elevated and base > ground + 0.15 else ground


func _build_arrays(preview: bool) -> Array:
	var u_steps := 14 if kind == Kind.SPIRE else ((24 if preview else 32) if kind == Kind.RAMP else (ARC_PREVIEW_STEPS if preview else ARC_STEPS))
	var v_steps := (24 if preview else 28) if kind == Kind.SPIRE else ((8 if preview else 10) if kind == Kind.RAMP else (10 if preview else 12))
	var stride := v_steps + 1
	var vert_count := (u_steps + 1) * stride
	var index_count := u_steps * v_steps * 6
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var rises := PackedFloat32Array()
	var indices := PackedInt32Array()
	vertices.resize(vert_count)
	normals.resize(vert_count)
	colors.resize(vert_count)
	uv.resize(vert_count)
	uv2.resize(vert_count)
	rises.resize(vert_count)
	indices.resize(index_count)
	var vi := 0
	var ii := 0
	for i in u_steps + 1:
		var uf := float(i) / u_steps
		var u := uf * _length
		if kind == Kind.RAMP:
			# Reserve rows for the crest and rounded back, even for very long ramps.
			var face_steps := u_steps - 8
			if i <= face_steps:
				u = _crest_start * i / face_steps
			elif i <= face_steps + 2:
				u = lerpf(_crest_start, _crest_end, (i - face_steps) / 2.0)
			else:
				u = lerpf(_crest_end, _length, (i - face_steps - 2) / 6.0)
			uf = u / _length
		var center := _spine[0] if kind == Kind.SPIRE else (_spine[i] if kind == Kind.ARC_WALL else _spine[0].lerp(_spine[1], uf))
		var lateral := _laterals[i] if kind == Kind.ARC_WALL else _laterals[0]
		var base := _bases[i] if kind == Kind.ARC_WALL else _bases[0]
		var support_center := center
		if kind == Kind.RAMP:
			base = _ramp_base_y(u)
			support_center = _spine[0].lerp(_spine[1], minf(u, _crest_end - 0.25) / _length)
		var elevated: bool = base > _terrain._sample_base_height_local(support_center) + 0.15
		for j in v_steps + 1:
			var vf := float(j) / v_steps
			var xz: Vector2
			var weight: float
			if kind == Kind.SPIRE:
				var r_t := maxf(uf, 0.004)
				var theta := vf * TAU
				xz = center + Vector2(cos(theta), sin(theta)) * (r_t * _outer_width)
				weight = pow(0.5 + 0.5 * cos(r_t * PI), _spire_power)
			else:
				var center_step := j - (v_steps >> 1)
				var bank_step := absi(center_step)
				var side := _flat_width * bank_step / 2.0
				if bank_step > 2:
					side = lerpf(_flat_width, _outer_width, float(bank_step - 2) / ((v_steps >> 1) - 2))
				side *= signf(center_step)
				var width := _negative_width if side < 0.0 else _positive_width
				xz = center + lateral * (side * width / _outer_width)
				weight = _weight(u, side)
			var ground: float = _terrain._sample_base_height_local(xz)
			var effective_ground := _effective_ground(base, ground, elevated)
			var y := _surface_y(base, effective_ground, weight)
			vertices[vi] = Vector3(xz.x, y, xz.y)
			var rise := maxf(y - effective_ground, 0.0)
			# The preview shader reads profile and rise in meters from UV.
			uv[vi] = Vector2(weight, rise) if preview else Vector2(uf, vf)
			uv2[vi] = Vector2.ZERO
			colors[vi] = (Color(weight, clampf(rise / maxf(_rise, 0.001), 0.0, 1.0), 1.0, 0.0)
				if preview else Color(1.0, 4.0 * weight * (1.0 - weight), 1.0, 0.0))
			rises[vi] = rise
			if j > 0 and i > 0:
				indices[ii] = vi - stride - 1
				indices[ii + 1] = vi - 1
				indices[ii + 2] = vi
				indices[ii + 3] = vi - stride - 1
				indices[ii + 4] = vi
				indices[ii + 5] = vi - stride
				ii += 6
			vi += 1
	var volume := 0.0
	for i in range(0, indices.size(), 3):
		var a := indices[i]
		var b := indices[i + 1]
		var c := indices[i + 2]
		var normal := (vertices[c] - vertices[a]).cross(vertices[b] - vertices[a])
		# Godot's front faces are clockwise. Keep folded arc sections outward.
		if normal.y < 0.0:
			indices[i + 1] = c
			indices[i + 2] = b
			normal = -normal
		normals[a] += normal
		normals[b] += normal
		normals[c] += normal
		volume += normal.y * (rises[a] + rises[b] + rises[c]) / 6.0
	for i in vertices.size():
		normals[i] = normals[i].normalized()
		if not preview:
			colors[i].b = clampf(0.45 + normals[i].y * 0.55, 0.25, 1.0)
	if not preview:
		aabb = AABB(vertices[0], Vector3.ZERO)
		for vertex in vertices:
			aabb = aabb.expand(vertex)
		origin_local = aabb.get_center()
		position = origin_local
		_erupt_base_y = _bases[0] - origin_local.y
		approx_radius = Vector2(aabb.size.x, aabb.size.z).length() * 0.5
		approx_volume = maxf(1.0, volume)
		for i in vertices.size():
			vertices[i] -= position
		_strip_index_count = v_steps * 6
		for i in u_steps:
			var first := i * stride
			var bounds := AABB(vertices[first], Vector3.ZERO)
			for j in range(first + 1, first + stride * 2):
				bounds = bounds.expand(vertices[j])
			_strip_bounds.append(bounds)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_TEX_UV2] = uv2
	arrays[Mesh.ARRAY_INDEX] = indices
	return arrays


func begin_erupt(duration: float) -> void:
	_erupt_elapsed = 0.0
	_erupt_duration = duration
	if _visual != null and duration > 0.0:
		_set_visual_height(0.08)
		set_process(true)


func _process(delta: float) -> void:
	var keep_processing := false
	if _erupt_duration > 0.0 and _erupt_elapsed < _erupt_duration:
		_erupt_elapsed += delta
		var t := clampf(_erupt_elapsed / _erupt_duration, 0.0, 1.0)
		_set_visual_height(lerpf(0.08, 1.0, 1.0 - pow(1.0 - t, 3.0)))
		if t < 1.0:
			keep_processing = true
	if resonance_timer > 0.0:
		resonance_timer = maxf(0.0, resonance_timer - delta)
		if is_instance_valid(_visual):
			_visual.set_instance_shader_parameter(&"resonance_glow", clampf(resonance_timer / 3.0, 0.0, 1.0))
		if resonance_timer > 0.0:
			keep_processing = true
	if not keep_processing:
		set_process(false)


func set_resonance(duration: float) -> void:
	resonance_timer = maxf(0.0, duration)
	if is_instance_valid(_visual):
		_visual.set_instance_shader_parameter(&"resonance_glow", clampf(resonance_timer / 3.0, 0.0, 1.0))
	if resonance_timer > 0.0:
		set_process(true)


func _set_visual_height(factor: float) -> void:
	_visual.scale.y = factor
	_visual.position.y = _erupt_base_y * (1.0 - factor)


func set_magnet_state(new_state: int) -> void:
	if new_state < MagnetState.RAW or new_state > MagnetState.REPULSOR or magnet_state == new_state:
		return
	magnet_state = new_state
	hardened = magnet_state == MagnetState.HARDENED
	unstable = magnet_state == MagnetState.VOLATILE
	if is_instance_valid(_visual):
		_visual.set_instance_shader_parameter(&"magnet_state", magnet_state)


func set_magnetic_state(is_hardened: bool, is_unstable: bool) -> void:
	set_magnet_state(MagnetState.HARDENED if is_hardened else (MagnetState.VOLATILE if is_unstable else MagnetState.RAW))


func is_hardened() -> bool:
	return hardened


func is_unstable() -> bool:
	return unstable


func get_magnet_state() -> int:
	return magnet_state


func shift_local(offset: Vector3) -> void:
	position += offset
	origin_local += offset
	aabb.position += offset
	var xz := Vector2(offset.x, offset.z)
	for i in _spine.size():
		_spine[i] += xz
	for i in _bases.size():
		_bases[i] += offset.y
	_top_y += offset.y


func _in_bounds(xz: Vector2, pad: float) -> bool:
	return xz.x >= aabb.position.x - pad and xz.x <= aabb.end.x + pad \
		and xz.y >= aabb.position.z - pad and xz.y <= aabb.end.z + pad


func _ramp_coords(xz: Vector2) -> Vector2:
	var offset := xz - _spine[0]
	var lateral := _laterals[0]
	return Vector2(offset.dot(Vector2(lateral.y, -lateral.x)), offset.dot(lateral))


func _arc_coords(xz: Vector2, index: int, pad: float) -> Vector2:
	# Invert the strip between successive lateral frames.
	var delta := _spine[index + 1] - _spine[index]
	var lateral := _laterals[index]
	var turn := _laterals[index + 1] - lateral
	var offset := xz - _spine[index]
	var a := -delta.cross(turn)
	var b := offset.cross(turn) - delta.cross(lateral)
	var c := offset.cross(lateral)
	var roots: Array[float] = []
	if absf(a) < 0.000001:
		if absf(b) > 0.000001:
			roots.append(-c / b)
	else:
		var discriminant := b * b - 4.0 * a * c
		if discriminant >= 0.0:
			var root := sqrt(discriminant)
			roots.assign([(-b - root) / (2.0 * a), (-b + root) / (2.0 * a)])
	var along_pad := (pad if index == 0 else 0.0) / maxf(delta.length(), 0.001)
	var end_pad := (pad if index == _spine.size() - 2 else 0.0) / maxf(delta.length(), 0.001)
	for t in roots:
		if t < -along_pad - 0.0001 or t > 1.0001 + end_pad:
			continue
		var axis := lateral + turn * t
		var side := (offset - delta * t).dot(axis) / maxf(axis.length_squared(), 0.000001)
		var width := _negative_width if side < 0.0 else _positive_width
		if absf(side) <= width + pad + 0.0001:
			return Vector2(t, side * _outer_width / width)
	return Vector2.INF


func contains_local_xz(local_xz: Vector2, pad: float = 0.0) -> bool:
	if not _in_bounds(local_xz, pad):
		return false
	if kind == Kind.SPIRE:
		return local_xz.distance_to(_spine[0]) <= _outer_width + pad
	if kind == Kind.RAMP:
		var uv := _ramp_coords(local_xz)
		return uv.x >= -pad and uv.x <= _length + pad and absf(uv.y) <= _outer_width + pad
	for i in _spine.size() - 1:
		if _arc_coords(local_xz, i, pad).is_finite():
			return true
	return false


func sample_height_local(local_xz: Vector2) -> float:
	if not _in_bounds(local_xz, 0.0001):
		return -INF
	if kind == Kind.SPIRE:
		var dist := local_xz.distance_to(_spine[0])
		if dist > _outer_width + 0.0001:
			return -INF
		var t := clampf(dist / maxf(_outer_width, 0.01), 0.0, 1.0)
		var w := pow(0.5 + 0.5 * cos(t * PI), _spire_power)
		return _sample_surface_y(_bases[0], local_xz, _spine[0], w)
	if kind == Kind.RAMP:
		var uv := _ramp_coords(local_xz)
		if uv.x < -0.0001 or uv.x > _length + 0.0001 or absf(uv.y) > _outer_width + 0.0001:
			return -INF
		var center := _spine[0].lerp(_spine[1], clampf(uv.x, 0.0, _crest_end - 0.25) / _length)
		return _sample_surface_y(_ramp_base_y(uv.x), local_xz, center, _weight(uv.x, uv.y))
	var highest := -INF
	for i in _spine.size() - 1:
		var uv := _arc_coords(local_xz, i, 0.0)
		if uv.is_finite():
			var u := (i + uv.x) * _length / ARC_STEPS
			var base := lerpf(_bases[i], _bases[i + 1], uv.x)
			var center := _spine[i].lerp(_spine[i + 1], uv.x)
			highest = maxf(highest, _sample_surface_y(base, local_xz, center, _weight(u, uv.y)))
	return highest


func _sample_surface_y(base: float, xz: Vector2, center: Vector2, weight: float) -> float:
	var ground: float = _terrain._sample_base_height_local(xz)
	var elevated: bool = base > _terrain._sample_base_height_local(center) + 0.15
	return _surface_y(base, _effective_ground(base, ground, elevated), weight)


func sample_normal_local(local_xz: Vector2) -> Vector3:
	if not contains_local_xz(local_xz, 0.0001):
		return Vector3.ZERO
	const EPS := 0.18
	var dx := Vector2(EPS, 0.0)
	var dz := Vector2(0.0, EPS)
	return Vector3(_normal_height(local_xz - dx) - _normal_height(local_xz + dx),
		2.0 * EPS, _normal_height(local_xz - dz) - _normal_height(local_xz + dz)).normalized()


func _normal_height(xz: Vector2) -> float:
	var y := sample_height_local(xz)
	if y == -INF:
		return _terrain._sample_base_height_local(xz) - _skirt_depth()
	return y


func closest_point_and_normal_local(local_pos: Vector3, max_dist: float = INF) -> Dictionary:
	var best_sq := max_dist * max_dist
	var point := Vector3.INF
	var normal := Vector3.UP
	if _in_bounds(Vector2(local_pos.x, local_pos.z), max_dist) \
			and local_pos.y >= aabb.position.y - max_dist and local_pos.y <= aabb.end.y + max_dist:
		var vertices: PackedVector3Array = _arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = _arrays[Mesh.ARRAY_INDEX]
		var target := local_pos - position
		var i := 0
		while i < indices.size():
			if i % _strip_index_count == 0 and best_sq < INF:
				var bounds := _strip_bounds[int(i / float(_strip_index_count))]
				var nearest := target.clamp(bounds.position, bounds.end)
				if nearest.distance_squared_to(target) > best_sq:
					i += _strip_index_count
					continue
			var a := vertices[indices[i]]
			var b := vertices[indices[i + 1]]
			var c := vertices[indices[i + 2]]
			i += 3
			var face_normal := (c - a).cross(b - a).normalized()
			var plane_dist := (target - a).dot(face_normal)
			if plane_dist * plane_dist > best_sq:
				continue
			var candidate := target - face_normal * plane_dist
			if face_normal.is_zero_approx() or (candidate - a).cross(b - a).dot(face_normal) < 0.0 \
					or (candidate - b).cross(c - b).dot(face_normal) < 0.0 \
					or (candidate - c).cross(a - c).dot(face_normal) < 0.0:
				var corners := [a, b, c]
				for edge in [Vector2i(0, 1), Vector2i(1, 2), Vector2i(2, 0)]:
					var on_edge := Geometry3D.get_closest_point_to_segment(target, corners[edge.x], corners[edge.y])
					var edge_sq := on_edge.distance_squared_to(target)
					if edge_sq <= best_sq:
						best_sq = edge_sq
						point = on_edge + position
						normal = face_normal
				continue
			var dist_sq := candidate.distance_squared_to(target)
			if dist_sq <= best_sq:
				best_sq = dist_sq
				point = candidate + position
				normal = face_normal
	if point.is_finite():
		var smooth_normal := sample_normal_local(Vector2(point.x, point.z))
		if not smooth_normal.is_zero_approx():
			normal = smooth_normal
	return {"hit": point.is_finite(), "dist_sq": best_sq, "point": point, "normal": normal}
