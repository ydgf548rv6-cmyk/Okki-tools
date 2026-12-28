@tool
@icon("res://addons/okki_real_stars/icon.svg")
class_name RealStars
extends Node3D
## The real night sky: 5,044 stars in their true places for any date and any spot on Earth.
##
## Add this node to a 3D scene that has a dark sky and a Camera3D. In the world +X is east,
## -Z is north and +Y is up. Turn the node around Y if north is somewhere else in your level.
## Ask [method get_star_from_camera] which star the player looks at.
## It needs a perspective camera. The Moon and the planets are not included.

const VERSION := "1.0"
const Data := preload("star_data.gd")
const STAR_SHADER := preload("stars.gdshader")
const LINE_SHADER := preload("lines.gdshader")
const MILKY_WAY_SHADER := preload("milky_way.gdshader")
const MILKY_WAY_PICTURE := preload("milky_way.png")

## Degrees north of the equator. Use minus for south.
@export_range(-90.0, 90.0, 0.0001, "degrees") var latitude := 50.85:
	set(value):
		latitude = clampf(value, -90.0, 90.0) if is_finite(value) else latitude
		_sky_dirty = true
## Degrees east of Greenwich. Use minus for west.
@export_range(-180.0, 180.0, 0.0001, "degrees") var longitude := 4.35:
	set(value):
		if is_finite(value):
			longitude = wrapf(value, -180.0, 180.0) if absf(value) > 180.0 else value
		_sky_dirty = true
## Date and time in UTC, written as 2026-12-31 22:00:00. Good for the years 1800 to 2200.
@export var utc := "2026-12-31 22:00:00":
	set(value):
		if _is_date(value):
			var text := value.strip_edges()
			if text.count(":") == 1:
				text += ":00"
			_unix = float(Time.get_unix_time_from_datetime_string(text))
			_sky_dirty = true
		else:
			push_warning("RealStars: '%s' is not a date like 2026-12-31 22:00:00. Kept %s." % [value, utc])
	get:
		return Time.get_datetime_string_from_unix_time(floori(_unix), true)
## Sky seconds per real second while the game runs. 0 = the sky stands still, 1 = real speed,
## 1440 = a whole day in one minute.
@export var time_speed := 0.0

## Empty = the active camera of this node's viewport. With split screen, pick the camera of any player:
## all views that share the world get the right sky, only the written names follow this camera.
@export var camera: Camera3D

@export_group("Stars")
## Brightness of stars, lines and names together. Lower it towards 0 for dusk and day.
@export_range(0.0, 4.0, 0.01) var brightness := 1.0:
	set(value):
		brightness = maxf(value, 0.0)
		_look_dirty = true
@export_range(0.25, 6.0, 0.01) var star_size := 1.0:
	set(value):
		star_size = value
		_look_dirty = true
## Faintest star that is drawn and can be picked. 6 = dark countryside, 4 = suburb, 2.5 = city.
@export_range(-2.0, 6.0, 0.1) var magnitude_limit := 6.0:
	set(value):
		magnitude_limit = value
		_look_dirty = true
@export_range(0.0, 1.0, 0.01) var twinkle := 0.3:
	set(value):
		twinkle = value
		_look_dirty = true
## Soft glow of the Milky Way. 0 = off.
@export_range(0.0, 3.0, 0.01) var milky_way := 1.0:
	set(value):
		milky_way = value
		_look_dirty = true
## Stars, lines and names fade out this many degrees above the horizon. 0 = no fade, also below it.
@export_range(0.0, 30.0, 0.5, "degrees") var horizon_fade := 8.0:
	set(value):
		horizon_fade = value
		_look_dirty = true
## Hard square stars on whole pixels, for retro games.
@export var pixel_look := false:
	set(value):
		pixel_look = value
		_look_dirty = true

@export_group("Constellations")
@export var show_lines := false:
	set(value):
		show_lines = value
		_look_dirty = true
@export var show_constellation_names := false:
	set(value):
		show_constellation_names = value
		_look_dirty = true
@export var show_star_names := false:
	set(value):
		show_star_names = value
		_look_dirty = true
## Named stars fainter than this get no written name.
@export_range(-2.0, 6.0, 0.1) var star_name_limit := 2.0:
	set(value):
		star_name_limit = value
		_labels_dirty = true
