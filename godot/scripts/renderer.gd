class_name FoldRenderer
extends Control

const Maze = preload("res://scripts/maze.gd")
const Motion = preload("res://scripts/motion.gd")
const MAX_RENDER_BALLS := 128
const MAP_DISTANCE := 6.0 * 2.0 / 3.0
const CAMERA_MARGIN := 0.01
var surface: ColorRect
var material_ray: ShaderMaterial
var full_shader: Shader
var shader_variants := {}
var use_web_shaders := false
var needs_box_profiles := false
var box_profile_indices := {}
var subdivision_gpu_keys: Array = []
var subdivision_gpu_data := {}
var box_profile_texture: ImageTexture
var profile_link_texture: ImageTexture
var topology_image: Image
var zoom_texture: ImageTexture
var shape_texture: ImageTexture
var topology_texture: ImageTexture
var ball_image: Image
var ball_texture: ImageTexture
var marks_image: Image
var marks_texture: ImageTexture
var marks: Array = []
var overview_container: SubViewportContainer
var overview_viewport: SubViewport
var overview_camera: Camera3D
var overview_root: Node3D
var face_instances: Array = []
var sphere_instances: MultiMeshInstance3D
var camera_distance := 0.0
var outside := false
var frame: Dictionary
var last_marker := Vector2(-1, -1)
var last_slot := -1
var map_radius := 6.0

func install_subdivision_gpu(bases: Array, images: Dictionary) -> void:
	subdivision_gpu_keys = subdivision_keys(bases)
	subdivision_gpu_data = Maze.Subdivision.gpu_textures(images)

func subdivision_keys(bases: Array) -> Array:
	var keys := []
	for base: Dictionary in bases:
		keys.append("%d:%d" % [base.key.x, base.key.y])
	keys.sort()
	return keys

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	material_ray = ShaderMaterial.new()
	full_shader = load("res://shaders/maze.gdshader")
	material_ray.shader = full_shader
	if OS.has_feature("web"):
		prepare_web_shader()
	surface = ColorRect.new()
	surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	surface.mouse_filter = Control.MOUSE_FILTER_IGNORE
	surface.material = material_ray
	add_child(surface)
	topology_image = Image.create(1024, 1, false, Image.FORMAT_RGBAF)
	topology_texture = ImageTexture.create_from_image(topology_image)
	zoom_texture = ImageTexture.create_from_image(Image.create(1024, 1, false, Image.FORMAT_RF))
	shape_texture = ImageTexture.create_from_image(Image.create(1024, 1, false, Image.FORMAT_RGBAF))
	ball_image = Image.create(4, MAX_RENDER_BALLS, false, Image.FORMAT_RGBAF)
	ball_texture = ImageTexture.create_from_image(ball_image)
	marks_image = Image.create(2048, 1024, false, Image.FORMAT_RGBA8)
	marks_image.fill(Color.TRANSPARENT)
	marks_texture = ImageTexture.create_from_image(marks_image)
	material_ray.set_shader_parameter("room_zoom", zoom_texture)
	material_ray.set_shader_parameter("topology", topology_texture)
	material_ray.set_shader_parameter("room_shapes", shape_texture)
	material_ray.set_shader_parameter("pipe_catalog", Maze.Pipes.texture())
	material_ray.set_shader_parameter("balls", ball_texture)
	material_ray.set_shader_parameter("markings", marks_texture)
	setup_overview()

func prepare_web_shader() -> void:
	use_web_shaders = true

