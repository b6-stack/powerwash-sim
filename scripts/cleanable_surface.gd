class_name CleanableSurface
extends MeshInstance3D

## A 3D surface that starts covered in dirt and can be washed clean by spraying.
## Works with PlaneMesh, BoxMesh (auto-converted to non-overlapping UV atlas), or ArrayMesh.

signal progress_changed(surface_name: String, ratio: float)
signal completed(surface_name: String)

@export var surface_title: String = "Surface"
@export var mask_resolution: int = 128
@export var clean_color: Color = Color(0.85, 0.87, 0.90)
@export var dirt_color: Color = Color(0.24, 0.20, 0.14)
@export var grime_accent: Color = Color(0.14, 0.17, 0.10)
@export var uv_scale: float = 4.0
@export var box_size: Vector3 = Vector3.ZERO ## If non-zero, generates a cleanable box with non-overlapping UVs.
@export var completion_threshold: float = 0.97

var is_completed: bool = false
var _mask_image: Image
var _mask_texture: ImageTexture
var _shader_mat: ShaderMaterial
var _mdt: MeshDataTool
var _tri_count: int = 0
var _dirty_tex: bool = false
var _cleaned_count: int = 0
var _total_pixels: int = 0
var _flash_timer: float = 0.0


func _ready() -> void:
	add_to_group("cleanable")
	_setup_mesh()
	_setup_mask_and_material()
	_ensure_collision()


func _process(delta: float) -> void:
	if _dirty_tex:
		_mask_texture.update(_mask_image)
		_dirty_tex = false
		var ratio := get_clean_ratio()
		progress_changed.emit(surface_title, ratio)
		if ratio >= completion_threshold and not is_completed:
			_complete_surface()

	if _flash_timer > 0.0:
		_flash_timer = maxf(0.0, _flash_timer - delta * 2.5)
		_shader_mat.set_shader_parameter("flash_amount", _flash_timer)


func _setup_mesh() -> void:
	var arr_mesh: ArrayMesh
	if box_size != Vector3.ZERO:
		arr_mesh = _build_atlas_box_mesh(box_size)
		mesh = arr_mesh
	elif mesh is ArrayMesh:
		arr_mesh = mesh
	elif mesh != null:
		arr_mesh = ArrayMesh.new()
		arr_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, mesh.get_mesh_arrays())
		mesh = arr_mesh

	if arr_mesh != null and arr_mesh.get_surface_count() > 0:
		_mdt = MeshDataTool.new()
		_mdt.create_from_surface(arr_mesh, 0)
		_tri_count = _mdt.get_face_count()


func _setup_mask_and_material() -> void:
	_mask_image = Image.create(mask_resolution, mask_resolution, false, Image.FORMAT_L8)
	_mask_image.fill(Color(0.0, 0.0, 0.0, 1.0))
	_mask_texture = ImageTexture.create_from_image(_mask_image)
	_total_pixels = mask_resolution * mask_resolution

	_shader_mat = ShaderMaterial.new()
	_shader_mat.shader = preload("res://shaders/cleanable_surface.gdshader")
	_shader_mat.set_shader_parameter("mask_tex", _mask_texture)
	_shader_mat.set_shader_parameter("clean_color", clean_color)
	_shader_mat.set_shader_parameter("dirt_color", dirt_color)
	_shader_mat.set_shader_parameter("grime_accent", grime_accent)
	_shader_mat.set_shader_parameter("uv_scale", uv_scale)
	material_override = _shader_mat


func _ensure_collision() -> void:
	for child in get_children():
		if child is StaticBody3D:
			return
	if mesh == null:
		return
	var body := StaticBody3D.new()
	body.name = "CleanableBody"
	var col := CollisionShape3D.new()
	col.shape = mesh.create_trimesh_shape()
	body.add_child(col)
	add_child(body)


func get_clean_ratio() -> float:
	if is_completed:
		return 1.0
	if _total_pixels <= 0:
		return 0.0
	return clampf(float(_cleaned_count) / float(_total_pixels), 0.0, 1.0)


func apply_spray(world_pos: Vector3, world_normal: Vector3, radius_uv: float, strength: float) -> void:
	if is_completed or _mdt == null:
		return

	var local_pos := to_local(world_pos)
	var local_norm := (global_transform.basis.inverse() * world_normal).normalized()
	var uv := _world_point_to_uv(local_pos, local_norm)
	if uv.x < 0.0:
		return

	_paint_circle(uv, radius_uv, strength)


func _world_point_to_uv(local_pos: Vector3, local_norm: Vector3) -> Vector2:
	var best_dist := INF
	var best_uv := Vector2(-1.0, -1.0)

	for f in range(_tri_count):
		var fn := _mdt.get_face_normal(f)
		if fn.dot(local_norm) < 0.25:
			continue

		var i0 := _mdt.get_face_vertex(f, 0)
		var i1 := _mdt.get_face_vertex(f, 1)
		var i2 := _mdt.get_face_vertex(f, 2)

		var v0 := _mdt.get_vertex(i0)
		var v1 := _mdt.get_vertex(i1)
		var v2 := _mdt.get_vertex(i2)

		var b := _barycentric(local_pos, v0, v1, v2)
		if b.x >= -0.05 and b.y >= -0.05 and b.z >= -0.05:
			var proj := v0 * b.x + v1 * b.y + v2 * b.z
			var d := local_pos.distance_squared_to(proj)
			if d < best_dist:
				best_dist = d
				var uv0 := _mdt.get_vertex_uv(i0)
				var uv1 := _mdt.get_vertex_uv(i1)
				var uv2 := _mdt.get_vertex_uv(i2)
				best_uv = uv0 * b.x + uv1 * b.y + uv2 * b.z

	return best_uv