## Full name or three letters, for example Orion or Ori. Empty = none. Also works without show_lines.
@export var highlight_constellation := "":
	set(value):
		if value.strip_edges() != "" and _constellation_index(value) < 0:
			push_warning("RealStars: there is no constellation called '%s'." % value)
		highlight_constellation = value
		_look_dirty = true
@export var line_color := Color(0.35, 0.55, 0.95, 0.5):
	set(value):
		line_color = value
		_look_dirty = true
@export var highlight_color := Color(1.0, 0.8, 0.4, 1.0):
	set(value):
		highlight_color = value
		_look_dirty = true
@export_range(0.5, 6.0, 0.1) var line_width := 1.2:
	set(value):
		line_width = value
		_look_dirty = true
@export_range(6, 64, 1) var name_size := 16:
	set(value):
		name_size = clampi(value, 1, 256)
		_labels_dirty = true
## Font for the names. Empty = the project's default font.
@export var name_font: Font:
	set(value):
		name_font = value
		_labels_dirty = true

var _unix := 1798754400.0
var _sky_dirty := true
var _look_dirty := true
var _labels_dirty := true
var _sky := Basis.IDENTITY # J2000 star direction -> local direction of this node
var _to_1875 := Basis.IDENTITY
var _directions := PackedVector3Array()
var _index_of_hip := {}
var _index_of_name := {}
var _index_of_designation := {}
var _holder: Node3D
var _stars: MeshInstance3D
var _lines: MeshInstance3D
var _milky_way: MeshInstance3D
var _labels: Node3D
var _star_material: ShaderMaterial
var _line_material: ShaderMaterial
var _milky_way_material: ShaderMaterial
var _label_basis := Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO)
var _label_radius := 0.0
var _label_zoom := 0.0
var _up := Vector3.ZERO


func _init() -> void:
	_directions.resize(Data.HIP.size())
	for i in Data.HIP.size():
		_directions[i] = _vector(Data.RA[i], Data.DEC[i])
		_index_of_hip[Data.HIP[i]] = i
	for hip: int in Data.STAR_NAMES:
		_index_of_name[Data.STAR_NAMES[hip].to_lower()] = _index_of_hip[hip]
	_to_1875 = _precession(2405889.25855)


func _enter_tree() -> void:
	get_tree().process_frame.connect(_on_tree_frame)


func _exit_tree() -> void:
	get_tree().process_frame.disconnect(_on_tree_frame)


func _ready() -> void:
	# Look at the camera after it has moved.
	if not Engine.is_editor_hint():
		process_priority = 1000
	# In Godot 4.3 duplicate() also copies the sky of the first node. Build a new one instead.
	for child in get_children(true):
		if child.has_meta("real_stars_sky"):
			remove_child(child)
			child.queue_free()
	_holder = Node3D.new()
	_holder.set_meta("real_stars_sky", true)
	_holder.top_level = true
	_holder.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_holder, false, INTERNAL_MODE_BACK)
	_milky_way_material = ShaderMaterial.new()
	_milky_way_material.shader = MILKY_WAY_SHADER
	_milky_way_material.set_shader_parameter("glow", MILKY_WAY_PICTURE)
	var ball := SphereMesh.new()
	ball.radius = 1.0
	ball.height = 2.0
	ball.radial_segments = 48
	ball.rings = 24
	_milky_way = _mesh_node(ball, _milky_way_material)
	_star_material = ShaderMaterial.new()
	_star_material.shader = STAR_SHADER
	_stars = _mesh_node(_star_mesh(), _star_material)
	_line_material = ShaderMaterial.new()
	_line_material.shader = LINE_SHADER
	_lines = _mesh_node(_line_mesh(), _line_material)
	var compatibility := RenderingServer.get_rendering_device() == null
	_star_material.set_shader_parameter("compatibility", compatibility)
	_line_material.set_shader_parameter("compatibility", compatibility)
	_milky_way_material.set_shader_parameter("compatibility", compatibility)
	_labels = Node3D.new()
	_holder.add_child(_labels)
	_update_scene()


func _process(delta: float) -> void:
	if time_speed != 0.0 and not Engine.is_editor_hint():
		_unix += delta * time_speed
		_sky_dirty = true
	_update_scene()


func _on_tree_frame() -> void:
	# Keep the sky right while the game is paused: photo mode, options menu.
	if not can_process():
		_update_scene()


# --- Time -----------------------------------------------------------------------------------

