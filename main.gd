extends Node3D
## Penalty Star: tap to shoot wherever the moving target is.

const SHOTS := 5
## Difficulty levels, picked on the end screen. Lower numbers are easier.
##   aim_speed:   how fast the target moves
##   speed_up:    extra speed after each goal
##   save_middle: chance of a save if you shoot straight down the middle
##   save_corner: chance of a save if you shoot right into a corner
##   stray:       how far the target wanders past the posts and bar (0 = never wide)
const LEVELS := [
	{"name": "Easy", "aim_speed": 0.9, "speed_up": 0.0, "save_middle": 0.35, "save_corner": 0.05, "stray": 0.0},
	{"name": "Medium", "aim_speed": 1.3, "speed_up": 0.1, "save_middle": 0.6, "save_corner": 0.1, "stray": 0.2},
	{"name": "Hard", "aim_speed": 1.7, "speed_up": 0.2, "save_middle": 0.9, "save_corner": 0.2, "stray": 0.4},
]
const DEFAULT_LEVEL := 1
## Seconds a finger must stay on a level button to change the level.
## A shorter tap plays again, so a child can't change it by accident.
const HOLD_TIME := 1.5
const SETTINGS_PATH := "user://settings.cfg"

const HALF := 3.5     # half the goal width
const HEIGHT := 3.0
const GOAL_Z := -10.0
const BALL_START := Vector3(0, 0.38, 0)
const KEEPER_HOME := Vector3(0, 1.2, GOAL_Z + 0.3)
const RUN_UP := 0.3    # seconds the player takes to reach the ball
const FLIGHT := 0.75   # seconds the ball is in the air
const PLAYER_HOME := Vector3(-1.1, 0, 0.6)
const PLAYER_KICK := Vector3(-0.65, 0, 0.2)
const PLAYER_ART := {
	"ready": preload("res://assets/player_ready.png"),
	"run": preload("res://assets/player_run.png"),
	"cheer": preload("res://assets/player_cheer.png"),
	"oh": preload("res://assets/player_oh.png"),
}
const LION_ART := {
	"ready": preload("res://assets/lion_ready.png"),
	"happy": preload("res://assets/lion_happy.png"),
	"oh": preload("res://assets/lion_oh.png"),
}
const CUE_TIP := Vector2(36, 24)  # where the fingertip is in the tap cue
const CUE_SCALE := 0.9
const CONFETTI_COLOURS := ["ffd43b", "ff6b6b", "4dabf7", "ffffff", "cc5de8"]

enum State { AIM, FLYING, RESULT, OVER }

var state := State.AIM
var level := DEFAULT_LEVEL
var results: Array[String] = []
var timer := 0.0
var saves_in_a_row := 0
var sweep := Vector2.ZERO
var shot := {}

var _materials := {}
var _camera: Camera3D
var _keeper: Node3D
var _ball: MeshInstance3D
var _player_art: Sprite3D
var _keeper_art: Sprite3D
var _aim: Node3D
var _fans: Array[Dictionary] = []
var _bodies: MultiMesh
var _heads: MultiMesh
var _crowd_cheering := false
var _confetti: Array[Dictionary] = []
var _sounds := {}
var _stars: Control
var _message: Label
var _hint: Label
var _again: Label
var _tap_cue: Control     # a tapping hand, shown whenever a tap would do something
var _cue_time := 0.0
var _over: Control
var _verdict: Label
var _score: Label
var _over_stars: Control
var _level_buttons: Array[Button] = []
var _hold_fills: Array[Control] = []
var _hold_on := -1        # level button the finger went down on, or -1
var _held := 0.0          # seconds held so far; -1 once the finger slides off
var _hold_changed := false
var _sound_hold := -1     # hold index of the sound button, after the level buttons
var _sound_button: Control
var sound_on := true
var _player: AudioStreamPlayer


