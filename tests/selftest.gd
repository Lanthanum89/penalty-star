extends SceneTree
## Run: godot --headless -s tests/selftest.gd
## Add "-- --shots=DIR" (without --headless) to save screenshots too.

var failures := 0


func _initialize() -> void:
	_run()


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", what)


func advance(game: Node, seconds: float) -> void:
	for i in int(seconds / 0.05):
		game.step(0.05)


func rates(game: Node, x: float, y: float) -> Dictionary:
	var tally := {"goal": 0, "save": 0, "miss": 0}
	for i in 400:
		game.new_game()
		game.shoot(x, y)
		advance(game, 1.4)
		tally[game.results[0]] += 1
	return tally


## Furthest the target reaches on the goal line, over a long sweep at full speed.
func max_stray(game: Node) -> Vector2:
	var reach := Vector2.ZERO
	game.new_game()
	for i in 4000:
		game.timer = i * 0.013
		var spot: Vector2 = game._move_aim()
		reach = Vector2(maxf(reach.x, absf(spot.x)), maxf(reach.y, spot.y))
	return reach


func _run() -> void:
	var game: Node = load("res://main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.set_process(false)

	# Set the level directly (not set_level) so running the tests leaves saved settings alone.
	game.level = 2  # Hard: the original odds
	var middle := rates(game, 0.0, 1.0)
	var corner := rates(game, 3.2, 2.6)
	var wide := rates(game, 3.9, 1.0)
	print("hard: middle ", middle, "  corner ", corner, "  wide ", wide)
	check(middle.save > 300, "hard: middle shots are usually saved")
	check(corner.goal > 260, "hard: corner shots usually score")
	check(wide.miss == 400, "wide shots miss")
	check(max_stray(game).x > game.HALF, "hard: the target can go wide")
	never_three_saves(game)

	game.level = 0  # Easy
	var easy_middle := rates(game, 0.0, 1.0)
	print("easy: middle ", easy_middle)
	check(easy_middle.goal > 220, "easy: even middle shots usually score")
	var reach := max_stray(game)
	check(reach.x < game.HALF and reach.y < game.HEIGHT, "easy: the target never leaves the goal")

	for i in game.LEVELS.size() - 1:
		var a: Dictionary = game.LEVELS[i]
		var b: Dictionary = game.LEVELS[i + 1]
		for key in ["aim_speed", "save_middle", "save_corner", "stray"]:
			check(a[key] <= b[key], "%s is no harder than %s on %s" % [a.name, b.name, key])
	game.level = game.DEFAULT_LEVEL

	for g in 50:
		game.new_game()
		for i in 5:
			advance(game, randf_range(0.4, 3.0))
			game.kick()
			advance(game, 2.0)
			check(game._hint.text != "", "a prompt shows once the next tap would work")
			game.proceed()
		check(game.state == game.State.OVER, "game ends after five shots")
		check(game.results.size() == game.SHOTS, "five results after five shots")
		check(game._score.text == "You scored %d" % game.results.count("goal"), "end score matches the results")
		advance(game, 1.5)
		game.proceed()
		check(game.state == game.State.AIM and game.results.is_empty(), "game restarts")

	keyboard_level_change(game)
	await hold_to_change(game)
	bad_settings(game)
	sound_setting(game)
	await sound_button(game)
	muted_is_silent(game)
	await tap_cue(game)

	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shots="):
			await screenshots(game, arg.trim_prefix("--shots="))

	print("FAILURES: %d" % failures)
	quit(1 if failures else 0)


## Hard saves most middle shots, but never three in a row, so nobody gets too fed up.
func never_three_saves(game: Node) -> void:
	game.new_game()
	var run := 0
	var longest := 0
	for i in 600:
		game.shoot(0.0, 1.0)
		advance(game, 1.4)
		run = run + 1 if game.results[-1] == "save" else 0
		longest = maxi(longest, run)
	print("hard: longest run of saves in 600 middle shots: ", longest)
	check(longest == 2, "hard: never three saves in a row (and two can happen)")


## A damaged or hand-edited settings file still loads as a real level.
func bad_settings(game: Node) -> void:
	var saved := FileAccess.get_file_as_bytes(game.SETTINGS_PATH)
	var expected := {"rubbish": game.DEFAULT_LEVEL, 99: 2, -5: 0, 1.7: 1, [2]: game.DEFAULT_LEVEL, true: game.DEFAULT_LEVEL}
	for value in expected:
		var cfg := ConfigFile.new()
		cfg.set_value("game", "level", value)
		cfg.save(game.SETTINGS_PATH)
		game.level = 0 if expected[value] != 0 else 2  # start somewhere else, so a skipped load shows
		game._load_level()
		check(game.level == expected[value], "saved level %s loads as level %d (got %d)" % [value, expected[value], game.level])
	FileAccess.open(game.SETTINGS_PATH, FileAccess.WRITE).store_string("not a settings file [[[")
	game.level = game.DEFAULT_LEVEL
	game._load_level()
	check(game.level == game.DEFAULT_LEVEL, "an unreadable settings file leaves the level alone")
	if saved.is_empty():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(game.SETTINGS_PATH))
	else:
		FileAccess.open(game.SETTINGS_PATH, FileAccess.WRITE).store_buffer(saved)
	game.level = game.DEFAULT_LEVEL