## Set the time from local clock time. Example: 21:30 in Brussels in winter is
## set_local_time(2026, 12, 31, 21.5, 1.0), because Brussels is 1 hour ahead of UTC then.
func set_local_time(year: int, month: int, day: int, hour: float, hours_ahead_of_utc := 0.0) -> void:
	if not _is_date("%04d-%02d-%02d 00:00:00" % [year, month, day]):
		push_warning("RealStars: %d-%d-%d is not a date. Kept %s." % [year, month, day, utc])
		return
	var midnight := Time.get_unix_time_from_datetime_dict(
			{"year": year, "month": month, "day": day, "hour": 0, "minute": 0, "second": 0})
	set_unix_time(midnight + (hour - hours_ahead_of_utc) * 3600.0)


## Use the clock of the player's computer.
func set_time_to_now() -> void:
	set_unix_time(Time.get_unix_time_from_system())


## Seconds since 1 January 1970 UTC. Fractions and negative numbers are fine.
func set_unix_time(seconds: float) -> void:
	if is_finite(seconds):
		_unix = seconds
		_sky_dirty = true


func get_unix_time() -> float:
	return _unix


# --- Questions ------------------------------------------------------------------------------

## The star closest to a world direction, or an empty Dictionary if there is none within
## max_angle degrees. If two stars are about equally close, the brighter one wins.
## Set faintest to 3 or 4 to skip the many stars that have only a number.
## Keys: name, designation, constellation, hip, magnitude, altitude, azimuth, direction, angle.
func get_star_at(direction: Vector3, max_angle := 2.0, faintest := 6.0) -> Dictionary:
	if direction.is_zero_approx():
		return {}
	var local := _to_j2000(direction)
	var best := -1
	var best_score := INF
	var smallest_dot := cos(deg_to_rad(clampf(max_angle, 0.0, 180.0)))
	for i in _directions.size():
		if Data.MAG[i] > minf(magnitude_limit, faintest):
			break # sorted by brightness
		if local.dot(_directions[i]) < smallest_dot - 0.000001:
			continue
		var angle := rad_to_deg(local.angle_to(_directions[i]))
		if angle > max_angle:
			continue
		var score := angle + 0.06 * max_angle * Data.MAG[i]
		if score < best_score:
			best_score = score
			best = i
	if best < 0:
		return {}
	var star := _star_info(best)
	star.angle = rad_to_deg(local.angle_to(_directions[best]))
	return star


## The star in the middle of a camera's view. It does not know about walls or hills in the way.
func get_star_from_camera(from: Camera3D, max_angle := 2.0, faintest := 6.0) -> Dictionary:
	return {} if from == null else get_star_at(-from.global_basis.z, max_angle, faintest)


## Look up a star by name (Sirius), by designation (α Orionis, Alpha Orionis or Alpha Ori), or by its
## Hipparcos number (32349 or HIP 32349). Empty if it is not there.
func get_star(name_or_hip: Variant) -> Dictionary:
	var text := str(name_or_hip).strip_edges().to_lower()
	var index: int = _index_of_name.get(text, -1)
	if name_or_hip is float or name_or_hip is int:
		index = _index_of_hip.get(int(name_or_hip), -1)
	elif index < 0 and text.trim_prefix("hip").strip_edges().is_valid_int():
		index = _index_of_hip.get(text.trim_prefix("hip").strip_edges().to_int(), -1)
	elif index < 0:
		index = _find_designation(text)
	return {} if index < 0 else _star_info(index)


## The constellation at a world direction, by the official borders. Every spot has one.
## Keys: name, id.
func get_constellation_at(direction: Vector3) -> Dictionary:
	if direction.is_zero_approx():
		return {}
	var v := _to_1875 * _to_j2000(direction)
	var ra := fposmod(rad_to_deg(atan2(v.y, v.x)), 360.0)
	var dec := rad_to_deg(atan2(v.z, Vector2(v.x, v.y).length()))
	for row in range(0, Data.BORDERS.size(), 4):
		if dec >= Data.BORDERS[row + 2] and ra >= Data.BORDERS[row] and ra < Data.BORDERS[row + 1]:
			var index := int(Data.BORDERS[row + 3])
			return {"name": Data.CONSTELLATION_NAMES[index], "id": Data.CONSTELLATION_IDS[index]}
	return {"name": "Octans", "id": "Oct"}