func _ready() -> void:
	_load_level()
	_load_sound()
	_build_world()
	_build_keeper()
	_build_player()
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
	# Keyboard and controller: left/right change level on the end screen.
	# The level buttons take no focus, so ui_accept still means "play again".
	if state == State.OVER:
		var step_by := 0
		if event.is_action_pressed("ui_left"):
			step_by = -1
		elif event.is_action_pressed("ui_right"):
			step_by = 1
		if step_by != 0:
			set_level(level + step_by)
			get_viewport().set_input_as_handled()
			return
	# Android sends touches as mouse clicks too, so this covers both.
	if _level_hold_input(event):
		get_viewport().set_input_as_handled()
		return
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
	_keeper_art.texture = LION_ART.ready
	_pose("ready", PLAYER_HOME)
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
	var saved := not wide and saves_in_a_row < 2 and randf() < lerpf(setting("save_middle"), setting("save_corner"), corner)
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
	_pose("cheer" if outcome == "goal" else "oh", _player_art.position * Vector3(1, 0, 1))
	_keeper_art.texture = LION_ART.oh if outcome == "goal" else LION_ART.happy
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
	_end_hold()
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
			# The player runs up, then the ball leaves their boot.
			var run := minf(timer / RUN_UP, 1.0)
			_pose("run", PLAYER_HOME.lerp(PLAYER_KICK, run))
			if timer >= RUN_UP and not shot.get("kicked", false):
				shot.kicked = true
				_play("kick")
			var t := clampf((timer - RUN_UP) / FLIGHT, 0.0, 1.0)
			var target: Vector3 = shot.target
			_ball.position = BALL_START.lerp(target, t) + Vector3.UP * sin(t * PI) * 0.7
			_ball.rotation = Vector3(-t * 14.0, t * 3.0, 0)
			var k := clampf((timer - RUN_UP) / 0.6, 0.0, 1.0)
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
			# Once a tap would work, say so, or a young child may just wait.
			if timer > 0.7 and _hint.text == "":
				_hint.text = "Tap to see your score!" if results.size() >= SHOTS else "Tap for the next shot!"
		State.OVER:
			_step_hold(dt)
	_update_tap_cue(dt)
	_animate_crowd()
	_animate_confetti(dt)


## True whenever a tap would do something: shoot, go on to the next shot or score,
## or play again. Matches the checks in kick() and proceed().
func tap_works() -> bool:
	match state:
		State.AIM:
			return timer >= 0.35
		State.RESULT:
			return timer > 0.7
		State.OVER:
			return timer > 1.0
	return false


func _update_tap_cue(dt: float) -> void:
	if not tap_works():
		_tap_cue.hide()
		_cue_time = 0.0
		return
	_cue_time += dt
	_place_tap_cue()
	_tap_cue.show()
	_tap_cue.queue_redraw()


## Beside the words if there's room, otherwise just under them.
func _place_tap_cue() -> void:
	var label := _again if state == State.OVER else _hint
	var font_size := label.get_theme_font_size("font_size")
	var half := label.get_theme_font("font").get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x / 2.0
	var rect := label.get_global_rect()
	# Fingertip level with the top half of the words, so the hand clears the level row below.
	var tip := rect.get_center() + Vector2(half + 36, -font_size * 0.3)
	if tip.x + 60 > rect.end.x:
		tip = rect.get_center() + Vector2(0, font_size * 0.6 + 26)
	_tap_cue.position = tip - CUE_TIP


func _move_aim() -> Vector2:
	var speed: float = setting("aim_speed") + goals() * setting("speed_up")
	var stray: float = setting("stray")
	# On harder levels the target strays past the posts and bar, so it is possible to miss.
	# With stray 0 it stays inside the goal once projected onto the goal line.
	_aim.position = Vector3(
		pingpong_wave(sweep.x + timer * speed) * (HALF - 0.4 + stray * 2.0),
		1.75 + pingpong_wave(sweep.y + timer * speed * 1.37) * (1.25 + stray * 0.5),
		GOAL_Z + 0.7)
	# Where the camera sees the target, projected onto the goal line.
	var eye := _camera.position
	var depth := (GOAL_Z - eye.z) / (_aim.position.z - eye.z)
	return Vector2(eye.x + (_aim.position.x - eye.x) * depth, eye.y + (_aim.position.y - eye.y) * depth)


