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
		set_movement_target(player.global_position)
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

	#get player position relative to toddler position and get the length
	var to_player := player.global_position - global_position
	var distance := to_player.length()

	#if player distance out of vision_range
	if distance > vision_range:
		player_spotted = false
		queue_redraw()
		return false
	else:
		var in_danger_zone = (distance - player_radius) < danger_zone
		var forward := Vector2.RIGHT.rotated(rotation)
		var dir_to_player := (to_player / distance)
		var half_cone_rad := deg_to_rad(vision_angle_deg * 0.5)
		var in_cone = forward.dot(dir_to_player) >= cos(half_cone_rad)
		
		if in_danger_zone or in_cone:
			line_of_sight_ray.target_position = line_of_sight_ray.to_local(player.global_position)
			line_of_sight_ray.force_raycast_update()
			player_spotted = line_of_sight_ray.is_colliding() and line_of_sight_ray.get_collider() == player
		else:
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
	var cone_color := Color(1, 0.2, 0.2, 0.25) if player_spotted else Color(1, 1, 0.3, 0.2)

	var points := PackedVector2Array([Vector2.ZERO])
	var steps := 24
	for i in range(steps + 1):
		var angle = lerp(-half_angle, half_angle, float(i) / steps)
		points.append(Vector2.RIGHT.rotated(angle) * vision_range)

	draw_colored_polygon(points, cone_color)
	draw_circle(Vector2.ZERO, danger_zone, cone_color)
	
func type():
	return "toddler"
