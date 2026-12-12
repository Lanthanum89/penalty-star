extends Node3D
## Penalty Star: tap to shoot wherever the moving target is.

const SHOTS := 5
# Difficulty: lower numbers are easier.
const AIM_SPEED := 1.7    ## how fast the target moves
const SPEED_UP := 0.2     ## extra speed after each goal
const SAVE_MIDDLE := 0.9  ## chance of a save if you shoot straight down the middle
const SAVE_CORNER := 0.2  ## chance of a save if you shoot right into a corner

const HALF := 3.5     # half the goal width
const HEIGHT := 3.0
const GOAL_Z := -10.0
const BALL_START := Vector3(0, 0.38, 0)
const KEEPER_HOME := Vector3(0, 1.2, GOAL_Z + 0.3)
const CONFETTI_COLOURS := ["ffd43b", "ff6b6b", "4dabf7", "ffffff", "cc5de8"]

enum State { AIM, FLYING, RESULT, OVER }

var state := State.AIM
var results: Array[String] = []
var timer := 0.0
var saves_in_a_row := 0
var sweep := Vector2.ZERO
var shot := {}

var _materials := {}
var _camera: Camera3D
var _keeper: Node3D
var _ball: MeshInstance3D
var _aim: Node3D
var _fans: Array[Dictionary] = []
var _confetti: Array[Dictionary] = []
var _sounds := {}
var _stars: Control
var _message: Label
var _hint: Label
var _over: Control
var _verdict: Label
var _score: Label
var _over_stars: Control
var _player: AudioStreamPlayer


func _ready() -> void:
	_build_world()
	_build_keeper()
	_build_ball()
	_build_aim()
	_build_ui()
	_build_sounds()
	get_viewport().size_changed.connect(_fit_camera)
	_fit_camera()
	new_game()


func _process(delta: float) -> void:
	step(minf(delta, 0.05))


func _unhandled_input(event: InputEvent) -> void:
	# Android sends touches as mouse clicks too, so this covers both.
	var tapped: bool = event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT
	if not tapped and not event.is_action_pressed("ui_accept"):
		return
	if state == State.AIM:
		kick()
	else:
		proceed()


# --- Rules ---

func new_game() -> void:
	results.clear()
	saves_in_a_row = 0
	_over.hide()
	next_shot()


func next_shot() -> void:
	state = State.AIM
	timer = 0.0
	shot = {}
	sweep = Vector2(randf() * 6.0, randf() * 6.0)  # start somewhere new each time
	_ball.position = BALL_START
	_ball.rotation = Vector3.ZERO
	_keeper.position = KEEPER_HOME
	_keeper.rotation.z = 0.0
	_message.text = ""
	_hint.text = "Tap to shoot!"
	_aim.show()
	_move_aim()
	_stars.queue_redraw()


func goals() -> int:
	return results.count("goal")


## Shoot at wherever the target is right now.
func kick() -> void:
	if state != State.AIM or timer < 0.35:  # ignore accidental double taps
		return
	var spot := _move_aim()
	shoot(spot.x, spot.y)


## x and y are where the ball is heading, on the face of the goal.
func shoot(x: float, y: float) -> void:
	var wide := absf(x) > HALF or y > HEIGHT
	var target := Vector3(x, maxf(y, 0.4), GOAL_Z)
	if wide:
		target = Vector3(clampf(x * 1.1, -6, 6), clampf(y + 0.2, 0.4, 6), GOAL_Z - 1.0)

	# The closer to a corner, the harder it is to save.
	var side := minf(absf(x) / HALF, 1.0)
	var high := clampf((y - 1.0) / (HEIGHT - 1.0), 0.0, 1.0)
	var corner := clampf(side * 0.85 + high * 0.35, 0.0, 1.0)
	# Never three saves in a row, so nobody gets too fed up.
	var saved := not wide and saves_in_a_row < 2 and randf() < lerpf(SAVE_MIDDLE, SAVE_CORNER, corner)
	saves_in_a_row = saves_in_a_row + 1 if saved else 0

	var dive: Vector2
	if saved:
		target.z = KEEPER_HOME.z + 0.5
		dive = Vector2(target.x * 0.8, clampf(target.y, 0.9, 2.2))
	else:
		# A central shot sneaks past as the keeper dives away; otherwise they go the wrong way.
		var away := 1.0 if target.x < 0 else -1.0
		dive = Vector2(away * randf_range(1.8, 2.6), randf_range(0.9, 1.7))

	shot = {
		"target": target,
		"dive": dive,
		"from": _keeper.position.x,
		"outcome": "miss" if wide else ("save" if saved else "goal"),
	}
	state = State.FLYING
	timer = 0.0
	_aim.hide()
	_hint.text = ""
	_play("kick")


