extends CharacterBody2D

@onready var toddler_see: Node2D = %"Toddler See"
@onready var line_of_sight_ray: RayCast2D = $LineOfSightRay
@onready var navigation_agent: NavigationAgent2D = $NavigationAgent2D
@onready var player: CharacterBody2D = get_tree().get_first_node_in_group("player")

@export_category("Speed & Acceleartion")
@export var walk_speed := 50
@export var run_speed := 100
@export var turn_speed := 5
@export var acceleration := 5
@export var deacceleration := 3

@export_category("Vision")
@export var vision_range := 250.0
@export var vision_angle_deg := 60.0
@export var danger_zone := 100.0

@export_category("Roam")
@export var min_roam_wait := 2.0
@export var max_roam_wait := 6.0

@export_range(0.0, 1.0) var look_only_chance := 0.5 

@export_category("Misc")
@export var player_radius := 40

var player_spotted := false
var spotted_target: Node2D = null
var nav_ready := false
var waiting_to_roam := false
var is_investigating := false

var idle_look_angle := 0.0
var roam_wait_timer := 0.0
var search_looks_left := 0.0
var target_rot = 0

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	#wait for first frame to async
	var map := navigation_agent.get_navigation_map()
	while NavigationServer2D.map_get_iteration_id(map) == 0:
		await get_tree().physics_frame
		
	for i in range(5) : await get_tree().physics_frame
	
	nav_ready = true
	set_movement_target(roam())

# Called every frame. 'delta' is the elapsed time since the previous frame.
func _physics_process(delta: float) -> void:
	if not nav_ready or player == null:
		return

	var can_see_player := detect_see()

	if can_see_player:
		is_investigating = true
		search_looks_left = 0
		waiting_to_roam = false
		roam_wait_timer = 0.0
		set_movement_target(spotted_target.global_position)
		
	elif navigation_agent.is_navigation_finished():
		if is_investigating:
			is_investigating = false
			search_looks_left = 2 #look twice left and right before roaming
			waiting_to_roam = true
			idle_look_angle = rotation + deg_to_rad(75.0) 
			roam_wait_timer = 1
			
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

	#Run while seeing the player OR sprinting to their last seen position
	var current_speed := run_speed if (can_see_player or is_investigating) else walk_speed

	#Movement and rotation
	if not navigation_agent.is_navigation_finished():
		var next_path_position: Vector2 = navigation_agent.get_next_path_position()

		var target_angle := global_position.direction_to(next_path_position).angle()
		var rot_decay := 1.0 - exp(-turn_speed * delta)
		rotation = lerp_angle(rotation, target_angle, rot_decay)

		var move_decay := 1.0 - exp(-acceleration * delta)
		velocity = velocity.move_toward(Vector2.RIGHT.rotated(rotation) * current_speed, current_speed * move_decay)
	else:
		var stop_decay := 1.0 - exp(-deacceleration * delta)
		velocity = velocity.move_toward(Vector2.ZERO, current_speed * stop_decay)

		var rot_decay := 1.0 - exp(-turn_speed * delta)
		rotation = lerp_angle(rotation, idle_look_angle, rot_decay)

	move_and_slide()



#sets toddler's target
func set_movement_target(movement_target: Vector2):
	navigation_agent.target_position = movement_target

##figure out if the toddler sees anything
func detect_see() -> bool:
	if player == null:
		return false

	var forward := Vector2.RIGHT.rotated(rotation)
	var half_cone_rad := deg_to_rad(vision_angle_deg * 0.5)
	var cos_half_cone := cos(half_cone_rad)

	# Check player
	var to_player := player.global_position - global_position
	var distance := to_player.length()
	var can_see_player := false

	if distance <= vision_range:
		var dir_to_player := (to_player / distance) if distance > 0 else Vector2.RIGHT
		var player_in_danger_zone := (distance - player_radius) < danger_zone
		var player_in_cone := forward.dot(dir_to_player) >= cos_half_cone

		if player_in_danger_zone or player_in_cone:
			line_of_sight_ray.target_position = line_of_sight_ray.to_local(player.global_position)
			line_of_sight_ray.force_raycast_update()
			can_see_player = line_of_sight_ray.is_colliding() and line_of_sight_ray.get_collider() == player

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
			var egg_in_danger_zone = egg_dist < danger_zone
			var egg_in_cone := forward.dot(dir_to_egg) >= cos_half_cone

			if egg_in_danger_zone or egg_in_cone:
				line_of_sight_ray.target_position = line_of_sight_ray.to_local(egg.global_position)
				line_of_sight_ray.force_raycast_update()
				if line_of_sight_ray.is_colliding() and line_of_sight_ray.get_collider() == egg:
					nearest_egg_dist = egg_dist
					nearest_egg = egg

	#decide result (player takes priority over egg)
	if can_see_player:
		spotted_target = player
		player_spotted = true
	elif nearest_egg != null:
		spotted_target = nearest_egg
		player_spotted = true
	else:
		spotted_target = null
		player_spotted = false

	queue_redraw()
	return player_spotted
	