func setup_overview() -> void:
	overview_container = SubViewportContainer.new()
	overview_container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overview_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overview_container.stretch = true
	add_child(overview_container)
	overview_viewport = SubViewport.new()
	overview_viewport.world_3d = World3D.new()
	overview_viewport.size = Vector2i(1280, 720)
	overview_container.add_child(overview_viewport)
	overview_root = Node3D.new()
	overview_viewport.add_child(overview_root)
	var world_environment := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.035, 0.055, 0.06)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color.WHITE
	environment.ambient_light_energy = 0.8
	world_environment.environment = environment
	overview_root.add_child(world_environment)
	overview_camera = Camera3D.new()
	overview_camera.current = true
	overview_camera.fov = rad_to_deg(2.0 * atan(0.72))
	overview_camera.far = 1620000.0
	overview_root.add_child(overview_camera)
	for face in range(6):
		var vertices := PackedVector3Array()
		var uvs := PackedVector2Array()
		for uv in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 0), Vector2(1, 1), Vector2(0, 1)]:
			var corner: Vector2 = (uv - Vector2.ONE * 0.5) * 6.0
			var sign_value := 1.0 if face % 2 == 0 else -1.0
			var p := Vector3(sign_value * 3.0, corner.y, corner.x)
			if face >= 2 and face < 4:
				p = Vector3(corner.x, sign_value * 3.0, corner.y)
			if face >= 4:
				p = Vector3(corner.x, corner.y, sign_value * 3.0)
			vertices.append(p)
			uvs.append(uv)
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var mat := ShaderMaterial.new()
		mat.shader = load("res://shaders/overview.gdshader")
		mat.set_shader_parameter("face", face)
		mat.set_shader_parameter("markings", marks_texture)
		mesh.surface_set_material(0, mat)
		var instance := MultiMeshInstance3D.new()
		var multi := MultiMesh.new()
		multi.transform_format = MultiMesh.TRANSFORM_3D
		multi.use_custom_data = true
		multi.mesh = mesh
		instance.multimesh = multi
		overview_root.add_child(instance)
		face_instances.append(instance)
	var sphere := SphereMesh.new()
	sphere.radius = 0.5
	sphere.height = 1.0
	var sphere_material := ShaderMaterial.new()
	sphere_material.shader = load("res://shaders/sphere.gdshader")
	sphere.material = sphere_material
	var spheres := MultiMesh.new()
	spheres.transform_format = MultiMesh.TRANSFORM_3D
	spheres.use_colors = true
	spheres.use_custom_data = true
	spheres.mesh = sphere
	spheres.instance_count = 17
	sphere_instances = MultiMeshInstance3D.new()
	sphere_instances.multimesh = spheres
	overview_root.add_child(sphere_instances)