## A value from the current difficulty level, e.g. setting("aim_speed").
func setting(key: String) -> float:
	return LEVELS[level][key]


## Changes difficulty from the next shot on, and remembers it for next time.
func set_level(index: int) -> void:
	level = clampi(index, 0, LEVELS.size() - 1)
	_save_settings()
	_show_level()


## Turns sound on or off, and remembers it for next time.
func set_sound(on: bool) -> void:
	sound_on = on
	if not on:
		_player.stop()
	_save_settings()
	_sound_button.queue_redraw()


func _save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("game", "level", level)
	cfg.set_value("game", "sound", sound_on)
	var err := cfg.save(SETTINGS_PATH)
	if err != OK:
		push_warning("Couldn't save settings to %s: %s" % [SETTINGS_PATH, error_string(err)])


func _load_level() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return
	# Only trust a number: anything else (a damaged or hand-edited file) falls back to the default.
	var saved: Variant = cfg.get_value("game", "level", DEFAULT_LEVEL)
	if saved is int or saved is float:
		level = clampi(int(saved), 0, LEVELS.size() - 1)
	else:
		level = DEFAULT_LEVEL


func _load_sound() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return
	# Only trust true or false: anything else (a damaged or hand-edited file) means sound on.
	var saved: Variant = cfg.get_value("game", "sound", true)
	sound_on = saved if saved is bool else true


## Holding a level button changes the level, and holding the sound button turns
## sound on or off. A short tap on either plays again, like a tap anywhere else.
## Returns true if it used the event.
func _level_hold_input(event: InputEvent) -> bool:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			var i := _hold_at(event.position) if state == State.OVER else -1
			if i < 0:
				return false
			_hold_on = i
			_held = 0.0
			_hold_changed = false
			return true
		if _hold_on < 0:
			return false
		var changed := _hold_changed
		_end_hold()
		if not changed:
			proceed()
		return true
	if event is InputEventMouseMotion and _hold_on >= 0 and _held >= 0.0 and not _hold_changed:
		if _hold_at(event.position) != _hold_on:
			_held = -1.0  # slid off: stop filling, and letting go plays again
			_hold_text(_hold_on, false)
			_hold_fills[_hold_on].queue_redraw()
	return false


func _step_hold(dt: float) -> void:
	if _hold_on < 0 or _held < 0.0 or _hold_changed:
		return
	_held += dt
	_hold_fills[_hold_on].queue_redraw()
	_hold_text(_hold_on, true)
	if _held >= HOLD_TIME:
		_hold_changed = true
		_hold_text(_hold_on, false)
		if _hold_on == _sound_hold:
			set_sound(not sound_on)
		else:
			set_level(_hold_on)
		_play("kick")  # silent when sound has just been turned off


func _end_hold() -> void:
	if _hold_on >= 0:
		_hold_fills[_hold_on].queue_redraw()
		_hold_text(_hold_on, false)
	_hold_on = -1
	_held = 0.0
	_hold_changed = false


## While a level button fills, its white letters get a dark outline so they read on yellow too.
func _hold_text(i: int, on: bool) -> void:
	if i >= _level_buttons.size():
		return  # the sound button has no words
	_level_buttons[i].add_theme_constant_override("outline_size", 8 if on else 0)


## Which level button is under a screen position, or -1.
func _level_at(at: Vector2) -> int:
	for i in _level_buttons.size():
		if _level_buttons[i].is_visible_in_tree() and _level_buttons[i].get_global_rect().has_point(at):
			return i
	return -1


## Which level button or the sound button is under a screen position, or -1.
func _hold_at(at: Vector2) -> int:
	var i := _level_at(at)
	if i < 0 and _sound_button.is_visible_in_tree() and _sound_button.get_global_rect().has_point(at):
		i = _sound_hold
	return i


