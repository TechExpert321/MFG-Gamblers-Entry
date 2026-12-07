extends CharacterBody2D

@onready var line_of_sight_ray: RayCast2D = $LineOfSightRay
@onready var navigation_agent: NavigationAgent2D = $NavigationAgent2D
@onready var player: CharacterBody2D = get_tree().get_first_node_in_group("player")

@export_category("Speed & Acceleartion")
@export var walk_speed := 50
@export var run_speed := 100
@export var turn_speed := 5
@export var acceleration := 5
@export var deacceleration := 3

@export_category("Vision & Hearing")
@export var vision_range := 250.0
@export var vision_angle_deg := 60.0
@export var danger_zone := 100.0
@export var hearing_radius := 180.0
@export var hear_min_speed := 25.0
@export var sound_look_duration := 1.0
@export var sound_rehear_cooldown := 1.2

@export_category("Roam")
@export var min_roam_wait := 2.0
@export var max_roam_wait := 6.0
@export var max_random_pos := 250.0

@export_range(0.0, 1.0) var look_only_chance := 0.5 

@export_category("Bonus")
@export var sugar_speed_bonus := 12.0
@export var sugar_turn_bonus := 0.8
@export var sugar_vision_bonus := 20.0
@export var sugar_hearing_bonus := 15.0
@export var max_sugar_stacks := 6

@export_category("Misc")
@export var player_radius := 0

var player_spotted := false
var spotted_target: Node2D = null
var nav_ready := false
var waiting_to_roam := false
var is_investigating := false
var sugar_stacks := 0

var heard_pos := Vector2.ZERO
var heard_angle := 0.0
var sound_look_timer := 0.0
var heard_investigate_pending := false
var sound_cooldown_timer := 0.0

var idle_look_angle := 0.0
var roam_wait_timer := 0.0
var search_looks_left := 0.0
var target_rot = 0


func _ready() -> void:
	# Wait for navigation map to initialize
	var map := navigation_agent.get_navigation_map()
	while NavigationServer2D.map_get_iteration_id(map) == 0:
		await get_tree().physics_frame

	for i in range(5):
		await get_tree().physics_frame

	nav_ready = true
	set_movement_target(roam())


func _physics_process(delta: float) -> void:
	if not nav_ready or player == null:
		return

	if sound_cooldown_timer > 0.0:
		sound_cooldown_timer = maxf(0.0, sound_cooldown_timer - delta)

	var can_see_player := detect_see()
	var heard_sound := check_hearing()

	if sound_look_timer > 0.0:
		sound_look_timer = maxf(0.0, sound_look_timer - delta)
		if sound_look_timer == 0.0 and heard_investigate_pending and not can_see_player:
			heard_investigate_pending = false
			is_investigating = true
			waiting_to_roam = false
			roam_wait_timer = 0.0
			search_looks_left = 0
			sound_cooldown_timer = sound_rehear_cooldown
			var nav_target := NavigationServer2D.map_get_closest_point(navigation_agent.get_navigation_map(), heard_pos)
			set_movement_target(nav_target)

	if can_see_player:
		is_investigating = true
		heard_investigate_pending = false
		sound_look_timer = 0.0
		search_looks_left = 0
		waiting_to_roam = false
		roam_wait_timer = 0.0
		set_movement_target(spotted_target.global_position)

	elif heard_sound and sound_look_timer <= 0.0 and not heard_investigate_pending and sound_cooldown_timer <= 0.0:
		heard_pos = player.global_position
		var dir_to_sound := heard_pos - global_position
		if dir_to_sound.length_squared() > 0.0001:
			heard_angle = dir_to_sound.angle()
		sound_look_timer = sound_look_duration
		heard_investigate_pending = true

	elif navigation_agent.is_navigation_finished():
		if is_investigating:
			is_investigating = false
			search_looks_left = 2 #look twice left and right before roaming
			waiting_to_roam = true
			idle_look_angle = rotation + deg_to_rad(75.0)
			roam_wait_timer = 1.0

		elif not waiting_to_roam:
			waiting_to_roam = true
			roam_wait_timer = randf_range(min_roam_wait, max_roam_wait)
			idle_look_angle = rotation
		else:
			roam_wait_timer -= delta
			if roam_wait_timer <= 0.0:
				if search_looks_left > 0:
					search_looks_left -= 1
					idle_look_angle = rotation - deg_to_rad(150.0)
					roam_wait_timer = 1.0
				elif randf() < look_only_chance:
					idle_look_angle = randf_range(-PI, PI)
					roam_wait_timer = randf_range(min_roam_wait, max_roam_wait)
				else:
					waiting_to_roam = false
					set_movement_target(roam())

	var current_speed := run_speed if (can_see_player or is_investigating) else walk_speed

	# Movement and rotation
	if sound_look_timer > 0.0 and not can_see_player:
		# Stop and turn toward the heard location for sound_look_duration (1.0s)
		var stop_decay := 1.0 - exp(-deacceleration * delta)
		velocity = velocity.move_toward(Vector2.ZERO, current_speed * stop_decay)

		var rot_decay := 1.0 - exp(-turn_speed * delta)
		rotation = lerp_angle(rotation, heard_angle, rot_decay)
	elif not navigation_agent.is_navigation_finished():
		var next_path_position: Vector2 = navigation_agent.get_next_path_position()

		var target_angle := global_position.direction_to(next_path_position).angle()
		var rot_decay := 1.0 - exp(-turn_speed * delta)
		rotation = lerp_angle(rotation, target_angle, rot_decay)

		var angle_diff := absf(angle_difference(rotation, target_angle))
		var align_factor := clampf(1.0 - (angle_diff / (PI * 0.5)), 0.0, 1.0)
		var effective_speed := current_speed * align_factor

		var move_decay := 1.0 - exp(-acceleration * delta)
		velocity = velocity.move_toward(Vector2.RIGHT.rotated(rotation) * effective_speed, current_speed * move_decay)
	else:
		var stop_decay := 1.0 - exp(-deacceleration * delta)
		velocity = velocity.move_toward(Vector2.ZERO, current_speed * stop_decay)

		var rot_decay := 1.0 - exp(-turn_speed * delta)
		rotation = lerp_angle(rotation, idle_look_angle, rot_decay)

	move_and_slide()