func rebuild(maze: FoldMaze) -> void:
	box_profile_indices.clear()
	needs_box_profiles = false
	material_ray.shader = full_shader
	if use_web_shaders or maze.tubes:
		var has_scaling := maze.rooms.any(func(room): return room.links.any(func(link): return link != null and link.get("zoom", 0) != 0))
		needs_box_profiles = has_scaling and not maze.tubes
		var variant := (2 if maze.tubes else 0) + (1 if has_scaling else 0) + (4 if maze.tubes and maze.subdivision_tubes else 0)
		if not shader_variants.has(variant):
			var shader := Shader.new()
			var definitions := "#define FOLD_TUBES\n" if maze.tubes else "#define FOLD_ROOMS\n"
			if maze.tubes and maze.subdivision_tubes:
				definitions += "#define FOLD_SUBDIVISION\n"
			if needs_box_profiles:
				definitions += "#define FOLD_BOX_PROFILES\n"
			if not has_scaling:
				definitions += "#define FOLD_UNSCALED\n"
			shader.code = definitions + full_shader.code
			shader_variants[variant] = shader
		material_ray.shader = shader_variants[variant]
	map_radius = 6.0
	for room in maze.rooms:
		map_radius = maxf(map_radius, Vector3(room.cell).length() * 6.0 + 6.0)
	var height := maxi(1, ceili(maze.rooms.size() * 12.0 / 1024.0))
	topology_image = Image.create(1024, height, false, Image.FORMAT_RGBAF)
	topology_image.fill(Color(0, 0, 0, 0))
	for face in range(6):
		face_instances[face].multimesh.instance_count = maze.rooms.size()
	for room in maze.rooms:
		for face in range(6):
			var index: int = room.id * 12 + face * 2
			var link = room.links[face]
			var data := Color(0, 0, room.markers[face] + 1, 0)
			if link != null:
				data.r = link.target + 1
				data.g = link.face
				data.a = 1 if link.kind == "straight" else 2
				var q: Quaternion = link.q
				topology_image.set_pixel((index + 1) % 1024, (index + 1) / 1024, Color(q.x, q.y, q.z, q.w))
			topology_image.set_pixel(index % 1024, index / 1024, data)
			var multi: MultiMesh = face_instances[face].multimesh
			multi.set_instance_transform(room.id, Transform3D(Basis.IDENTITY, Vector3(room.cell) * 6.0))
			multi.set_instance_custom_data(room.id, Color(data.a, data.b, 0, 0))
	var zoom_image := Image.create(1024, maxi(1, ceili(maze.rooms.size() * 6.0 / 1024.0)), false, Image.FORMAT_RF)
	for room in maze.rooms:
		for face in range(6):
			var link = room.links[face]
			var index: int = room.id * 6 + face
			zoom_image.set_pixel(index % 1024, index / 1024, Color(link.get("zoom", 0) if link != null else 0, 0, 0))
	zoom_texture.set_image(zoom_image)
	topology_texture.set_image(topology_image)
	var shape_image := Image.create(1024, maxi(1, ceili(maze.rooms.size() / 1024.0)), false, Image.FORMAT_RGBAF)
	var subdivision_roots := {}
	if maze.tubes and maze.subdivision_tubes:
		var bases := maze.prepare_subdivision()
		var keys := subdivision_keys(bases)
		if subdivision_gpu_data.is_empty() or keys != subdivision_gpu_keys:
			subdivision_gpu_data = Maze.Subdivision.gpu_data(bases)
			subdivision_gpu_keys = keys
		var data := subdivision_gpu_data
		subdivision_roots = data.roots
		material_ray.set_shader_parameter("subdivision_vertices", data.vertices)
		material_ray.set_shader_parameter("subdivision_triangles", data.triangles)
		material_ray.set_shader_parameter("subdivision_nodes", data.nodes)
	for room in maze.rooms:
		shape_image.set_pixel(room.id % 1024, room.id / 1024, Color(maze.tube_shape_mask(room.id), maze.tube_corner_mask(room.id), 1 if room.links.any(func(link): return link != null and link.get("zoom", 0) != 0) else 0, 6))
		if maze.tubes and maze.subdivision_tubes:
			var shape := shape_image.get_pixel(room.id % 1024, room.id / 1024)
			shape.a = subdivision_roots[Vector2i(int(shape.r), maze.subdivision_corners(room.id))]
			shape_image.set_pixel(room.id % 1024, room.id / 1024, shape)
	shape_texture.set_image(shape_image)

static func profile_key(room: int, gravity: Vector3, scale_value: float) -> String:
	return "%d:%d:%d:%d:%d" % [room, roundi(gravity.x * 1000000), roundi(gravity.y * 1000000), roundi(gravity.z * 1000000), roundi(scale_value * 1000000)]

func prepare_box_profiles(maze: FoldMaze, camera: Dictionary) -> void:
	var key := profile_key(camera.room, camera.gravityUp, camera.zoomScale)
	if box_profile_indices.has(key):
		material_ray.set_shader_parameter("profile_state", box_profile_indices[key])
		return
	# Bake connected gravity/scale states with the physics plane equations.
	# Canonical keys merge numerical drift around reversible portal cycles.
	var states := [{"room": camera.room, "gravity": camera.gravityUp, "scale": camera.zoomScale, "links": []}]
	var indices := {key: 0}
	var cursor := 0
	while cursor < states.size():
		var state: Dictionary = states[cursor]
		for face in range(6):
			var link = maze.rooms[state.room].links[face]
			if link == null:
				state.links.append(0)
				continue
			var ratio := maze.passage_ratio(state.room, face, state.scale)
			var gravity: Vector3 = (link.q * state.gravity).snapped(Vector3.ONE * 0.000001)
			var scale_value := clampf(state.scale * ratio, Maze.MIN_ZOOM, Maze.MAX_ZOOM)
			var next_key := profile_key(link.target, gravity, scale_value)
			if not indices.has(next_key):
				indices[next_key] = states.size()
				states.append({"room": link.target, "gravity": gravity, "scale": scale_value, "links": []})
			state.links.append(indices[next_key])
		cursor += 1
	var planes := Image.create(1024, maxi(1, ceili(states.size() * 18.0 / 1024.0)), false, Image.FORMAT_RGBAF)
	var links := Image.create(1024, maxi(1, ceili(states.size() * 2.0 / 1024.0)), false, Image.FORMAT_RGBAF)
	for index in range(states.size()):
		var state: Dictionary = states[index]
		for face in range(6):
			var link_index: int = index * 2 + face / 4
			var pixel := links.get_pixel(link_index % 1024, link_index / 1024)
			pixel[face % 4] = state.links[face]
			links.set_pixel(link_index % 1024, link_index / 1024, pixel)
			if maze.rooms[state.room].links[face] != null:
				continue
			for axis in range(3):
				if axis == face / 2:
					continue
				var plane := maze.box_wall_plane(state.room, face, axis, state.gravity, state.scale)
				var address: int = index * 18 + face * 3 + axis
				planes.set_pixel(address % 1024, address / 1024, Color(plane.normal.x, plane.normal.y, plane.normal.z, plane.d))
	box_profile_texture = ImageTexture.create_from_image(planes)
	profile_link_texture = ImageTexture.create_from_image(links)
	material_ray.set_shader_parameter("box_profiles", box_profile_texture)
	material_ray.set_shader_parameter("profile_links", profile_link_texture)
	box_profile_indices = indices
	material_ray.set_shader_parameter("profile_state", 0)