func _show_level() -> void:
	for i in _level_buttons.size():
		_level_buttons[i].button_pressed = i == level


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
	var sky := ProceduralSkyMaterial.new()
	sky.sky_top_color = Color("2a6fc4")
	sky.sky_horizon_color = Color("bfe0f5")
	sky.ground_horizon_color = Color("bfe0f5")
	sky.ground_bottom_color = Color("3c5a3c")
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	env.sky.sky_material = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("dce8ff")
	env.ambient_light_energy = 0.6
	var world := WorldEnvironment.new()
	world.environment = env
	add_child(world)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -30, 0)
	sun.light_color = Color("fff1d6")
	sun.light_energy = 0.8
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 35.0
	add_child(sun)

	_camera = Camera3D.new()
	_camera.position = Vector3(0, 3.4, 6.5)
	add_child(_camera)
	_camera.look_at(Vector3(0, 0.9, -7))

	_build_pitch()
	for x in [-HALF, HALF]:
		_limb(Vector3(x, 0, GOAL_Z), Vector3(x, HEIGHT, GOAL_Z), 0.09, "ffffff")
		_limb(Vector3(x, HEIGHT, GOAL_Z), Vector3(x, HEIGHT, GOAL_Z - 1.4), 0.04, "d0d4da")
		_limb(Vector3(x, HEIGHT, GOAL_Z - 1.4), Vector3(x, 0, GOAL_Z - 1.4), 0.04, "d0d4da")
	_limb(Vector3(-HALF, HEIGHT, GOAL_Z), Vector3(HALF, HEIGHT, GOAL_Z), 0.09, "ffffff")
	_build_net()
	_build_stadium()


func _shader(code: String) -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = code
	var m := ShaderMaterial.new()
	m.shader = shader
	return m


## Mown grass with painted lines, drawn by a shader so it stays sharp close up.
func _build_pitch() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(80, 50)
	_add(plane, Vector3(0, 0, 0), "").material_override = _shader("""
shader_type spatial;
render_mode specular_disabled;
varying vec3 at;
void vertex() { at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
// Sine-free hash: sin() of large numbers turns blocky on some phone GPUs.
float hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
// Several octaves, each turned a little, so no square grid shows close to the camera.
float fbm(vec2 p) {
	mat2 turn = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
	float v = 0.0, a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * noise(p);
		p = turn * p * 2.03 + vec2(17.1, 9.3);
		a *= 0.5;
	}
	return v / 0.9375;
}
float stripe(float d) { return 1.0 - smoothstep(0.05, 0.09, abs(d)); }
void fragment() {
	vec2 p = at.xz;
	float mown = step(0.5, fract(p.y / 5.0));
	vec3 grass = mix(vec3(0.13, 0.36, 0.08), vec3(0.19, 0.47, 0.11), mown);
	// Soft patches, plus fine blade grain that fades out with distance instead of shimmering.
	float patches = fbm(p * 0.45) - 0.5;
	float clumps = fbm(p * 3.0) - 0.5;
	vec2 bp = p * vec2(70.0, 24.0);
	float grain = fbm(bp) - 0.5;
	float near = 1.0 - smoothstep(0.35, 1.2, length(fwidth(bp)));
	float blades = 0.5 + clumps * 0.6 + grain * near * 0.9;
	grass *= 1.0 + patches * 0.35 + clumps * 0.3 + grain * near * 0.45;
	float x = abs(p.x), z = p.y + 10.0; // z is the distance out from the goal line
	float paint = stripe(z) ;
	paint = max(paint, stripe(z - 3.5) * step(x, 6.0));
	paint = max(paint, stripe(x - 6.0) * step(0.0, z) * step(z, 3.5));
	paint = max(paint, stripe(z - 15.0) * step(x, 10.5));
	paint = max(paint, stripe(x - 10.5) * step(0.0, z) * step(z, 15.0));
	paint = max(paint, 1.0 - smoothstep(0.14, 0.18, length(p)));
	// worn patch around the penalty spot
	float worn = (1.0 - smoothstep(0.2, 1.3, length(p * vec2(1.0, 1.4)))) * noise(p * 7.0);
	grass = mix(grass, vec3(0.34, 0.27, 0.13), worn * 0.55);
	ALBEDO = mix(grass, vec3(0.9), paint * (0.75 + blades * 0.25));
	ROUGHNESS = 1.0;
}
""")