## World direction to the middle of a constellation, or Vector3.ZERO if the name is unknown.
func get_constellation_direction(constellation: String) -> Vector3:
	var index := _constellation_index(constellation)
	if index < 0:
		return Vector3.ZERO
	return _to_world(_vector(Data.CONSTELLATION_CENTERS[index * 2], Data.CONSTELLATION_CENTERS[index * 2 + 1]))


## All proper star names, brightest first. Handy for quizzes.
func get_star_names() -> PackedStringArray:
	var names := PackedStringArray()
	for hip in Data.HIP:
		if Data.STAR_NAMES.has(hip):
			names.append(Data.STAR_NAMES[hip])
	return names


## All 88 constellation names.
func get_constellation_names() -> PackedStringArray:
	return Data.CONSTELLATION_NAMES.duplicate()


## World direction to the Sun, good to about 0.02 degrees. Aim a DirectionalLight3D with it:
## light.look_at(light.global_position - stars.get_sun_direction())
func get_sun_direction() -> Vector3:
	var days := _julian_day() - 2451545.0
	var mean_anomaly := deg_to_rad(357.529 + 0.98560028 * days)
	var longitude_sun := deg_to_rad(280.459 + 0.98564736 * days
			+ 1.915 * sin(mean_anomaly) + 0.020 * sin(2.0 * mean_anomaly))
	var tilt := deg_to_rad(23.439 - 0.00000036 * days)
	var of_date := Vector3(cos(longitude_sun), cos(tilt) * sin(longitude_sun), sin(tilt) * sin(longitude_sun))
	_refresh_sky()
	return (_north_basis() * (_earth_rotation() * of_date)).normalized()


## Height above the horizon in degrees for a world direction.
func get_altitude(direction: Vector3) -> float:
	var v := _north_basis().inverse() * direction
	return rad_to_deg(atan2(v.y, Vector2(v.x, v.z).length()))


## Compass direction in degrees for a world direction: 0 north, 90 east, 180 south, 270 west.
func get_azimuth(direction: Vector3) -> float:
	var v := _north_basis().inverse() * direction
	return fposmod(rad_to_deg(atan2(v.x, -v.z)), 360.0)


# --- Inside ---------------------------------------------------------------------------------

func _star_info(index: int) -> Dictionary:
	var hip: int = Data.HIP[index]
	var direction := _to_world(_directions[index])
	return {
		"name": Data.STAR_NAMES.get(hip, Data.DESIGNATIONS[hip]),
		"designation": Data.DESIGNATIONS[hip],
		"constellation": Data.CONSTELLATION_NAMES[Data.CONSTELLATION[index]],
		"hip": hip,
		"magnitude": snappedf(Data.MAG[index], 0.01),
		"altitude": get_altitude(direction),
		"azimuth": get_azimuth(direction),
		"direction": direction,
		"angle": 0.0,
	}


func _find_designation(text: String) -> int:
	if _index_of_designation.is_empty():
		for i in range(Data.HIP.size() - 1, -1, -1): # the brightest one stays
			var full: String = _plain(Data.DESIGNATIONS[Data.HIP[i]])
			var short: String = " " + Data.CONSTELLATION_IDS[Data.CONSTELLATION[i]].to_lower()
			# α1 Centauri can also be found as α Centauri.
			var letter := full.get_slice(" ", 0)
			if letter.unicode_at(0) > 900:
				_index_of_designation[letter.rstrip("123456789") + full.substr(letter.length())] = i
				_index_of_designation[letter.rstrip("123456789") + short] = i
			_index_of_designation[letter + short] = i
			_index_of_designation[full] = i
	var greek := {"alpha": "α", "beta": "β", "gamma": "γ", "delta": "δ", "epsilon": "ε", "zeta": "ζ",
			"eta": "η", "theta": "θ", "iota": "ι", "kappa": "κ", "lambda": "λ", "mu": "μ", "nu": "ν",
			"xi": "ξ", "omicron": "ο", "pi": "π", "rho": "ρ", "sigma": "σ", "tau": "τ", "upsilon": "υ",
			"phi": "φ", "chi": "χ", "psi": "ψ", "omega": "ω"}
	var first := text.get_slice(" ", 0)
	var bare := first.rstrip("123456789")
	if greek.has(bare):
		text = greek[bare] + text.substr(bare.length())
	return _index_of_designation.get(_plain(text), -1)