func view(maze: FoldMaze, player: Dictionary) -> Dictionary:
	var result := Motion.camera_frame(maze, player)
	result.zoomScale = player.get("zoomScale", 1.0)
	var anchor: Vector3 = Vector3(maze.rooms[result.room].cell) * 6.0 + result.p
	# At a folded mouth the actor's owning frame is authoritative. A lattice
	# lookup at an exact positive boundary can select the wrong side of a fold.
	if camera_distance <= 0.00001:
		result.worldEye = anchor
		result.outside = false
		return result
	var eye: Vector3 = anchor - result.forward * camera_distance
	result.worldEye = eye
	result.outside = camera_distance >= MAP_DISTANCE
	if result.outside:
		return result
	# Follow the same folded space as the actor instead of looking up a lattice cell.
	var remaining := camera_distance
	while remaining > 0.00001:
		var direction: Vector3 = -result.forward
		var hit := Maze.intersect(result.p, direction)
		if maze.tubes or maze.zoom_clearance(result.room, result.p + direction * minf(remaining, hit.distance), result.gravityUp, result.zoomScale) < 100.0:
			var limit := minf(remaining, hit.distance)
			var clear_distance := zoom_camera_distance(maze, result.room, result.p, direction, limit, result.gravityUp, result.zoomScale)
			if clear_distance < limit:
				result.p += direction * clear_distance
				break
		if hit.distance >= remaining:
			result.p += direction * remaining
			break
		if maze.rooms[result.room].links[hit.face] == null:
			result.p += direction * maxf(0.0, hit.distance - CAMERA_MARGIN)
			break
		var advance := minf(remaining, hit.distance + CAMERA_MARGIN)
		var zoomed := maze.zoom_transport(result.room, hit.face, result.p + direction * advance, result.gravityUp, result.zoomScale)
		var moved := maze.transport(result.room, hit.face, result.p + direction * advance, [result.forward, result.up, result.gravityUp])
		moved.p = zoomed.p
		result.zoomScale = clampf(result.zoomScale * zoomed.ratio, Maze.MIN_ZOOM, Maze.MAX_ZOOM)
		result.room = moved.room
		result.p = moved.p
		result.forward = moved.vectors[0]
		result.up = moved.vectors[1]
		result.gravityUp = moved.vectors[2]
		remaining -= advance
	result.worldEye = Vector3(maze.rooms[result.room].cell) * 6.0 + result.p
	return result

static func zoom_camera_distance(maze: FoldMaze, room: int, origin: Vector3, direction: Vector3, limit: float, up: Vector3, scale_value: float) -> float:
	var distance := 0.0
	for step in range(256):
		var p := origin + direction * distance
		var gap := (maze.tube_clearance(room, p, up, scale_value) if maze.tubes else maze.zoom_clearance(room, p, up, scale_value)) - CAMERA_MARGIN
		if gap <= 0.0001:
			return distance
		distance = minf(limit, distance + minf(gap * 0.5, 0.08))
		if distance >= limit:
			return limit
	return distance