func proceed() -> void:
	if state == State.RESULT and timer > 0.7:
		if results.size() >= SHOTS:
			_game_over()
		else:
			next_shot()
	elif state == State.OVER and timer > 1.0:
		new_game()


func _finish_shot() -> void:
	state = State.RESULT
	timer = 0.0
	var outcome: String = shot.outcome
	results.append(outcome)
	_stars.queue_redraw()
	_message.text = {"goal": "GOAL!", "save": "Saved!", "miss": "So close!"}[outcome]
	_message.add_theme_color_override("font_color", Color("ffd43b") if outcome == "goal" else Color.WHITE)
	_play(outcome)
	if outcome == "goal":
		_burst(80)


func _game_over() -> void:
	state = State.OVER
	timer = 0.0
	var scored := goals()
	_verdict.text = "SUPERSTAR!" if scored == SHOTS else ("Brilliant!" if scored >= 3 else "Great try!")
	_score.text = "You scored %d" % scored
	_message.text = ""
	_hint.text = ""
	_over.show()
	_over_stars.queue_redraw()
	_play("goal")


## Advances the game by dt seconds.
func step(dt: float) -> void:
	timer += dt
	match state:
		State.AIM:
			_keeper.position.x = sin(timer * 2.0) * 0.8
			_move_aim()
		State.FLYING:
			var t := minf(timer / 0.75, 1.0)
			var target: Vector3 = shot.target
			_ball.position = BALL_START.lerp(target, t) + Vector3.UP * sin(t * PI) * 0.7
			_ball.rotation.x = -t * 12.0
			var k := minf(timer / 0.6, 1.0)
			var dive: Vector2 = shot.dive
			_keeper.position.x = lerpf(shot.from, dive.x, k)
			_keeper.position.y = lerpf(KEEPER_HOME.y, dive.y, k)
			# Negative z rotation leans the keeper towards +x.
			_keeper.rotation.z = -clampf(dive.x / 2.0, -1.0, 1.0) * 1.1 * k
			if t >= 1.0:
				_finish_shot()
		State.RESULT:
			# The ball drops to the ground (or bounces back off the keeper).
			_ball.position.y = maxf(0.38, _ball.position.y - timer * 6.0 * dt)
			if shot.outcome == "save" and timer < 0.6:
				_ball.position.z += 4.0 * dt
	_animate_crowd()
	_animate_confetti(dt)


func _move_aim() -> Vector2:
	var speed := AIM_SPEED + goals() * SPEED_UP
	# The target strays a little past the posts and bar, so it is possible to miss.
	_aim.position = Vector3(
		pingpong_wave(sweep.x + timer * speed) * (HALF + 0.4),
		1.75 + pingpong_wave(sweep.y + timer * speed * 1.37) * 1.45,
		GOAL_Z + 0.7)
	# Where the camera sees the target, projected onto the goal line.
	var eye := _camera.position
	var depth := (GOAL_Z - eye.z) / (_aim.position.z - eye.z)
	return Vector2(eye.x + (_aim.position.x - eye.x) * depth, eye.y + (_aim.position.y - eye.y) * depth)


## Goes steadily from -1 to 1 and back again.
static func pingpong_wave(p: float) -> float:
	return asin(sin(p)) * 2.0 / PI


# --- Building the scene ---

func _paint(hex: String) -> StandardMaterial3D:
	if not _materials.has(hex):
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(hex)
		m.roughness = 1.0
		m.metallic_specular = 0.0
		_materials[hex] = m
	return _materials[hex]