func restore_settings(game: Node, saved: PackedByteArray) -> void:
	if saved.is_empty():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(game.SETTINGS_PATH))
	else:
		FileAccess.open(game.SETTINGS_PATH, FileAccess.WRITE).store_buffer(saved)
	game.level = game.DEFAULT_LEVEL
	game.sound_on = true
	game._show_level()
	game._sound_button.queue_redraw()


## Sound on or off is saved alongside the level, and a damaged value means sound on.
func sound_setting(game: Node) -> void:
	var saved := FileAccess.get_file_as_bytes(game.SETTINGS_PATH)
	game.set_sound(false)
	game.sound_on = true
	game._load_sound()
	check(not game.sound_on, "sound off is saved and loads again")
	game.set_level(2)
	game.sound_on = true
	game._load_sound()
	check(not game.sound_on, "changing level keeps sound off")
	game.set_sound(true)
	game.sound_on = false
	game.level = 0
	game._load_sound()
	game._load_level()
	check(game.sound_on, "sound on is saved and loads again")
	check(game.level == 2, "changing sound keeps the level")

	for value in ["rubbish", "false", 0, 1, 2.5, [false], null]:
		var cfg := ConfigFile.new()
		cfg.set_value("game", "level", 1)
		cfg.set_value("game", "sound", value)
		cfg.save(game.SETTINGS_PATH)
		game.sound_on = false
		game._load_sound()
		check(game.sound_on, "saved sound %s loads as sound on" % [value])
	var cfg := ConfigFile.new()
	cfg.set_value("game", "level", 1)
	cfg.save(game.SETTINGS_PATH)
	game.sound_on = false
	game._load_sound()
	check(game.sound_on, "a settings file from before the sound button loads as sound on")
	FileAccess.open(game.SETTINGS_PATH, FileAccess.WRITE).store_string("not a settings file [[[")
	game.sound_on = true
	game._load_sound()
	check(game.sound_on, "an unreadable settings file leaves sound on")
	restore_settings(game, saved)


## Holding the sound button turns sound off and on; a short tap on it, or on an
## empty part of the end screen, plays again.
func sound_button(game: Node) -> void:
	var saved := FileAccess.get_file_as_bytes(game.SETTINGS_PATH)
	reach_end_screen(game)
	await process_frame  # lay out the end screen
	var speaker: Vector2 = game._sound_button.get_global_rect().get_center()
	check(game._hold_at(speaker) == game._sound_hold, "the sound button is where taps land")
	for i in game._level_buttons.size():
		check(not game._level_buttons[i].get_global_rect().intersects(game._sound_button.get_global_rect()), "the sound button is clear of the level buttons")

	var empty: Vector2 = root.get_visible_rect().size * Vector2(0.5, 0.62)
	check(game._hold_at(empty) == -1, "the middle of the end screen is empty")
	touch(game, empty, true)
	touch(game, empty, false)
	check(game.state == game.State.AIM, "a short tap on the empty end screen plays again")

	reach_end_screen(game)
	touch(game, speaker, true)
	advance(game, 0.3)
	touch(game, speaker, false)
	check(game.sound_on, "a short tap on the sound button leaves sound on")
	check(game.state == game.State.AIM, "a short tap on the sound button plays again")

	reach_end_screen(game)
	touch(game, speaker, true)
	advance(game, game.HOLD_TIME - 0.2)
	check(game.sound_on, "sound waits for the whole hold")
	advance(game, 0.3)
	check(not game.sound_on, "holding the sound button turns sound off")
	touch(game, speaker, false)
	check(game.state == game.State.OVER, "letting go after a hold doesn't play again")
	touch(game, speaker, true)
	advance(game, game.HOLD_TIME + 0.1)
	touch(game, speaker, false)
	check(game.sound_on, "holding it again turns sound back on")
	restore_settings(game, saved)