# Use the same clearance field and conservative step as the tube ray shader.
# A cube face alone does not constrain the camera to the curved pipe interior.
static func tube_camera_distance(maze: FoldMaze, room: int, origin: Vector3, direction: Vector3, limit: float) -> float:
	var distance := 0.0
	for step in range(256):
		var gap := maze.tube_clearance(room, origin + direction * distance) - CAMERA_MARGIN
		if gap <= 0.0001:
			return distance
		distance = minf(limit, distance + gap * 0.5)
		if distance >= limit:
			return limit
	return distance

# Draw the two clipped portions of a crossing sphere in their own room frames.
# These are render records only; no actor or collision body is duplicated.
static func portal_images(maze: FoldMaze, actors: Array) -> Array:
	var records: Array = []
	for actor in actors:
		records.append(actor)
		for face in range(6):
			var link = maze.rooms[actor.room].links[face]
			if link == null or absf(3.0 - actor.p.dot(Maze.NORMALS[face])) > actor.radius + 0.00001:
				continue
			var moved := maze.transport(actor.room, face, actor.p, [actor.up])
			var zoomed := maze.zoom_transport(actor.room, face, actor.p, actor.up, actor.get("zoomScale", 1.0))
			moved.p = zoomed.p
			records.append({"finish": actor.get("finish", 0.0), "room": moved.room, "p": moved.p, "up": moved.vectors[0], "radius": actor.radius * zoomed.ratio, "spin": (link.q * actor.spin).normalized()})
	assert(records.size() <= MAX_RENDER_BALLS, "Render buffer must hold all 17 actors and six portal images each")
	return records

func sync(maze: FoldMaze, player: Dictionary, balls: Array) -> void:
	material_ray.set_shader_parameter("min_zoom", Maze.MIN_ZOOM)
	material_ray.set_shader_parameter("max_zoom", Maze.MAX_ZOOM)
	material_ray.set_shader_parameter("zoom_coefficient", maze.zoom_coefficient)
	material_ray.set_shader_parameter("tubes", maze.tubes)
	frame = view(maze, player)
	if needs_box_profiles:
		prepare_box_profiles(maze, frame)
	material_ray.set_shader_parameter("actor_scale", frame.zoomScale)
	outside = frame.outside
	surface.visible = not outside
	overview_container.visible = outside
	overview_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if outside else SubViewport.UPDATE_DISABLED
	var right: Vector3 = frame.forward.cross(frame.up).normalized()
	material_ray.set_shader_parameter("resolution", size)
	material_ray.set_shader_parameter("eye", frame.p)
	material_ray.set_shader_parameter("forward", frame.forward)
	material_ray.set_shader_parameter("up", frame.up)
	material_ray.set_shader_parameter("gravityUp", frame.gravityUp)
	material_ray.set_shader_parameter("right", right)
	material_ray.set_shader_parameter("roomId", frame.room)
	var visible_balls := balls.duplicate()
	if player.mode == "ball" and camera_distance > player.radius + 0.001:
		visible_balls.append(player)
	visible_balls = portal_images(maze, visible_balls)
	ball_image.fill(Color(0, 0, 0, 0))
	for i in range(visible_balls.size()):
		var ball: Dictionary = visible_balls[i]
		ball_image.set_pixel(0, i, Color(ball.p.x, ball.p.y, ball.p.z, ball.radius))
		ball_image.set_pixel(1, i, Color(ball.up.x, ball.up.y, ball.up.z, ball.room))
		ball_image.set_pixel(2, i, Color(ball.spin.x, ball.spin.y, ball.spin.z, ball.spin.w))
		ball_image.set_pixel(3, i, Color(ball.get("finish", 0.0), 0, 0))
	ball_texture.update(ball_image)
	material_ray.set_shader_parameter("ballCount", visible_balls.size())
	if not outside:
		return
	overview_camera.near = maxf(0.03, camera_distance * 0.0001)
	overview_camera.far = maxf(1000.0, frame.worldEye.length() + map_radius + 100.0)
	overview_camera.position = frame.worldEye
	overview_camera.basis = Basis(right, frame.up, -frame.forward).orthonormalized()
	var all_balls := balls.duplicate()
	all_balls.append(player)
	sphere_instances.multimesh.visible_instance_count = all_balls.size()
	for i in range(all_balls.size()):
		var actor: Dictionary = all_balls[i]
		var scale_value: float = actor.get("radius", 0.28) / 0.5
		var spin: Quaternion = actor.get("spin", Quaternion.IDENTITY)
		sphere_instances.multimesh.set_instance_transform(i, Transform3D(Basis(spin).scaled(Vector3.ONE * scale_value), Vector3(maze.rooms[actor.room].cell) * 6.0 + actor.p))
		sphere_instances.multimesh.set_instance_custom_data(i, Color(actor.get("finish", 0.0), 0, 0))
		sphere_instances.multimesh.set_instance_color(i, Color(1, 0.85, 0.4) if i == all_balls.size() - 1 else Color(0.84, 0.89, 0.87))

