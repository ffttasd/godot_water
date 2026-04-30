@tool
extends MeshInstance3D

@export_group("Material Flow")
@export var surface_index: int = 0:
	set(value):
		surface_index = max(value, 0)
		_reset_material_state()
		_refresh_surface(true)
@export var uv_flow_speed: Vector2 = Vector2(0.16, 0.0)
@export_range(0.1, 20.0, 0.05) var noise_frequency: float = 3.0:
	set(value):
		noise_frequency = maxf(value, 0.1)
		_apply_noise_frequency()

@export_group("Base Wave")
@export var animate_surface: bool = true:
	set(value):
		animate_surface = value
		_refresh_surface(true)
@export var wave_direction: Vector2 = Vector2(1.0, 0.28):
	set(value):
		wave_direction = value
		_refresh_surface()
@export_range(0.0, 0.2, 0.001) var base_wave_height: float = 0.018:
	set(value):
		base_wave_height = value
		_refresh_surface()
@export_range(0.2, 8.0, 0.01) var base_wave_length: float = 2.4:
	set(value):
		base_wave_length = maxf(value, 0.01)
		_refresh_surface()
@export_range(0.0, 4.0, 0.01) var base_wave_speed: float = 0.42:
	set(value):
		base_wave_speed = value
		_refresh_surface()

@export_group("Fine Wave")
@export_range(0.0, 0.12, 0.001) var detail_wave_height: float = 0.007:
	set(value):
		detail_wave_height = value
		_refresh_surface()
@export_range(0.15, 4.0, 0.01) var detail_wave_length: float = 0.72:
	set(value):
		detail_wave_length = maxf(value, 0.01)
		_refresh_surface()
@export_range(0.0, 6.0, 0.01) var detail_wave_speed: float = 0.9:
	set(value):
		detail_wave_speed = value
		_refresh_surface()

@export_group("Foot Ripple")
@export var player_path: NodePath
@export var player_ripple_enabled: bool = true
@export_range(0.02, 1.2, 0.01) var player_ripple_spawn_distance: float = 0.34
@export_range(0.0, 3.0, 0.01) var player_ripple_min_speed: float = 0.18
@export_range(0.1, 6.0, 0.05) var player_ripple_speed_reference: float = 1.6
@export_range(0.0, 0.2, 0.001) var player_ripple_strength: float = 0.045
@export_range(0.2, 3.0, 0.01) var player_ripple_lifetime: float = 1.18
@export_range(0.0, 1.0, 0.01) var player_ripple_start_radius: float = 0.08
@export_range(0.0, 4.0, 0.01) var player_ripple_expand_speed: float = 1.08
@export_range(0.03, 1.0, 0.01) var player_ripple_ring_width: float = 0.2
@export_range(1, 16, 1) var max_player_ripples: int = 8
@export_range(0.0, 2.5, 0.01) var player_ripple_surface_margin: float = 0.35

@export_group("Foam")
@export var foam_enabled: bool = true
@export var foam_color: Color = Color(0.78, 0.94, 1.0, 0.34)
@export_range(0.0, 3.0, 0.01) var foam_min_speed: float = 0.34
@export_range(0.1, 2.0, 0.01) var foam_lifetime: float = 0.58
@export_range(0.02, 1.0, 0.01) var foam_start_radius: float = 0.1
@export_range(0.0, 3.0, 0.01) var foam_expand_speed: float = 0.62
@export_range(12, 96, 1) var foam_segments: int = 48
@export_range(0.0, 0.1, 0.001) var foam_surface_offset: float = 0.018

var _standard_material: StandardMaterial3D
var _shader_material: ShaderMaterial
var _shader_offset := Vector2.ZERO
var _source_mesh: Mesh
var _animated_mesh: ArrayMesh
var _base_arrays: Array = []
var _base_vertices := PackedVector3Array()
var _primitive_type := Mesh.PRIMITIVE_TRIANGLES
var _water_time := 0.0
var _previous_player_position := Vector3.ZERO
var _last_ripple_spawn_xz := Vector2.ZERO
var _has_previous_player_position := false
var _has_last_ripple_spawn := false
var _ripples: Array[Dictionary] = []
var _foam_ring_mesh: ArrayMesh
var _foam_base_material: StandardMaterial3D


func _enter_tree() -> void:
	set_process(true)


