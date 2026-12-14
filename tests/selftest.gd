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


func _run() -> void:
	var game: Node = load("res://main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.set_process(false)

	var middle := rates(game, 0.0, 1.0)
	var corner := rates(game, 3.2, 2.6)
	var wide := rates(game, 3.9, 1.0)
	print("middle ", middle, "  corner ", corner, "  wide ", wide)
	check(middle.save > 300, "middle shots are usually saved")
	check(corner.goal > 260, "corner shots usually score")
	check(wide.miss == 400, "wide shots miss")

	for g in 50:
		game.new_game()
		for i in 5:
			advance(game, randf_range(0.4, 3.0))
			game.kick()
			advance(game, 2.0)
			check(game._hint.text != "", "a prompt shows once the next tap would work")
			game.proceed()
		check(game.state == game.State.OVER, "game ends after five shots")
		advance(game, 1.5)
		game.proceed()
		check(game.state == game.State.AIM and game.results.is_empty(), "game restarts")

	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shots="):
			await screenshots(game, arg.trim_prefix("--shots="))

	print("FAILURES: %d" % failures)
	quit(1 if failures else 0)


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
		for i in 4:
			game.proceed()
			advance(game, 0.5)
			game.kick()
			advance(game, 2.0)
		game.proceed()
		check(game.state == game.State.OVER, "screenshot run reaches the end screen")
		await shot_to("%s/%s-over.png" % [dir, tag])
