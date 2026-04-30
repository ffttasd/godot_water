extends CharacterBody3D

@export var move_speed := 1.8
@export var min_x := -7.1
@export var max_x := -0.8
@export var fixed_y := 2.68
@export var fixed_z := 3.5845673


func _ready() -> void:
	global_position = Vector3(
		clampf(global_position.x, min_x, max_x),
		fixed_y,
		fixed_z
	)


func _physics_process(_delta: float) -> void:
	var axis := 0.0
	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
		axis -= 1.0
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
		axis += 1.0

	velocity = Vector3(axis * move_speed, 0.0, 0.0)
	move_and_slide()
	global_position = Vector3(clampf(global_position.x, min_x, max_x), fixed_y, fixed_z)
