extends Node

var total_eggs := 0:
	set(value):
		total_eggs = maxi(value, 0)
		accquired_eggs = accquired_eggs
		eaten_eggs = eaten_eggs

var accquired_eggs := 0:
	set(value):
		var max_add := maxi(total_eggs - eaten_eggs, 0)
		var next_value := clampi(value, 0, max_add)
		if next_value == accquired_eggs:
			return
		accquired_eggs = next_value
		_sugar_up_all_toddlers()

var eaten_eggs := 0:
	set(value):
		var max_add := maxi(total_eggs - accquired_eggs, 0)
		var next_value := clampi(value, 0, max_add)
		if next_value == eaten_eggs:
			return
		eaten_eggs = next_value
		_sugar_up_all_toddlers()


var is_moved := false
var is_sneaked := false
var instructions_completed := false

func _sugar_up_all_toddlers() -> void:
	var toddlers: Array = get_tree().get_nodes_in_group("toddler")

	for toddler in toddlers:
		if not is_instance_valid(toddler) or not toddler is CharacterBody2D:
			continue

		toddler.sugar_up()


func reset_level() -> void:
	is_moved = false
	is_sneaked = false
	accquired_eggs = 0
	eaten_eggs = 0


func reset_run(clear_instructions: bool = false) -> void:
	is_moved = false
	is_sneaked = false
	total_eggs = 0
	accquired_eggs = 0
	eaten_eggs = 0
	if clear_instructions:
		instructions_completed = false