# Small letters, and Bootes is as good as Boötes.
static func _plain(text: String) -> String:
	return text.strip_edges().to_lower().replace("ö", "o")


func _constellation_index(text: String) -> int:
	var wanted := _plain(text)
	for i in Data.CONSTELLATION_IDS.size():
		if wanted == Data.CONSTELLATION_IDS[i].to_lower() or wanted == _plain(Data.CONSTELLATION_NAMES[i]):
			return i
	return -1


func _to_world(j2000: Vector3) -> Vector3:
	_refresh_sky()
	return (_north_basis() * (_sky * j2000)).normalized()


func _to_j2000(direction: Vector3) -> Vector3:
	_refresh_sky()
	return (_sky.inverse() * (_north_basis().inverse() * direction)).normalized()


func _north_basis() -> Basis:
	# Only the turn of the node counts, not its size or place.
	var turned := global_basis if is_inside_tree() else basis
	return Basis.IDENTITY if is_zero_approx(turned.determinant()) else turned.orthonormalized()


static func _vector(ra_degrees: float, dec_degrees: float) -> Vector3:
	var ra := deg_to_rad(ra_degrees)
	var dec := deg_to_rad(dec_degrees)
	return Vector3(cos(dec) * cos(ra), cos(dec) * sin(ra), sin(dec))


func _julian_day() -> float:
	return _unix / 86400.0 + 2440587.5


func _refresh_sky() -> void:
	if _sky_dirty:
		_sky = _earth_rotation() * _precession(_julian_day())
		_sky_dirty = false


## Star direction of the date (x to the equinox, z to the pole) -> x east, y up, -z north.
func _earth_rotation() -> Basis:
	var days := _julian_day() - 2451545.0
	var centuries := days / 36525.0
	var sidereal := fposmod(280.46061837 + 360.98564736629 * days
			+ 0.000387933 * centuries * centuries + longitude, 360.0)
	var s := deg_to_rad(sidereal)
	var lat := deg_to_rad(latitude)
	return Basis(
		Vector3(-sin(s), cos(lat) * cos(s), sin(lat) * cos(s)),
		Vector3(cos(s), cos(lat) * sin(s), sin(lat) * sin(s)),
		Vector3(0.0, sin(lat), -cos(lat)))


## Slow turn of the Earth's axis since the year 2000 (IAU 1976).
static func _precession(julian_day: float) -> Basis:
	var t := (julian_day - 2451545.0) / 36525.0
	var zeta := deg_to_rad((2306.2181 * t + 0.30188 * t * t + 0.017998 * t * t * t) / 3600.0)
	var z := deg_to_rad((2306.2181 * t + 1.09468 * t * t + 0.018203 * t * t * t) / 3600.0)
	var theta := deg_to_rad((2004.3109 * t - 0.42665 * t * t - 0.041833 * t * t * t) / 3600.0)
	return Basis(Vector3(0, 0, 1), z) * Basis(Vector3(0, 1, 0), -theta) * Basis(Vector3(0, 0, 1), zeta)