func _crowd_part(mesh: Mesh, colours: Array) -> MultiMesh:
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.use_colors = true
	multi.mesh = mesh
	multi.instance_count = colours.size()
	for i in colours.size():
		multi.set_instance_color(i, colours[i])
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 1.0
	var node := MultiMeshInstance3D.new()
	node.multimesh = multi
	node.material_override = m
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	return multi


func _build_stadium() -> void:
	var rows := 8
	var cols := 70
	var shirts := ["b3261e", "1f4e9c", "e8dcc0", "d99a1c", "2b2d33", "b3261e", "1f4e9c", "3a7d44"]
	var skins := ["f1c9a5", "c98d5f", "8d5a3a", "e8b48a", "5e3b26"]
	var body_colours := []
	var head_colours := []
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for row in rows:
		_box(Vector3(70, 0.6, 0.8), Vector3(0, 0.5 + row * 0.55, -16.0 - row * 0.8), "6b7280")
		for col in cols:
			var at := Vector3(-24 + col * 0.7 + rng.randf_range(-0.12, 0.12), 1.05 + row * 0.55, -16.0 - row * 0.8)
			_fans.append({"at": at, "offset": col * 0.7 + row})
			body_colours.append(Color(shirts[rng.randi() % shirts.size()]))
			head_colours.append(Color(skins[rng.randi() % skins.size()]))
	var body := CapsuleMesh.new()
	body.radius = 0.23
	body.height = 0.62
	body.radial_segments = 8
	body.rings = 2
	var head := SphereMesh.new()
	head.radius = 0.15
	head.height = 0.32
	head.radial_segments = 8
	head.rings = 4
	_bodies = _crowd_part(body, body_colours)
	_heads = _crowd_part(head, head_colours)
	_place_crowd(false)

	# roof, floodlights and advertising boards
	_box(Vector3(70, 0.35, 3.5), Vector3(0, 6.6, -22.5), "2b2f38")
	for x in range(-24, 25, 8):
		_box(Vector3(0.18, 6.6, 0.18), Vector3(x, 3.3, -23.0), "3d434f")
	var lamp := StandardMaterial3D.new()
	lamp.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lamp.albedo_color = Color("fffbe0")
	for x in [-9.0, 9.0]:
		_box(Vector3(0.25, 10, 0.25), Vector3(x, 5, -23.5), "8a9099")
		_box(Vector3(2.2, 1.1, 0.3), Vector3(x, 10.2, -23.3), "2b2f38")
		for i in 8:
			_sphere(0.34, Vector3(x - 0.75 + (i % 4) * 0.5, 9.95 + (i / 4) * 0.5, -23.1), "").material_override = lamp
	var boards := ["b3261e", "1f4e9c", "d99a1c"]
	var words := ["PENALTY STAR", "T1D FOOTBALL ACADEMY", "SHOOT FOR THE CORNERS"]
	for i in range(-3, 4):
		var n := posmod(i, 3)
		_box(Vector3(5.9, 0.9, 0.15), Vector3(i * 6.0, 0.5, -13.6), boards[n])
		var text := Label3D.new()
		text.text = words[n]
		text.font_size = 96
		text.pixel_size = 0.004
		text.outline_size = 0
		text.modulate = Color("fdf3d8")
		text.position = Vector3(i * 6.0, 0.5, -13.5)
		add_child(text)