## The tap cue shows exactly when a tap would do something. At many moments in each
## state, note whether the cue shows, then really tap and see if anything happened.
func tap_cue(game: Node) -> void:
	var setups := {
		"aiming": func() -> void: game.new_game(),
		"after a shot": func() -> void:
			game.new_game()
			game.shoot(0.0, 1.0)
			advance(game, 1.1),  # the ball has landed: RUN_UP + FLIGHT is 1.05 seconds
		"after the last shot": func() -> void:
			game.new_game()
			for i in game.SHOTS:
				game.shoot(0.0, 1.0)
				advance(game, 1.1)
				if i < game.SHOTS - 1:
					advance(game, 1.0)
					game.proceed()
			,
		"on the end screen": func() -> void:
			reach_end_screen(game)
			game.timer = 0.0,
	}
	var empty: Vector2 = root.get_visible_rect().size * Vector2(0.5, 0.62)
	for name in setups:
		var seen := {true: 0, false: 0}
		for wait in [0.0, 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.65, 0.75, 0.8, 0.9, 0.95, 1.05, 1.1, 1.5, 3.0]:
			setups[name].call()
			var start_state: int = game.state
			var start_results: int = game.results.size()
			advance(game, wait)
			game.step(0.0)  # update the cue without moving time on
			var shown: bool = game._tap_cue.visible
			touch(game, empty, true)
			touch(game, empty, false)
			var worked: bool = game.state != start_state or game.results.size() != start_results
			check(shown == worked, "%s, %.2f s in: cue %s, tap %s" % [name, wait, "shows" if shown else "hidden", "works" if worked else "does nothing"])
			seen[shown] += 1
		check(seen[true] > 0 and seen[false] > 0, "%s: the cue is both hidden and shown at some point" % name)
	game.new_game()


## With sound off, _play() makes no sound.
func muted_is_silent(game: Node) -> void:
	game._player.stop()
	game._play("goal")
	check(game._player.playing, "with sound on, _play() makes a sound (so the next check means something)")
	game._player.stop()
	game.sound_on = false
	game._play("goal")
	check(not game._player.playing, "with sound off, _play() makes no sound")
	game.sound_on = true
	game._player.stop()


func press(game: Node, action: String) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	game._unhandled_input(event)


## Left/right change level on the end screen; Enter still plays again.
func keyboard_level_change(game: Node) -> void:
	# set_level saves the choice, so put any saved settings back afterwards.
	var saved := FileAccess.get_file_as_bytes(game.SETTINGS_PATH)
	game.level = 1
	game.new_game()
	for i in 5:
		game.shoot(0.0, 1.0)
		advance(game, 2.0)
		game.proceed()
	check(game.state == game.State.OVER, "keyboard test reaches the end screen")
	press(game, "ui_right")
	check(game.level == 2, "right arrow picks the next level")
	press(game, "ui_right")
	check(game.level == 2, "right arrow stops at the hardest level")
	press(game, "ui_left")
	press(game, "ui_left")
	check(game.level == 0, "left arrow picks easier levels")
	check(game.state == game.State.OVER, "changing level doesn't start a new game")
	advance(game, 1.5)
	press(game, "ui_accept")
	check(game.state == game.State.AIM, "Enter still plays again after changing level")
	if saved.is_empty():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(game.SETTINGS_PATH))
	else:
		FileAccess.open(game.SETTINGS_PATH, FileAccess.WRITE).store_buffer(saved)
	game.level = game.DEFAULT_LEVEL


