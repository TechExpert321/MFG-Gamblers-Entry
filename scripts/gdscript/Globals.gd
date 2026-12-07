extends Node

signal state_changed(acquired: int, eaten: int, crank_level: int)
signal round_finished(acquired: int, eaten: int, stars: int)

@onready var total_eggs := get_tree().get_nodes_in_group("egg").size()

var accquired_eggs := 0:
	set(value):
		var max_add := maxi(total_eggs - eaten_eggs, 0)
		accquired_eggs = clampi(value, 0, max_add)
		_emit_progress()

var eaten_eggs := 0:
	set(value):
		var max_add := maxi(total_eggs - accquired_eggs, 0)
		eaten_eggs = clampi(value, 0, max_add)
		_emit_progress()


func get_resolved_eggs() -> int:
	return clampi(accquired_eggs + eaten_eggs, 0, total_eggs)


func get_crank_level() -> int:
	if total_eggs <= 0:
		return 1
	var t := float(get_resolved_eggs()) / float(total_eggs)
	return clampi(int(round(lerpf(1.0, 11.0, t))), 1, 11)

func _sugar_up_all_toddlers() -> void:
	var toddlers : Array = get_tree().get_nodes_in_group("toddler")
	
	for toddler in toddlers:
		if not is_instance_valid(toddler) or not toddler is CharacterBody2D:
			continue
			
		toddler.sugar_up()

func _emit_progress() -> void:
	var crank := get_crank_level()
	state_changed.emit(accquired_eggs, eaten_eggs, crank)

	if get_resolved_eggs() >= total_eggs:
		round_finished.emit(accquired_eggs, eaten_eggs, _calculate_stars())
	
	print("%s / %s" % [get_resolved_eggs(), total_eggs])
	
	_sugar_up_all_toddlers()


func _calculate_stars() -> int:
	if accquired_eggs >= total_eggs:
		return 3
	elif accquired_eggs >= 6:
		return 2
	elif accquired_eggs >= 2:
		return 1
	return 0
