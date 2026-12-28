extends Node3D
## Look around and point at a star to read its name.

const PLACES := [
	["Brussels, New Year's Eve", 50.85, 4.35, "2026-12-31 22:30:00", 179.0, 31.0],
	["Sydney, a winter night", -33.87, 151.21, "2026-07-15 10:00:00", 180.0, 48.0],
	["Quito, almost on the equator", -0.18, -78.47, "2027-03-20 03:30:00", 60.0, 40.0],
	["Tromso, far north", 69.65, 18.96, "2027-01-15 21:00:00", 0.0, 42.0],
	["Hawaii, a summer night", 19.82, -155.47, "2026-08-10 08:00:00", 190.0, 32.0],
]

var _place := 0
var _wanted := "" # the star to find
var _found := 0

@onready var stars: RealStars = $RealStars
@onready var camera: Camera3D = $Camera3D
@onready var star_name: Label = $UI/StarName
@onready var marker: Control = $UI/Marker
@onready var quiz: Label = $UI/Quiz
@onready var place_label: Label = $UI/Place


func _ready() -> void:
	go_to(0)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func go_to(index: int) -> void:
	_place = index
	var place: Array = PLACES[index]
	stars.latitude = place[1]
	stars.longitude = place[2]
	stars.utc = place[3]
	camera.rotation_degrees = Vector3(place[5], -place[4], 0.0)
	_wanted = ""
	quiz.text = ""


func _process(_delta: float) -> void:
	place_label.text = "%s\n%s UTC" % [PLACES[_place][0], stars.utc]
	var looking := -camera.global_basis.z
	var constellation: String = stars.get_constellation_at(looking).name
	stars.highlight_constellation = constellation if stars.show_lines and stars.get_altitude(looking) > 0.0 else ""
	var star := stars.get_star_from_camera(camera, 3.0 * camera.fov / 75.0, 4.0 if camera.fov > 40.0 else 6.0)
	var seen: bool = not star.is_empty() and star.altitude > 2.0
	star_name.visible = seen
	marker.mark(Vector2.ZERO, false)
	if seen:
		var at := camera.unproject_position(camera.global_position + star.direction * 100.0)
		marker.mark(at, true)
		star_name.position = at + Vector2(22.0, -14.0)
		star_name.text = "%s\n%s, magnitude %.1f" % [star.name, star.constellation, star.magnitude]
		if star.name == _wanted:
			_found += 1
			find_a_star()


## A tiny game: point at the star that is asked for.
func find_a_star() -> void:
	var choices: Array[String] = []
	for star_called in stars.get_star_names():
		var star := stars.get_star(star_called)
		if star.magnitude > 2.0:
			break # the names come brightest first
		if star.altitude > 12.0 and star_called != _wanted:
			choices.append(star_called)
	_wanted = choices.pick_random()
	quiz.text = "Find %s, in %s    (found: %d)" % [_wanted, stars.get_star(_wanted).constellation, _found]


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var speed := 0.15 * camera.fov / 70.0
		camera.rotation_degrees.y -= event.relative.x * speed
		camera.rotation_degrees.x = clampf(camera.rotation_degrees.x - event.relative.y * speed, -89.0, 89.0)
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			camera.fov = maxf(camera.fov * 0.9, 10.0)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			camera.fov = minf(camera.fov / 0.9, 80.0)
		else:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_1, KEY_2, KEY_3, KEY_4, KEY_5:
				go_to(event.keycode - KEY_1)
			KEY_F:
				find_a_star()
			KEY_SPACE:
				stars.time_speed = 0.0 if stars.time_speed > 0.0 else 600.0
			KEY_C:
				stars.show_lines = not stars.show_lines
			KEY_V:
				stars.show_constellation_names = not stars.show_constellation_names
			KEY_N:
				stars.show_star_names = not stars.show_star_names
			KEY_P:
				stars.pixel_look = not stars.pixel_look
			KEY_ESCAPE:
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