static func _barycentric(p: Vector3, a: Vector3, b: Vector3, c: Vector3) -> Vector3:
	var v0 := b - a
	var v1 := c - a
	var v2 := p - a
	var d00 := v0.dot(v0)
	var d01 := v0.dot(v1)
	var d11 := v1.dot(v1)
	var d20 := v2.dot(v0)
	var d21 := v2.dot(v1)
	var denom := d00 * d11 - d01 * d01
	if absf(denom) < 1e-6:
		return Vector3(-1.0, -1.0, -1.0)
	var v := (d11 * d20 - d01 * d21) / denom
	var w := (d00 * d21 - d01 * d20) / denom
	var u := 1.0 - v - w
	return Vector3(u, v, w)


func _paint_circle(uv: Vector2, radius_uv: float, strength: float) -> void:
	var cx := int(uv.x * float(mask_resolution))
	var cy := int(uv.y * float(mask_resolution))
	var r_px := maxi(1, int(ceilf(radius_uv * float(mask_resolution))))
	var r_sq := float(r_px * r_px)

	var min_x := maxi(0, cx - r_px)
	var max_x := mini(mask_resolution - 1, cx + r_px)
	var min_y := maxi(0, cy - r_px)
	var max_y := mini(mask_resolution - 1, cy + r_px)

	var changed := false
	for y in range(min_y, max_y + 1):
		var dy := float(y - cy)
		for x in range(min_x, max_x + 1):
			var dx := float(x - cx)
			var dist_sq := dx * dx + dy * dy
			if dist_sq > r_sq:
				continue

			var falloff := 1.0 - sqrt(dist_sq) / float(r_px)
			var cur := _mask_image.get_pixel(x, y).r
			if cur >= 0.99:
				continue
			var nxt := clampf(cur + falloff * strength, 0.0, 1.0)
			if nxt > cur:
				if cur < 0.85 and nxt >= 0.85:
					_cleaned_count += 1
				_mask_image.set_pixel(x, y, Color(nxt, nxt, nxt, 1.0))
				changed = true

	if changed:
		_dirty_tex = true


func _complete_surface() -> void:
	is_completed = true
	_mask_image.fill(Color(1.0, 1.0, 1.0, 1.0))
	_mask_texture.update(_mask_image)
	_dirty_tex = false
	_cleaned_count = _total_pixels
	_flash_timer = 1.0
	progress_changed.emit(surface_title, 1.0)
	completed.emit(surface_title)


static func _build_atlas_box_mesh(size: Vector3) -> ArrayMesh:
	## Builds a box whose 6 faces occupy a 3x2 UV atlas so spraying one face never cleans another.
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var hz := size.z * 0.5

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var faces := [
		# [normal, right, up, center, tile_x, tile_y]
		[Vector3(0, 0, 1), Vector3(hx, 0, 0), Vector3(0, hy, 0), Vector3(0, 0, hz), 0, 0],
		[Vector3(0, 0, -1), Vector3(-hx, 0, 0), Vector3(0, hy, 0), Vector3(0, 0, -hz), 1, 0],
		[Vector3(1, 0, 0), Vector3(0, 0, -hz), Vector3(0, hy, 0), Vector3(hx, 0, 0), 2, 0],
		[Vector3(-1, 0, 0), Vector3(0, 0, hz), Vector3(0, hy, 0), Vector3(-hx, 0, 0), 0, 1],
		[Vector3(0, 1, 0), Vector3(hx, 0, 0), Vector3(0, 0, -hz), Vector3(0, hy, 0), 1, 1],
		[Vector3(0, -1, 0), Vector3(hx, 0, 0), Vector3(0, 0, hz), Vector3(0, -hy, 0), 2, 1],
	]

	var tw := 1.0 / 3.0
	var th := 0.5
	var pad := 0.01

	for f in faces:
		var n: Vector3 = f[0]
		var r: Vector3 = f[1]
		var u: Vector3 = f[2]
		var c: Vector3 = f[3]
		var tx: float = float(f[4]) * tw
		var ty: float = float(f[5]) * th

		var p0 := c - r - u
		var p1 := c + r - u
		var p2 := c + r + u
		var p3 := c - r + u

		var uv0 := Vector2(tx + pad, ty + th - pad)
		var uv1 := Vector2(tx + tw - pad, ty + th - pad)
		var uv2 := Vector2(tx + tw - pad, ty + pad)
		var uv3 := Vector2(tx + pad, ty + pad)

		st.set_normal(n); st.set_uv(uv0); st.add_vertex(p0)
		st.set_normal(n); st.set_uv(uv1); st.add_vertex(p1)
		st.set_normal(n); st.set_uv(uv2); st.add_vertex(p2)

		st.set_normal(n); st.set_uv(uv0); st.add_vertex(p0)
		st.set_normal(n); st.set_uv(uv2); st.add_vertex(p2)
		st.set_normal(n); st.set_uv(uv3); st.add_vertex(p3)

	return st.commit()
