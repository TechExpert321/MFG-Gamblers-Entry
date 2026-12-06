extends CharacterBody2D

@onready var toddler_see: Node2D = %"Toddler See"

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	pass # Replace with function body.


# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	pass


##figure out if the toddler sees anything
func detect_see():
	var objects = []
	for ray: RayCast2D in toddler_see.get_children():
		if ray.is_colliding():
			objects.append(ray.target_position)
	return objects