func _ready() -> void:
	set_process(true)
	_reset_material_state()
	_ensure_material_override()
	_refresh_surface(true)


func _exit_tree() -> void:
	_restore_source_mesh()
	_clear_foam_nodes()


func _process(delta: float) -> void:
	_apply_material_flow(delta)

	if not animate_surface:
		_restore_source_mesh()
		return

	_prepare_wave_mesh()
	if _animated_mesh == null:
		return

	_water_time += delta
	_update_player_ripple_spawning(delta)
	_update_ripple_events(delta)
	_update_wave_mesh()


func _apply_material_flow(delta: float) -> void:
	_ensure_material_override()
	if _standard_material != null:
		_standard_material.uv1_offset += Vector3(uv_flow_speed.x, uv_flow_speed.y, 0.0) * delta
	elif _shader_material != null:
		_shader_offset += uv_flow_speed * delta
		_shader_material.set_shader_parameter("uv_offset", _shader_offset)


func _reset_material_state() -> void:
	_standard_material = null
	_shader_material = null
	_shader_offset = Vector2.ZERO


func _ensure_material_override() -> void:
	var material := get_active_material(surface_index)
	if material == null:
		return
	if material == _standard_material or material == _shader_material:
		return

	var override_material := get_surface_override_material(surface_index)
	var unique_material: Material = override_material if override_material != null else material.duplicate()
	if override_material == null:
		set_surface_override_material(surface_index, unique_material)

	if unique_material is StandardMaterial3D:
		_standard_material = unique_material
		_shader_material = null
		_apply_noise_frequency()
	elif unique_material is ShaderMaterial:
		_shader_material = unique_material
		_standard_material = null
		var current_offset = _shader_material.get_shader_parameter("uv_offset")
		if current_offset is Vector2:
			_shader_offset = current_offset


func _apply_noise_frequency() -> void:
	if _standard_material == null:
		return
	var uv_scale := Vector3(noise_frequency, noise_frequency, noise_frequency)
	_standard_material.uv1_scale = uv_scale


func _refresh_surface(reset_time: bool = false) -> void:
	if not is_inside_tree():
		return
	if reset_time:
		_water_time = 0.0
		_clear_foam_nodes()
		_ripples.clear()
		_has_last_ripple_spawn = false
	_ensure_material_override()
	if not animate_surface:
		_restore_source_mesh()
		return
	_prepare_wave_mesh()
	if _animated_mesh != null:
		_update_wave_mesh()


func _restore_source_mesh() -> void:
	if _source_mesh != null and mesh == _animated_mesh:
		mesh = _source_mesh


func _prepare_wave_mesh() -> void:
	var current_source := _source_mesh
	if mesh != _animated_mesh:
		current_source = mesh
	if current_source == null:
		return
	if current_source.get_surface_count() <= surface_index:
		return

	if current_source != _source_mesh or _animated_mesh == null:
		_source_mesh = current_source
		if _source_mesh.has_method("surface_get_primitive_type"):
			_primitive_type = _source_mesh.surface_get_primitive_type(surface_index)
		else:
			_primitive_type = Mesh.PRIMITIVE_TRIANGLES
		_base_arrays = _source_mesh.surface_get_arrays(surface_index)
		if _base_arrays.is_empty():
			return
		_base_vertices = _base_arrays[Mesh.ARRAY_VERTEX]
		_animated_mesh = ArrayMesh.new()
		_animated_mesh.add_surface_from_arrays(_primitive_type, _base_arrays)

	if mesh != _animated_mesh:
		mesh = _animated_mesh


func _update_player_ripple_spawning(delta: float) -> void:
	var player := _get_player()
	if player == null or not player_ripple_enabled:
		_has_previous_player_position = false
		return

	var player_position := player.global_position
	var player_xz := Vector2(player_position.x, player_position.z)
	var player_speed := _get_player_speed(player, player_position, delta)

	_previous_player_position = player_position
	_has_previous_player_position = true

	if player_speed < player_ripple_min_speed:
		return
	if not _is_world_xz_inside_surface(player_xz):
		return

	var spawn_distance := INF if not _has_last_ripple_spawn else player_xz.distance_to(_last_ripple_spawn_xz)
	if spawn_distance < player_ripple_spawn_distance:
		return

	_spawn_ripple(player_xz, player_speed)
	_last_ripple_spawn_xz = player_xz
	_has_last_ripple_spawn = true