func _place_crowd(cheering: bool) -> void:
	for i in _fans.size():
		var fan := _fans[i]
		var at: Vector3 = fan.at
		if cheering:
			at.y += absf(sin(timer * 10.0 + fan.offset)) * 0.3
		_bodies.set_instance_transform(i, Transform3D(Basis.IDENTITY, at))
		_heads.set_instance_transform(i, Transform3D(Basis.IDENTITY, at + Vector3(0, 0.42, 0)))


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


## A flat illustrated character standing in the 3D scene.
func _cutout(height: float, texture: Texture2D, parent: Node3D) -> Sprite3D:
	var art := Sprite3D.new()
	art.texture = texture
	art.pixel_size = height / texture.get_height()
	art.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	art.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	parent.add_child(art)
	return art


func _build_keeper() -> void:
	_keeper = Node3D.new()
	add_child(_keeper)
	_keeper_art = _cutout(2.5, LION_ART.ready, _keeper)
	_keeper_art.position.y = 0.05


func _build_player() -> void:
	_player_art = _cutout(1.75, PLAYER_ART.ready, self)


## Swaps the player's picture and stands it on the grass at the given spot.
func _pose(pose: String, at: Vector3) -> void:
	var texture: Texture2D = PLAYER_ART[pose]
	_player_art.texture = texture
	_player_art.position = at + Vector3(0, texture.get_height() * _player_art.pixel_size / 2.0, 0)


## A real football pattern: black pentagons and stitched white hexagons.
func _build_ball() -> void:
	_ball = _sphere(0.68, BALL_START, "")
	(_ball.mesh as SphereMesh).radial_segments = 48
	(_ball.mesh as SphereMesh).rings = 24
	_ball.material_override = _shader("""
shader_type spatial;
varying vec3 dir;
void vertex() { dir = normalize(VERTEX); }
const float P = 1.618034, Q = 0.618034;
void fragment() {
	vec3 d = normalize(dir);
	vec3 a = abs(d);
	// Nearest of the 12 pentagon centres and 20 hexagon centres.
	float pent[3];
	pent[0] = dot(a, normalize(vec3(0.0, 1.0, P)));
	pent[1] = dot(a, normalize(vec3(1.0, P, 0.0)));
	pent[2] = dot(a, normalize(vec3(P, 0.0, 1.0)));
	float hex[4];
	hex[0] = dot(a, normalize(vec3(1.0)));
	hex[1] = dot(a, normalize(vec3(0.0, Q, P)));
	hex[2] = dot(a, normalize(vec3(Q, P, 0.0)));
	hex[3] = dot(a, normalize(vec3(P, 0.0, Q)));
	float first = 9.0, second = 9.0, black = 0.0;
	for (int i = 0; i < 7; i++) {
		bool is_pent = i < 3;
		float v = acos(clamp(is_pent ? pent[i] : hex[i - 3], -1.0, 1.0)) * (is_pent ? 1.16 : 0.95);
		if (v < first) { second = first; first = v; black = is_pent ? 1.0 : 0.0; }
		else if (v < second) { second = v; }
	}
	float seam = 1.0 - smoothstep(0.012, 0.03, second - first);
	vec3 colour = mix(vec3(0.93, 0.92, 0.88), vec3(0.04), black);
	ALBEDO = mix(colour, vec3(0.2), seam);
	ROUGHNESS = 0.45;
}
""")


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
	if state == State.RESULT and shot.outcome == "goal":
		_place_crowd(true)
	elif _crowd_cheering:
		_place_crowd(false)
	_crowd_cheering = state == State.RESULT and shot.outcome == "goal"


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
			var centre := Vector2(_stars.size.x / 2.0 + (i - (SHOTS - 1) / 2.0) * 82, 40)
			if i >= results.size():
				_stars.draw_circle(centre, 24, Color(1, 1, 1, 0.6))
			elif results[i] == "goal":
				_draw_star(_stars, centre, 36, Color("ffd43b"))
			else:
				for d in [Vector2(20, 20), Vector2(20, -20)]:
					_stars.draw_line(centre - d, centre + d, Color("ff6b6b"), 12, true))

	_message = _label(layer, 130)
	_band(_message, 0.22, 180)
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
	_again = _label(shade, 50)
	_again.text = "Tap to play again"
	_band(_again, 0.72, 90)
	_build_level_picker(shade)
	_build_sound_button(shade)

	# Added last so it shows over the end screen too.
	_tap_cue = _canvas(layer)
	_tap_cue.size = Vector2(100, 110)
	_tap_cue.hide()
	_tap_cue.draw.connect(_draw_tap_cue)