func zoom(delta: float) -> void:
	var next := clampf((camera_distance + 3.0) * exp(clampf(delta * 0.002, -1, 1)) - 3.0, 0, 300000)
	camera_distance = 0 if next < 0.03 else next

func aim(maze: FoldMaze, player: Dictionary, marker_cursor: Vector2 = Vector2.ZERO) -> Dictionary:
	var current := view(maze, player)
	var right: Vector3 = current.forward.cross(current.up).normalized()
	var direction: Vector3 = (current.forward + right * marker_cursor.x * 2.0 / size.y * 0.72 - current.up * marker_cursor.y * 2.0 / size.y * 0.72).normalized()
	var hit := Maze.intersect(current.p, direction)
	hit.room = current.room
	hit.up = current.gravityUp
	return hit

func mark(maze: FoldMaze, hit: Dictionary) -> bool:
	if hit.face < 0 or maze.rooms[hit.room].links[hit.face] != null:
		last_slot = -1
		return false
	var slot: int = maze.rooms[hit.room].markers[hit.face]
	if slot < 0:
		if marks.size() >= 128:
			return false
		slot = marks.size()
		maze.rooms[hit.room].markers[hit.face] = slot
		var image := Image.create(128, 128, false, Image.FORMAT_RGBA8)
		image.fill(Color.TRANSPARENT)
		marks.append(image)
	var point := Maze.face_uv(hit.point, hit.face) * 127.0
	var previous := last_marker if last_slot == slot else point
	var count := maxi(1, ceili(previous.distance_to(point) * 2.0))
	var image: Image = marks[slot]
	for step in range(count + 1):
		var p := previous.lerp(point, float(step) / count)
		for x in range(maxi(0, floori(p.x - 2)), mini(127, ceili(p.x + 2)) + 1):
			for y in range(maxi(0, floori(p.y - 2)), mini(127, ceili(p.y + 2)) + 1):
				var distance := Vector2(x, y).distance_to(p)
				if distance <= 2:
					image.set_pixel(x, y, Color("f4f09c") if distance <= 1 else Color("20251b"))
	marks_image.blit_rect(image, Rect2i(0, 0, 128, 128), Vector2i((slot % 16) * 128, (slot / 16) * 128))
	marks_texture.update(marks_image)
	last_slot = slot
	last_marker = point
	return true

func export_marks() -> Array:
	var result := []
	for image in marks:
		result.append("data:image/png;base64," + Marshalls.raw_to_base64(image.save_png_to_buffer()))
	return result

func load_marks(values: Array) -> void:
	marks.clear()
	marks_image.fill(Color.TRANSPARENT)
	for value in values:
		var image := Image.new()
		var result := image.load_png_from_buffer(Marshalls.base64_to_raw(value.substr(22)))
		assert(result == OK, "State importer must validate mark PNGs")
		image.convert(Image.FORMAT_RGBA8)
		var slot := marks.size()
		marks.append(image)
		marks_image.blit_rect(image, Rect2i(0, 0, 128, 128), Vector2i((slot % 16) * 128, (slot / 16) * 128))
	marks_texture.update(marks_image)
	last_slot = -1