func _get_player_speed(player: Node3D, player_position: Vector3, delta: float) -> float:
	if player is CharacterBody3D:
		return (player as CharacterBody3D).velocity.length()
	if _has_previous_player_position and delta > 0.0:
		return player_position.distance_to(_previous_player_position) / delta
	return 0.0


func _spawn_ripple(center_xz: Vector2, player_speed: float) -> void:
	var normalized_speed := clampf(player_speed / maxf(player_ripple_speed_reference, 0.001), 0.25, 1.0)
	_ripples.append({
		"center": center_xz,
		"age": 0.0,
		"strength": normalized_speed,
		"foam_node": _spawn_foam_ring(center_xz, normalized_speed) if player_speed >= foam_min_speed else null,
	})

	while _ripples.size() > max_player_ripples:
		_remove_ripple_at(0)


func _update_ripple_events(delta: float) -> void:
	for index in range(_ripples.size() - 1, -1, -1):
		var ripple := _ripples[index]
		ripple["age"] = float(ripple.get("age", 0.0)) + delta
		if float(ripple["age"]) >= player_ripple_lifetime:
			_remove_ripple_at(index)
			continue
		_update_foam_ring(ripple)


func _remove_ripple_at(index: int) -> void:
	var ripple := _ripples[index]
	var foam_node := ripple.get("foam_node", null) as MeshInstance3D
	if foam_node != null and is_instance_valid(foam_node):
		foam_node.queue_free()
	_ripples.remove_at(index)


func _update_wave_mesh() -> void:
	if _base_arrays.is_empty():
		return

	var primary_direction := _get_wave_direction()
	var detail_direction := Vector2(-primary_direction.y, primary_direction.x)
	var y_scale := maxf(global_transform.basis.get_scale().y, 0.001)

	var new_arrays := _base_arrays.duplicate(true)
	var vertices := _base_vertices.duplicate()

	for index in range(vertices.size()):
		var base_vertex := _base_vertices[index]
		var world_vertex := global_transform * base_vertex
		var world_xz := Vector2(world_vertex.x, world_vertex.z)

		var base_phase := world_xz.dot(primary_direction) / maxf(base_wave_length, 0.001) + _water_time * base_wave_speed
		var detail_phase := world_xz.dot(detail_direction) / maxf(detail_wave_length, 0.001) - _water_time * detail_wave_speed
		var world_height := sin(base_phase * TAU) * base_wave_height
		world_height += sin(detail_phase * TAU + 1.3) * detail_wave_height
		world_height += _get_ripple_height(world_xz)

		base_vertex.y += world_height / y_scale
		vertices[index] = base_vertex

	new_arrays[Mesh.ARRAY_VERTEX] = vertices
	_animated_mesh.clear_surfaces()
	_animated_mesh.add_surface_from_arrays(_primitive_type, new_arrays)

	if _standard_material != null:
		set_surface_override_material(surface_index, _standard_material)
	elif _shader_material != null:
		set_surface_override_material(surface_index, _shader_material)


func _get_ripple_height(world_xz: Vector2) -> float:
	if _ripples.is_empty():
		return 0.0

	var height := 0.0
	for ripple in _ripples:
		var age := float(ripple.get("age", 0.0))
		var life_ratio := clampf(age / maxf(player_ripple_lifetime, 0.001), 0.0, 1.0)
		var center := ripple.get("center", Vector2.ZERO) as Vector2
		var radius := player_ripple_start_radius + player_ripple_expand_speed * age
		var distance := world_xz.distance_to(center)
		var offset := distance - radius
		var ring_width := maxf(player_ripple_ring_width, 0.001)
		var ring := exp(-(offset * offset) / (ring_width * ring_width))
		var oscillation := cos(offset / ring_width * PI)
		var decay := pow(1.0 - life_ratio, 1.7)
		height += oscillation * ring * decay * player_ripple_strength * float(ripple.get("strength", 1.0))
	return height


func _spawn_foam_ring(center_xz: Vector2, strength: float) -> MeshInstance3D:
	if Engine.is_editor_hint() or not foam_enabled:
		return null
	if _get_foam_parent() == null:
		return null

	var foam_node := MeshInstance3D.new()
	foam_node.name = "WaterFoamRing"
	foam_node.mesh = _get_foam_ring_mesh()
	foam_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	foam_node.set_surface_override_material(0, _make_foam_material(strength))
	_get_foam_parent().add_child(foam_node)
	foam_node.global_position = Vector3(center_xz.x, global_position.y + foam_surface_offset, center_xz.y)
	foam_node.scale = Vector3.ONE * foam_start_radius
	return foam_node