func touch(game: Node, at: Vector2, down: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = down
	event.position = at
	game._unhandled_input(event)


func slide(game: Node, at: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = at
	event.button_mask = MOUSE_BUTTON_MASK_LEFT
	game._unhandled_input(event)


func reach_end_screen(game: Node) -> void:
	game.new_game()
	for i in 5:
		game.shoot(0.0, 1.0)
		advance(game, 2.0)
		game.proceed()
	advance(game, 1.5)  # past the pause before a tap can play again


## A short tap on a level button plays again; only holding one changes the level.
func hold_to_change(game: Node) -> void:
	var saved := FileAccess.get_file_as_bytes(game.SETTINGS_PATH)
	game.level = 1
	reach_end_screen(game)
	await process_frame  # lay out the end screen
	var easy: Vector2 = game._level_buttons[0].get_global_rect().get_center()
	var hard: Vector2 = game._level_buttons[2].get_global_rect().get_center()
	check(game._level_at(easy) == 0 and game._level_at(hard) == 2, "level buttons are where taps land")

	touch(game, hard, true)
	advance(game, 0.3)
	touch(game, hard, false)
	check(game.level == 1, "a short tap on a level button leaves the level alone")
	check(game.state == game.State.AIM, "a short tap on a level button plays again")

	reach_end_screen(game)
	touch(game, easy, true)
	advance(game, game.HOLD_TIME - 0.2)
	check(game.level == 1, "the level waits for the whole hold")
	advance(game, 0.3)
	check(game.level == 0, "holding a level button changes the level")
	check(game.state == game.State.OVER, "changing level doesn't start a new game")
	advance(game, 2.0)
	touch(game, easy, false)
	check(game.state == game.State.OVER, "letting go after a hold doesn't play again")
	touch(game, Vector2(5, 5), true)
	check(game.state == game.State.AIM, "a tap elsewhere still plays again after a hold")

	reach_end_screen(game)
	touch(game, hard, true)
	advance(game, 0.5)
	slide(game, Vector2(5, 5))
	advance(game, game.HOLD_TIME + 0.5)
	check(game.level == 0, "sliding off a level button stops the hold")
	touch(game, Vector2(5, 5), false)
	check(game.state == game.State.AIM, "letting go after sliding off plays again")

	if saved.is_empty():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(game.SETTINGS_PATH))
	else:
		FileAccess.open(game.SETTINGS_PATH, FileAccess.WRITE).store_buffer(saved)
	game.level = game.DEFAULT_LEVEL


func shot_to(path: String) -> void:
	for i in 3:
		await process_frame
	root.get_texture().get_image().save_png(path)


func screenshots(game: Node, dir: String) -> void:
	for size in [Vector2i(450, 900), Vector2i(1000, 560), Vector2i(800, 834), Vector2i(600, 800)]:
		root.size = size
		var tag := "%dx%d" % [size.x, size.y]
		game.new_game()
		advance(game, 0.5)
		await shot_to("%s/%s-aim.png" % [dir, tag])
		game.shoot(-2.8, 2.4)
		advance(game, 0.2)
		await shot_to("%s/%s-runup.png" % [dir, tag])
		advance(game, 1.2)
		await shot_to("%s/%s-result.png" % [dir, tag])
		advance(game, 1.0)
		await shot_to("%s/%s-result-tap.png" % [dir, tag])
		for i in 4:
			game.proceed()
			advance(game, 0.5)
			game.kick()
			advance(game, 2.0)
		game.proceed()
		check(game.state == game.State.OVER, "screenshot run reaches the end screen")
		await shot_to("%s/%s-over.png" % [dir, tag])
		advance(game, 1.2)
		await shot_to("%s/%s-over-tap.png" % [dir, tag])
		# The sound button half held, then turned off. Put the saved settings back afterwards.
		var saved := FileAccess.get_file_as_bytes(game.SETTINGS_PATH)
		var speaker: Vector2 = game._sound_button.get_global_rect().get_center()
		touch(game, speaker, true)
		advance(game, game.HOLD_TIME / 2.0)
		await shot_to("%s/%s-over-sound-held.png" % [dir, tag])
		advance(game, game.HOLD_TIME)
		touch(game, speaker, false)
		await shot_to("%s/%s-over-sound-off.png" % [dir, tag])
		restore_settings(game, saved)