func _add(mesh: Mesh, at: Vector3, hex: String, parent: Node3D = self) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position = at
	if hex != "":
		node.material_override = _paint(hex)
	parent.add_child(node)
	return node


func _box(size: Vector3, at: Vector3, hex: String) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	return _add(mesh, at, hex)


func _sphere(diameter: float, at: Vector3, hex: String, parent: Node3D = self) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = diameter / 2.0
	mesh.height = diameter
	mesh.radial_segments = 20
	mesh.rings = 10
	return _add(mesh, at, hex, parent)


## A rounded stick between two points: limbs and goalposts.
func _limb(from: Vector3, to: Vector3, radius: float, hex: String, parent: Node3D = self) -> void:
	var mesh := CapsuleMesh.new()
	mesh.radius = radius
	mesh.height = from.distance_to(to) + radius * 2.0
	var node := _add(mesh, (from + to) / 2.0, hex, parent)
	node.quaternion = Quaternion(Vector3.UP, (to - from).normalized())


func _build_world() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("4cb7f5")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.WHITE
	env.ambient_light_energy = 0.55
	var world := WorldEnvironment.new()
	world.environment = env
	add_child(world)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, -25, 0)
	sun.light_energy = 0.7
	add_child(sun)

	_camera = Camera3D.new()
	_camera.position = Vector3(0, 3.4, 6.5)
	add_child(_camera)
	_camera.look_at(Vector3(0, 0.9, -7))

	for i in 16:
		_box(Vector3(60, 0.1, 3), Vector3(0, -0.05, 15 - i * 3), "37b24d" if i % 2 else "2f9e44")
	_box(Vector3(60, 0.02, 0.12), Vector3(0, 0.01, GOAL_Z), "ffffff")
	var spot := CylinderMesh.new()
	spot.top_radius = 0.18
	spot.bottom_radius = 0.18
	spot.height = 0.02
	_add(spot, Vector3(0, 0.01, 0), "ffffff")

	for x in [-HALF, HALF]:
		_limb(Vector3(x, 0, GOAL_Z), Vector3(x, HEIGHT, GOAL_Z), 0.11, "ffffff")
	_limb(Vector3(-HALF, HEIGHT, GOAL_Z), Vector3(HALF, HEIGHT, GOAL_Z), 0.11, "ffffff")
	_build_net()
	_build_crowd()


func _build_net() -> void:
	var back := GOAL_Z - 1.4
	var points := PackedVector3Array()
	var x := -HALF
	while x <= HALF + 0.01:
		points.append_array([Vector3(x, 0, back), Vector3(x, HEIGHT, back), Vector3(x, HEIGHT, back), Vector3(x, HEIGHT, GOAL_Z)])
		x += 0.35
	var y := 0.0
	while y <= HEIGHT + 0.01:
		points.append_array([Vector3(-HALF, y, GOAL_Z), Vector3(-HALF, y, back), Vector3(-HALF, y, back), Vector3(HALF, y, back), Vector3(HALF, y, back), Vector3(HALF, y, GOAL_Z)])
		y += 0.3
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(1, 1, 1, 0.6)
	_add(mesh, Vector3.ZERO, "").material_override = m


func _build_crowd() -> void:
	var shirts := ["ffd43b", "ff8787", "74c0fc", "f8f9fa", "b197fc"]
	for row in 6:
		_box(Vector3(40, 0.75, 1), Vector3(0, 0.35 + row * 0.7, -15 - row), "34495e")
		for col in 44:
			var at := Vector3(-19 + col * 0.9 + (row % 2) * 0.45, 1.05 + row * 0.7, -15 - row)
			var fan := _sphere(0.7, at, shirts[(col * 3 + row) % shirts.size()])
			_fans.append({"node": fan, "y": at.y, "offset": col + row})