#sets toddler's target
func set_movement_target(movement_target: Vector2):
	navigation_agent.target_position = movement_target


##check if player makes enough noise inside hearing_radius while not crouching
func check_hearing() -> bool:
	if player == null or hearing_radius <= 0.0:
		return false

	if bool(player.get("is_crouching")):
		return false

	var to_player := player.global_position - global_position
	var distance := to_player.length()
	if (distance - player_radius) >= hearing_radius:
		return false

	var player_speed := 0.0
	if "velocity" in player:
		player_speed = player.velocity.length()

	return player_speed > hear_min_speed


##figure out if the toddler sees anything
func detect_see() -> bool:
	if player == null:
		return false

	var forward := Vector2.RIGHT.rotated(rotation)
	var half_cone_rad := deg_to_rad(vision_angle_deg * 0.5)
	var cos_half_cone := cos(half_cone_rad)

	#get player distance relative to toddler
	var to_player := (player.global_position - global_position)
	var distance := to_player.length()
	var can_see_player := false

	if distance <= vision_range:
		var dir_to_player := (to_player / distance) if distance > 0 else Vector2.RIGHT
		var player_in_danger_zone := (distance - player_radius) < danger_zone
		var player_in_cone := forward.dot(dir_to_player) >= cos_half_cone

		if player_in_danger_zone or player_in_cone:
			line_of_sight_ray.target_position = line_of_sight_ray.to_local(player.global_position + Vector2(0, 12))
			line_of_sight_ray.force_raycast_update()
			can_see_player = line_of_sight_ray.is_colliding() and line_of_sight_ray.get_collider() == player
	queue_redraw()

	#find nearest visible egg
	var eggs := get_tree().get_nodes_in_group("egg")
	var nearest_egg: Node2D = null
	var nearest_egg_dist := INF

	for egg in eggs:
		if not is_instance_valid(egg) or not egg is Node2D:
			continue
		var to_egg = egg.global_position - global_position
		var egg_dist = to_egg.length()

		if egg_dist <= vision_range and egg_dist < nearest_egg_dist:
			var dir_to_egg = (to_egg / egg_dist) if egg_dist > 0 else Vector2.RIGHT
			var egg_in_cone := forward.dot(dir_to_egg) >= cos_half_cone

			if egg_in_cone:
				line_of_sight_ray.target_position = line_of_sight_ray.to_local(egg.global_position)
				line_of_sight_ray.force_raycast_update()
				if line_of_sight_ray.is_colliding() and line_of_sight_ray.get_collider() == egg:
					nearest_egg_dist = egg_dist
					nearest_egg = egg

	#decide result
	if can_see_player:
		spotted_target = player
		player_spotted = true
	elif nearest_egg != null:
		spotted_target = nearest_egg
		player_spotted = true
	else:
		spotted_target = null
		player_spotted = false

	return player_spotted