## A hand that taps, with a ring spreading out from the fingertip. Drawn in code.
func _draw_tap_cue() -> void:
	_tap_cue.draw_set_transform(CUE_TIP * (1.0 - CUE_SCALE), 0.0, Vector2.ONE * CUE_SCALE)
	var p := fmod(_cue_time, 1.2) / 1.2
	var ring := clampf((p - 0.12) / 0.7, 0.0, 1.0)
	if ring > 0.0 and ring < 1.0:
		var r := 12.0 + ring * 34.0
		_tap_cue.draw_arc(CUE_TIP, r, 0, TAU, 40, Color(0.11, 0.23, 0.34, (1.0 - ring) * 0.8), 10.0, true)
		_tap_cue.draw_arc(CUE_TIP, r, 0, TAU, 40, Color(1.0, 0.83, 0.23, 1.0 - ring), 6.0, true)
	var press := Vector2(0, sin(p / 0.25 * PI) * 8.0 if p < 0.25 else 0.0)
	# A pointing finger, three folded fingers, a palm and a thumb, as rounded sticks.
	var parts := [
		[Vector2(36, 30), Vector2(36, 64), 9.0],
		[Vector2(47, 58), Vector2(47, 68), 8.0],
		[Vector2(57, 60), Vector2(57, 70), 8.0],
		[Vector2(66, 64), Vector2(66, 74), 8.0],
		[Vector2(44, 82), Vector2(54, 84), 20.0],
		[Vector2(27, 80), Vector2(18, 66), 8.0],
	]
	for pass_colour in [Color("1b3a57"), Color.WHITE]:
		var grow := 3.5 if pass_colour != Color.WHITE else 0.0
		for part in parts:
			var a: Vector2 = part[0] + press
			var b: Vector2 = part[1] + press
			var r: float = part[2] + grow
			_tap_cue.draw_line(a, b, pass_colour, r * 2.0)
			_tap_cue.draw_circle(a, r, pass_colour)
			_tap_cue.draw_circle(b, r, pass_colour)


## Easy / Medium / Hard, on the end screen so a grown-up can change it between games.
## The buttons only show the level: holding one changes it (see _level_hold_input).
func _build_level_picker(parent: Control) -> void:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 14)
	_band(row, 0.88, 80)
	parent.add_child(row)
	var note := _label(parent, 26, Color(1, 1, 1, 0.75))
	note.text = "Hold to change"
	note.anchor_right = 1.0
	note.anchor_top = 0.88
	note.anchor_bottom = 0.88
	note.offset_top = 40
	note.offset_bottom = 72
	var group := ButtonGroup.new()
	for i in LEVELS.size():
		var button := Button.new()
		button.text = LEVELS[i].name
		button.toggle_mode = true
		button.button_group = group
		button.focus_mode = Control.FOCUS_NONE  # keyboard uses left/right instead, see _unhandled_input
		button.custom_minimum_size = Vector2(190, 76)
		button.add_theme_font_size_override("font_size", 38)
		button.add_theme_color_override("font_outline_color", Color("1b3a57"))
		for colour in ["font_color", "font_hover_color", "font_focus_color"]:
			button.add_theme_color_override(colour, Color.WHITE)
		for colour in ["font_pressed_color", "font_hover_pressed_color"]:
			button.add_theme_color_override(colour, Color("1b3a57"))
		var off := _pill(Color(1, 1, 1, 0.12))
		var on := _pill(Color("ffd43b"))
		for style in ["normal", "hover", "focus"]:
			button.add_theme_stylebox_override(style, off)
		for style in ["pressed", "hover_pressed"]:
			button.add_theme_stylebox_override(style, on)
		button.mouse_filter = Control.MOUSE_FILTER_IGNORE  # taps go to _unhandled_input
		# While held, the pill fills with yellow from the left.
		var fill := Control.new()
		fill.show_behind_parent = true
		fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		fill.set_anchors_preset(Control.PRESET_FULL_RECT)
		var full := _pill(Color("ffd43b"))
		fill.draw.connect(func() -> void:
			if _hold_on == i and _held > 0.0 and not _hold_changed:
				var w := maxf(fill.size.x * minf(_held / HOLD_TIME, 1.0), fill.size.y)
				full.draw(fill.get_canvas_item(), Rect2(0, 0, w, fill.size.y)))
		button.add_child(fill)
		_hold_fills.append(fill)
		row.add_child(button)
		_level_buttons.append(button)
	_show_level()