func _build_keeper() -> void:
	_keeper = Node3D.new()
	add_child(_keeper)
	var k := _keeper
	_limb(Vector3(-0.22, -0.3, 0), Vector3(-0.35, -1.05, 0), 0.16, "212529", k)
	_limb(Vector3(0.22, -0.3, 0), Vector3(0.35, -1.05, 0), 0.16, "212529", k)
	_limb(Vector3(0, -0.2, 0), Vector3(0, 0.35, 0), 0.38, "ff922b", k)
	_limb(Vector3(-0.3, 0.3, 0), Vector3(-0.85, 0.75, 0), 0.13, "ff922b", k)
	_limb(Vector3(0.3, 0.3, 0), Vector3(0.85, 0.75, 0), 0.13, "ff922b", k)
	_sphere(0.34, Vector3(-0.92, 0.82, 0), "ffffff", k)
	_sphere(0.34, Vector3(0.92, 0.82, 0), "ffffff", k)
	_sphere(0.62, Vector3(0, 0.98, 0), "f1c27d", k)
	_sphere(0.6, Vector3(0, 1.12, -0.06), "5c3d2e", k)
	_sphere(0.09, Vector3(-0.12, 1.0, 0.3), "212529", k)
	_sphere(0.09, Vector3(0.12, 1.0, 0.3), "212529", k)
	_limb(Vector3(-0.09, 0.82, 0.3), Vector3(0.09, 0.82, 0.3), 0.025, "212529", k)


func _build_ball() -> void:
	var skin := Image.create(256, 128, false, Image.FORMAT_RGB8)
	skin.fill(Color.WHITE)
	var rows := [22, 64, 105]
	for row in 3:
		for i in 5:
			var centre := Vector2(i * 51.2 + (row % 2) * 25 + 13, rows[row])
			for px in range(-12, 13):
				for py in range(-11, 12):
					if Vector2(px / 12.0, py / 11.0).length() <= 1.0:
						skin.set_pixel(posmod(int(centre.x) + px, 256), int(centre.y) + py, Color("212529"))
	skin.generate_mipmaps()
	var leather := StandardMaterial3D.new()
	leather.albedo_texture = ImageTexture.create_from_image(skin)
	leather.roughness = 1.0
	leather.metallic_specular = 0.0
	_ball = _sphere(0.76, BALL_START, "")
	_ball.material_override = leather


func _build_aim() -> void:
	_aim = Node3D.new()
	add_child(_aim)
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.albedo_color = Color("ffe033")
	glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glow.no_depth_test = true  # always drawn in front of the keeper
	glow.render_priority = 1
	var torus := TorusMesh.new()
	torus.inner_radius = 0.335
	torus.outer_radius = 0.465
	var ring := _add(torus, Vector3.ZERO, "", _aim)
	ring.material_override = glow
	ring.rotation.x = PI / 2.0
	_sphere(0.2, Vector3.ZERO, "", _aim).material_override = glow


func _fit_camera() -> void:
	# Keep the whole goal on screen whether the device is upright or sideways.
	var size := get_viewport().get_visible_rect().size
	var aspect := size.x / size.y
	# Tall screens need a taller view to fit the goal's width; others need the height for the ball.
	_camera.keep_aspect = Camera3D.KEEP_HEIGHT
	_camera.fov = rad_to_deg(maxf(0.65, 2.0 * atan(tan(0.275) / aspect)))
	if _hint:
		# Only tall screens have room for the hint below the ball.
		_hint.anchor_top = 0.87 if aspect < 0.65 else 0.6
		_hint.anchor_bottom = _hint.anchor_top


func _animate_crowd() -> void:
	var cheering: bool = state == State.RESULT and shot.outcome == "goal"
	for fan in _fans:
		var jump := absf(sin(timer * 10.0 + fan.offset)) * 0.35 if cheering else 0.0
		fan.node.position.y = fan.y + jump


func _burst(count: int) -> void:
	for i in count:
		var bit := _box(Vector3(0.2, 0.12, 0.02), Vector3(0, 2.2, GOAL_Z + 1.5), CONFETTI_COLOURS[i % 5])
		var velocity := Vector3(randf_range(-4, 4), randf_range(1, 8), randf_range(-1.2, 2.8))
		_confetti.append({"node": bit, "velocity": velocity, "life": 2.0})