static func _is_date(text: String) -> bool:
	var pattern := RegEx.create_from_string("^\\s*(\\d{4})-(\\d{1,2})-(\\d{1,2})[ T](\\d{1,2}):(\\d{2})(:\\d{2})?\\s*$")
	var found := pattern.search(text)
	if found == null:
		return false
	var month := found.get_string(2).to_int()
	var day := found.get_string(3).to_int()
	var days_in_month := [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
	var year := found.get_string(1).to_int()
	if (year % 4 == 0 and year % 100 != 0) or year % 400 == 0:
		days_in_month[1] = 29
	return month >= 1 and month <= 12 and day >= 1 and day <= days_in_month[month - 1] \
			and found.get_string(4).to_int() < 24 and found.get_string(5).to_int() < 60 \
			and found.get_string(6).trim_prefix(":").to_int() < 60


func _mesh_node(mesh: Mesh, material: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	node.ignore_occlusion_culling = true
	# Before all other see-through things, so glass, water and smoke cover the stars.
	material.render_priority = -100
	# Never culled: other cameras in this world draw the same sky around themselves.
	node.custom_aabb = AABB(Vector3.ONE * -1000.0, Vector3.ONE * 2000.0)
	_holder.add_child(node)
	return node


func _star_mesh() -> ArrayMesh:
	var vertices := PackedVector3Array()
	var colors := PackedColorArray()
	var uv := PackedVector2Array()
	var corners := PackedVector2Array()
	var indices := PackedInt32Array()
	var random := RandomNumberGenerator.new()
	random.seed = 7
	for i in _directions.size():
		var color := _star_color(Data.COLOR_BV[i])
		var info := Vector2(Data.MAG[i], random.randf())
		for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			vertices.append(_directions[i])
			colors.append(color)
			uv.append(info)
			corners.append(corner)
		for k: int in [0, 1, 2, 0, 2, 3]:
			indices.append(i * 4 + k)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_TEX_UV2] = corners
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _line_mesh() -> ArrayMesh:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uv := PackedVector2Array()
	var numbers := PackedVector2Array()
	var indices := PackedInt32Array()
	for n in range(0, Data.LINES.size(), 5):
		var from := _vector(Data.LINES[n + 1], Data.LINES[n + 2])
		var to := _vector(Data.LINES[n + 3], Data.LINES[n + 4])
		var length := from.angle_to(to)
		if length < 0.0001:
			continue
		# Leave a small gap so the line does not run through its stars.
		var gap := minf(deg_to_rad(0.7), length * 0.2) / length
		var a := from.slerp(to, gap)
		var b := from.slerp(to, 1.0 - gap)
		var side := from.cross(to).normalized()
		var first := vertices.size()
		for corner: Array in [[a, -1.0], [a, 1.0], [b, 1.0], [b, -1.0]]:
			vertices.append(corner[0])
			normals.append(side)
			uv.append(Vector2(0.0, corner[1]))
			numbers.append(Vector2(Data.LINES[n], 0.0))
		for k: int in [0, 1, 2, 0, 2, 3]:
			indices.append(first + k)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_TEX_UV2] = numbers
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func _star_color(bv: float) -> Color:
	# B-V colour index -> blue, white, yellow, orange. A little stronger than the eye sees.
	var stops := [[-0.3, Color(0.62, 0.74, 1.0)], [0.0, Color(0.80, 0.87, 1.0)], [0.4, Color(1.0, 0.98, 0.95)],
			[0.8, Color(1.0, 0.91, 0.74)], [1.2, Color(1.0, 0.79, 0.54)], [1.8, Color(1.0, 0.62, 0.38)]]
	if bv <= stops[0][0]:
		return stops[0][1]
	for i in range(1, stops.size()):
		if bv <= stops[i][0]:
			return stops[i - 1][1].lerp(stops[i][1], inverse_lerp(stops[i - 1][0], stops[i][0], bv))
	return stops[-1][1]


func _find_camera() -> Camera3D:
	if Engine.is_editor_hint():
		return Engine.get_singleton("EditorInterface").get_editor_viewport_3d(0).get_camera_3d()
	return camera if is_instance_valid(camera) else get_viewport().get_camera_3d()


func _update_scene() -> void:
	if _holder == null or not is_inside_tree():
		return
	_refresh_sky()
	var seen_by := _find_camera()
	# The shaders put the sky just inside the far distance of each camera that draws it,
	# so everything in the level hides it. Only the names need to know the camera here.
	var radius := 1000.0 if seen_by == null else minf(seen_by.far * 0.95, 90000.0)
	var turn := _north_basis() * _sky
	_holder.global_transform = Transform3D(Basis.IDENTITY, global_position if seen_by == null else seen_by.global_position)
	_stars.transform = Transform3D(turn.scaled(Vector3.ONE * 1000.0), Vector3.ZERO)
	_lines.transform = _stars.transform
	_milky_way.transform = _stars.transform
	var up := _north_basis().y
	if up != _up:
		_up = up
		for material: ShaderMaterial in [_star_material, _line_material, _milky_way_material]:
			material.set_shader_parameter("up", up)
	if _look_dirty:
		_look_dirty = false
		_star_material.set_shader_parameter("brightness", brightness)
		_star_material.set_shader_parameter("star_size", star_size)
		_star_material.set_shader_parameter("magnitude_limit", magnitude_limit)
		_star_material.set_shader_parameter("twinkle", twinkle)
		_star_material.set_shader_parameter("horizon_fade", horizon_fade)
		_star_material.set_shader_parameter("pixel_look", pixel_look)
		_line_material.set_shader_parameter("line_color", line_color if show_lines else Color(0, 0, 0, 0))
		_line_material.set_shader_parameter("highlight_color", highlight_color)
		_line_material.set_shader_parameter("line_width", line_width)
		_line_material.set_shader_parameter("brightness", brightness)
		_line_material.set_shader_parameter("horizon_fade", horizon_fade)
		_line_material.set_shader_parameter("highlight", float(_constellation_index(highlight_constellation)))
		_milky_way_material.set_shader_parameter("strength", milky_way * brightness)
		_milky_way_material.set_shader_parameter("horizon_fade", horizon_fade)
		_milky_way.visible = milky_way * brightness > 0.0
		_stars.visible = brightness > 0.0
		_lines.visible = (show_lines or _constellation_index(highlight_constellation) >= 0) and brightness > 0.0
		_label_radius = 0.0
	if _labels_dirty:
		_labels_dirty = false
		_build_labels()
		_label_radius = 0.0
	_labels.visible = (show_constellation_names or show_star_names) and brightness > 0.0 \
			and seen_by != null and seen_by.projection == Camera3D.PROJECTION_PERSPECTIVE
	if not _labels.visible:
		return
	# Names keep their size on the screen when the camera zooms.
	var zoom := tan(deg_to_rad(seen_by.fov) * 0.5) / tan(deg_to_rad(37.5))
	if seen_by.keep_aspect == Camera3D.KEEP_WIDTH:
		var view := seen_by.get_viewport().get_visible_rect().size
		zoom *= view.y / maxf(view.x, 1.0)
	if (_label_radius != radius or _label_zoom != zoom or not _label_basis.is_equal_approx(turn)):
		_label_radius = radius
		_label_zoom = zoom
		_label_basis = turn
		_place_labels()