func _update_foam_ring(ripple: Dictionary) -> void:
	var foam_node := ripple.get("foam_node", null) as MeshInstance3D
	if foam_node == null or not is_instance_valid(foam_node):
		return

	var age := float(ripple.get("age", 0.0))
	var life_ratio := clampf(age / maxf(foam_lifetime, 0.001), 0.0, 1.0)
	if life_ratio >= 1.0:
		foam_node.queue_free()
		ripple["foam_node"] = null
		return

	var center := ripple.get("center", Vector2.ZERO) as Vector2
	var radius := foam_start_radius + foam_expand_speed * age
	var alpha := foam_color.a * pow(1.0 - life_ratio, 1.35) * float(ripple.get("strength", 1.0))
	foam_node.global_position = Vector3(center.x, global_position.y + foam_surface_offset, center.y)
	foam_node.scale = Vector3(radius, 1.0, radius)

	var material := foam_node.get_surface_override_material(0) as StandardMaterial3D
	if material != null:
		material.albedo_color = Color(foam_color.r, foam_color.g, foam_color.b, alpha)


func _make_foam_material(strength: float) -> StandardMaterial3D:
	var material := _get_foam_base_material().duplicate() as StandardMaterial3D
	material.albedo_color = Color(foam_color.r, foam_color.g, foam_color.b, foam_color.a * strength)
	return material


func _get_foam_base_material() -> StandardMaterial3D:
	if _foam_base_material != null:
		return _foam_base_material
	_foam_base_material = StandardMaterial3D.new()
	_foam_base_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_foam_base_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_foam_base_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_foam_base_material.no_depth_test = false
	_foam_base_material.render_priority = 2
	return _foam_base_material


func _get_foam_ring_mesh() -> ArrayMesh:
	var segment_count: int = maxi(foam_segments, 12)
	if _foam_ring_mesh != null and _foam_ring_mesh.get_meta("segments", 0) == segment_count:
		return _foam_ring_mesh

	var vertices := PackedVector3Array()
	var indices := PackedInt32Array()
	var inner_radius := 0.62
	var outer_radius := 1.0

	for index in range(segment_count):
		var angle := TAU * float(index) / float(segment_count)
		var direction := Vector3(cos(angle), 0.0, sin(angle))
		vertices.append(direction * outer_radius)
		vertices.append(direction * inner_radius)

	for index in range(segment_count):
		var next_index: int = (index + 1) % segment_count
		var outer_a: int = index * 2
		var inner_a: int = outer_a + 1
		var outer_b: int = next_index * 2
		var inner_b: int = outer_b + 1
		indices.append_array([outer_a, outer_b, inner_a, inner_a, outer_b, inner_b])

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = indices

	_foam_ring_mesh = ArrayMesh.new()
	_foam_ring_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_foam_ring_mesh.set_meta("segments", segment_count)
	return _foam_ring_mesh


func _clear_foam_nodes() -> void:
	for ripple in _ripples:
		var foam_node := ripple.get("foam_node", null) as MeshInstance3D
		if foam_node != null and is_instance_valid(foam_node):
			foam_node.queue_free()


func _get_foam_parent() -> Node:
	return get_parent()


func _is_world_xz_inside_surface(world_xz: Vector2) -> bool:
	if _source_mesh == null:
		return true
	var aabb := _source_mesh.get_aabb()
	var local_point := to_local(Vector3(world_xz.x, global_position.y, world_xz.y))
	return local_point.x >= aabb.position.x - player_ripple_surface_margin \
		and local_point.x <= aabb.end.x + player_ripple_surface_margin \
		and local_point.z >= aabb.position.z - player_ripple_surface_margin \
		and local_point.z <= aabb.end.z + player_ripple_surface_margin


func _get_player() -> Node3D:
	if String(player_path).is_empty():
		return null
	return get_node_or_null(player_path) as Node3D


func _get_wave_direction() -> Vector2:
	if wave_direction.length_squared() <= 0.000001:
		return Vector2.RIGHT
	return wave_direction.normalized()