#get random position where to roam
func roam() -> Vector2:
	var random_offset := Vector2(randf_range(-max_random_pos, max_random_pos), randf_range(-max_random_pos, max_random_pos))
	var raw_target := global_position + random_offset

	return NavigationServer2D.map_get_closest_point(navigation_agent.get_navigation_map(), raw_target)


#visualize the vision
func _draw() -> void:
	var half_angle := deg_to_rad(vision_angle_deg * 0.5)
	var base_rgb := Color(1.0, 0.22, 0.22) if player_spotted else Color(1.0, 0.92, 0.25)

	var cone_inner := Color(base_rgb.r, base_rgb.g, base_rgb.b, 0.28)
	var cone_outer := Color(base_rgb.r, base_rgb.g, base_rgb.b, 0.0)
	var edge_color := Color(base_rgb.r, base_rgb.g, base_rgb.b, 0.65)
	var danger_fill := Color(base_rgb.r, base_rgb.g, base_rgb.b, 0.14)

	var has_cone := vision_angle_deg > 0.0 and vision_angle_deg < 360.0 and vision_range > 0.0
	var fade_start := 0.8

	#draw danger zon
	if danger_zone > 0.0:
		draw_circle(Vector2.ZERO, danger_zone, danger_fill)
		var ring_pts := PackedVector2Array()
		var ring_steps := 48
		for i in range(ring_steps + 1):
			var a := TAU * float(i) / ring_steps
			ring_pts.append(Vector2.RIGHT.rotated(a) * danger_zone)
		draw_polyline(ring_pts, edge_color, 1.5, true)

	#draw cone vision
	if has_cone:
		var steps := 36
		var inner_r := vision_range * fade_start
		var cone_outline := PackedVector2Array()

		for i in range(steps):
			var t1 := float(i) / steps
			var t2 := float(i + 1) / steps
			var a1 := lerpf(-half_angle, half_angle, t1)
			var a2 := lerpf(-half_angle, half_angle, t2)

			var dir1 := Vector2.RIGHT.rotated(a1)
			var dir2 := Vector2.RIGHT.rotated(a2)

			draw_primitive(
				PackedVector2Array([
					Vector2.ZERO,
					dir1 * inner_r,
					dir2 * inner_r,
					Vector2.ZERO
				]),
				PackedColorArray([cone_inner, cone_inner, cone_inner, cone_inner]),
				PackedVector2Array()
			)

			draw_primitive(
				PackedVector2Array([
					dir1 * inner_r,
					dir1 * vision_range,
					dir2 * vision_range,
					dir2 * inner_r
				]),
				PackedColorArray([cone_inner, cone_outer, cone_outer, cone_inner]),
				PackedVector2Array()
			)

			cone_outline.append(dir1 * vision_range)

		cone_outline.append(Vector2.RIGHT.rotated(half_angle) * vision_range)

		var left_edge := PackedVector2Array([Vector2.ZERO, Vector2.RIGHT.rotated(-half_angle) * vision_range])
		var right_edge := PackedVector2Array([Vector2.ZERO, Vector2.RIGHT.rotated(half_angle) * vision_range])
		draw_polyline(left_edge, edge_color, 1.5, true)
		draw_polyline(right_edge, edge_color, 1.5, true)
		draw_polyline(cone_outline, Color(base_rgb.r, base_rgb.g, base_rgb.b, 0.25), 1.5, true)


func sugar_up() -> void:
	if sugar_stacks >= max_sugar_stacks:
		return

	sugar_stacks += 1
	walk_speed += sugar_speed_bonus
	run_speed += sugar_speed_bonus * 1.5
	turn_speed += sugar_turn_bonus
	vision_range += sugar_vision_bonus
	hearing_radius += sugar_hearing_bonus

	modulate = Color(1.0, max(0.45, 1.0 - sugar_stacks * 0.1), max(0.45, 1.0 - sugar_stacks * 0.1), 1.0)