func _build_labels() -> void:
	for child in _labels.get_children():
		child.free()
	for i in Data.CONSTELLATION_NAMES.size():
		var center := _vector(Data.CONSTELLATION_CENTERS[i * 2], Data.CONSTELLATION_CENTERS[i * 2 + 1])
		_add_label(Data.CONSTELLATION_NAMES[i].to_upper(), center, -1.0, i)
	var named := PackedVector3Array()
	for i in Data.HIP.size():
		if Data.MAG[i] > star_name_limit:
			break
		if Data.STAR_NAMES.has(Data.HIP[i]):
			# Skip the second star of a close pair, its name would lie on top of the first.
			var crowded := false
			for other in named:
				crowded = crowded or other.dot(_directions[i]) > 0.9996
			if crowded:
				continue
			named.append(_directions[i])
			_add_label(Data.STAR_NAMES[Data.HIP[i]], _directions[i], Data.MAG[i], -1)


func _add_label(text: String, direction: Vector3, magnitude: float, constellation: int) -> void:
	var label := Label3D.new()
	label.text = text
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.fixed_size = true
	label.shaded = false
	label.double_sided = true
	label.font_size = name_size * 2
	label.outline_size = maxi(2, name_size / 3)
	label.outline_modulate = Color(0.01, 0.02, 0.06, 0.0)
	label.outline_render_priority = -100
	label.render_priority = -99
	label.pixel_size = 0.0007
	label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if name_font:
		label.font = name_font
	if constellation < 0:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		label.offset = Vector2(name_size * 0.9, 0.0)
	label.set_meta("direction", direction)
	label.set_meta("magnitude", magnitude)
	label.set_meta("constellation", constellation)
	_labels.add_child(label)


func _place_labels() -> void:
	var highlighted := _constellation_index(highlight_constellation)
	for label: Label3D in _labels.get_children():
		var constellation: int = label.get_meta("constellation")
		var is_star := constellation < 0
		var wanted := show_star_names if is_star else show_constellation_names
		if is_star and label.get_meta("magnitude") > magnitude_limit:
			wanted = false
		var direction: Vector3 = (_label_basis * (label.get_meta("direction") as Vector3)).normalized()
		var fade := 1.0
		if horizon_fade > 0.0:
			fade = smoothstep(-1.0, horizon_fade, get_altitude(direction))
		label.visible = wanted and fade > 0.01
		if not label.visible:
			continue
		label.position = direction * _label_radius
		label.scale = Vector3.ONE * _label_zoom
		var color := Color(0.85, 0.9, 1.0) if is_star else line_color.lightened(0.35)
		if not is_star and constellation == highlighted:
			color = highlight_color
		color.a = fade * minf(brightness, 1.0) * (0.85 if is_star else 0.9)
		label.modulate = color
		label.outline_modulate.a = color.a * 0.6