#get random position where to roam
func roam() -> Vector2:
	var random_offset := Vector2(randf_range(-250.0, 250.0), randf_range(-250.0, 250.0))
	var raw_target := global_position + random_offset

	return NavigationServer2D.map_get_closest_point(navigation_agent.get_navigation_map(), raw_target)

#visualize the vision
func _draw() -> void:
	var half_angle := deg_to_rad(vision_angle_deg * 0.5)
	var base_rgb := Color(1, 0.2, 0.2) if player_spotted else Color(1, 1, 0.3)

	var solid_color := Color(base_rgb.r, base_rgb.g, base_rgb.b, 0.3) 
	var fade_color := Color(base_rgb.r, base_rgb.g, base_rgb.b, 0.0)
	var fade_start := 0.8


	if vision_angle_deg > 0.0 and vision_angle_deg < 360.0 and vision_range > 0.0:
		var steps := 24
		var inner_dist := vision_range * fade_start

		for i in range(steps):
			var a1 = lerp(-half_angle, half_angle, float(i) / steps)
			var a2 = lerp(-half_angle, half_angle, float(i + 1) / steps)

			var dir1 := Vector2.RIGHT.rotated(a1)
			var dir2 := Vector2.RIGHT.rotated(a2)

			var p1_in := dir1 * inner_dist
			var p2_in := dir2 * inner_dist
			var p1_out := dir1 * vision_range
			var p2_out := dir2 * vision_range


			draw_primitive(
				PackedVector2Array([Vector2.ZERO, p1_in, p2_in]),
				PackedColorArray([solid_color, solid_color, solid_color]),
				PackedVector2Array()
			)

			draw_primitive(
				PackedVector2Array([p1_in, p1_out, p2_out]),
				PackedColorArray([solid_color, fade_color, fade_color]),
				PackedVector2Array()
			)
			draw_primitive(
				PackedVector2Array([p1_in, p2_out, p2_in]),
				PackedColorArray([solid_color, fade_color, solid_color]),
				PackedVector2Array()
			)


	if danger_zone > 0.0:
		var circle_steps := 32
		var inner_radius := danger_zone * fade_start

		for i in range(circle_steps):
			var a1 := TAU * float(i) / circle_steps
			var a2 := TAU * float(i + 1) / circle_steps

			var dir1 := Vector2.RIGHT.rotated(a1)
			var dir2 := Vector2.RIGHT.rotated(a2)

			var p1_in := dir1 * inner_radius
			var p2_in := dir2 * inner_radius
			var p1_out := dir1 * danger_zone
			var p2_out := dir2 * danger_zone

			# Inner solid triangle (0.0 -> 0.9)
			draw_primitive(
				PackedVector2Array([Vector2.ZERO, p1_in, p2_in]),
				PackedColorArray([solid_color, solid_color, solid_color]),
				PackedVector2Array()
			)
			# Outer gradient ring (0.9 -> 1.0)
			draw_primitive(
				PackedVector2Array([p1_in, p1_out, p2_out]),
				PackedColorArray([solid_color, fade_color, fade_color]),
				PackedVector2Array()
			)
			draw_primitive(
				PackedVector2Array([p1_in, p2_out, p2_in]),
				PackedColorArray([solid_color, fade_color, solid_color]),
				PackedVector2Array()
			)

func type():
	return "toddler"
