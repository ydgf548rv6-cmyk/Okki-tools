extends CharacterBody3D
# Small first-person walker. WASD or arrows, mouse to look, Shift to run,
# Space to jump, Esc frees the mouse, click catches it again.

const WALK := 4.0
const RUN := 8.0
const JUMP := 4.5
const MOUSE_SPEED := 0.003
const EDGE := 82.0   # stay inside the forest

@onready var camera: Camera3D = $Camera3D


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _input(event: InputEvent) -> void:
	var captured := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	if event is InputEventMouseMotion and captured:
		rotate_y(-event.relative.x * MOUSE_SPEED)
		camera.rotation.x = clampf(camera.rotation.x - event.relative.y * MOUSE_SPEED, -1.4, 1.4)
	elif event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseButton and event.pressed and not captured:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		get_viewport().set_input_as_handled()   # this click must not chop a tree


func _physics_process(delta: float) -> void:
	var walk := Vector3.ZERO
	if key(KEY_A) or key(KEY_LEFT): walk.x -= 1
	if key(KEY_D) or key(KEY_RIGHT): walk.x += 1
	if key(KEY_W) or key(KEY_UP): walk.z -= 1
	if key(KEY_S) or key(KEY_DOWN): walk.z += 1
	walk = (global_basis * walk).normalized() * (RUN if key(KEY_SHIFT) else WALK)

	velocity.x = walk.x
	velocity.z = walk.z
	if not is_on_floor():
		velocity.y -= 9.8 * delta
	elif key(KEY_SPACE):
		velocity.y = JUMP
	move_and_slide()   # this is where the trunks stop you

	position.x = clampf(position.x, -EDGE, EDGE)
	position.z = clampf(position.z, -EDGE, EDGE)


func key(code: Key) -> bool:
	return Input.is_physical_key_pressed(code)