## A small speaker in the top corner of the end screen, away from where a child taps
## to play again. Like the level buttons, it only changes when held.
func _build_sound_button(parent: Control) -> void:
	var button := Control.new()
	button.mouse_filter = Control.MOUSE_FILTER_IGNORE  # taps go to _unhandled_input
	button.anchor_left = 1.0
	button.anchor_right = 1.0
	button.offset_left = -96
	button.offset_right = -20
	button.offset_top = 20
	button.offset_bottom = 96
	button.draw.connect(func() -> void:
		var centre := button.size / 2.0
		var radius := minf(centre.x, centre.y)
		button.draw_circle(centre, radius, Color(1, 1, 1, 0.12))
		# While held, it fills with yellow like a clock hand going round.
		if _hold_on == _sound_hold and _held > 0.0 and not _hold_changed:
			var points := PackedVector2Array([centre])
			var turn := TAU * minf(_held / HOLD_TIME, 1.0)
			for k in 41:
				var a := -PI / 2.0 + turn * k / 40.0
				points.append(centre + Vector2(cos(a), sin(a)) * radius)
			if turn > 0.05:
				button.draw_colored_polygon(points, Color("ffd43b"))
		button.draw_arc(centre, radius - 1.5, 0, TAU, 48, Color("ffd43b"), 3, true)
		_draw_speaker(button, centre + Vector2(-6, 0), sound_on))
	parent.add_child(button)
	_sound_button = button
	_sound_hold = _hold_fills.size()
	_hold_fills.append(button)


## A speaker with sound waves, or crossed out when sound is off.
func _draw_speaker(on: Control, at: Vector2, loud: bool) -> void:
	var dark := Color("1b3a57")
	var body := PackedVector2Array()
	for p in [Vector2(-16, -8), Vector2(-5, -8), Vector2(8, -20), Vector2(8, 20), Vector2(-5, 8), Vector2(-16, 8)]:
		body.append(at + p)
	on.draw_colored_polygon(body, Color.WHITE)
	body.append(body[0])
	on.draw_polyline(body, dark, 3.0, true)
	if loud:
		for r in [11.0, 20.0]:
			on.draw_arc(at + Vector2(10, 0), r, -0.8, 0.8, 12, dark, 8.0, true)
			on.draw_arc(at + Vector2(10, 0), r, -0.8, 0.8, 12, Color.WHITE, 4.0, true)
	else:
		for d in [Vector2(9, 9), Vector2(9, -9)]:
			on.draw_line(at + Vector2(23, 0) - d, at + Vector2(23, 0) + d, dark, 9.0, true)
		for d in [Vector2(9, 9), Vector2(9, -9)]:
			on.draw_line(at + Vector2(23, 0) - d, at + Vector2(23, 0) + d, Color.WHITE, 5.0, true)


func _pill(fill: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = Color("ffd43b")
	box.set_border_width_all(3)
	box.set_corner_radius_all(38)
	return box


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
	if not sound_on:
		return
	_player.stream = _sounds[sound]
	_player.play()