func _animate_confetti(dt: float) -> void:
	for i in range(_confetti.size() - 1, -1, -1):
		var c := _confetti[i]
		c.node.position += c.velocity * dt
		c.node.rotation += Vector3(7, 0, 5) * dt
		c.velocity.y -= 9.0 * dt
		c.life -= dt
		if c.life <= 0.0:
			c.node.queue_free()
			_confetti.remove_at(i)


# --- On-screen text ---

func _label(parent: Node, size: int, colour: Color = Color.WHITE) -> Label:
	var label := Label.new()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", colour)
	label.add_theme_color_override("font_outline_color", Color("1b3a57"))
	label.add_theme_constant_override("outline_size", size / 4)
	parent.add_child(label)
	return label


func _band(control: Control, at: float, height: float) -> void:
	control.anchor_right = 1.0
	control.anchor_top = at
	control.anchor_bottom = at
	control.offset_top = -height / 2.0
	control.offset_bottom = height / 2.0


func _canvas(parent: Node) -> Control:
	var control := Control.new()
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(control)
	return control


func _draw_star(on: Control, centre: Vector2, radius: float, colour: Color) -> void:
	var points := PackedVector2Array()
	for i in 10:
		var a := -PI / 2.0 + i * PI / 5.0
		points.append(centre + Vector2(cos(a), sin(a)) * (radius * 0.48 if i % 2 else radius))
	on.draw_colored_polygon(points, colour)
	points.append(points[0])
	on.draw_polyline(points, Color("1b3a57"), 4.0, true)


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)

	_stars = _canvas(layer)
	_band(_stars, 0.07, 80)
	_stars.draw.connect(func() -> void:
		for i in SHOTS:
			var centre := Vector2(_stars.size.x / 2.0 + (i - 2) * 82, 40)
			if i >= results.size():
				_stars.draw_circle(centre, 24, Color(1, 1, 1, 0.6))
			elif results[i] == "goal":
				_draw_star(_stars, centre, 36, Color("ffd43b"))
			else:
				for d in [Vector2(20, 20), Vector2(20, -20)]:
					_stars.draw_line(centre - d, centre + d, Color("ff6b6b"), 12, true))

	_message = _label(layer, 130)
	_band(_message, 0.62, 180)
	_hint = _label(layer, 54)
	_band(_hint, 0.87, 90)

	var shade := ColorRect.new()
	shade.color = Color(0.08, 0.16, 0.27, 0.85)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(shade)
	_over = shade
	_verdict = _label(shade, 90, Color("ffd43b"))
	_band(_verdict, 0.3, 130)
	_score = _label(shade, 60)
	_band(_score, 0.44, 90)
	_over_stars = _canvas(shade)
	_band(_over_stars, 0.56, 100)
	_over_stars.draw.connect(func() -> void:
		var scored := goals()
		for i in scored:
			_draw_star(_over_stars, Vector2(_over_stars.size.x / 2.0 + (i - (scored - 1) / 2.0) * 110, 50), 48, Color("ffd43b")))
	var again := _label(shade, 50)
	again.text = "Tap to play again"
	_band(again, 0.75, 90)


# --- Sound (made in code, so there are no audio files) ---

func _jingle(notes: Array, gap: float, length: float) -> AudioStreamWAV:
	var rate := 22050
	var samples := PackedFloat32Array()
	samples.resize(int((gap * (notes.size() - 1) + length) * rate))
	for n in notes.size():
		var start := int(n * gap * rate)
		for i in int(length * rate):
			if start + i >= samples.size():
				break
			var fade := pow(0.01, i / (length * rate))
			samples[start + i] += sin(TAU * notes[n] * i / rate) * 0.35 * fade
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32767))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.data = data
	return wav


func _build_sounds() -> void:
	_sounds = {
		"kick": _jingle([110.0], 0.0, 0.18),
		"goal": _jingle([523.0, 659.0, 784.0, 1047.0], 0.11, 0.3),
		"save": _jingle([330.0, 262.0], 0.18, 0.25),
		"miss": _jingle([294.0, 247.0], 0.18, 0.25),
	}
	_player = AudioStreamPlayer.new()
	add_child(_player)


func _play(sound: String) -> void:
	_player.stream = _sounds[sound]
	_player.play()
