extends Node2D
## Scratch card: drag to scratch the foil, match 3 values to win coins.
## Emits card_finished(payout) once every cell is revealed.

signal card_finished(payout: int)

enum State { SLIDING, SCRATCHING, RESOLVING, DONE }

const GRID := 3
const CELL := 108          # cell size on screen (px)
const PIX := 4             # one foil pixel = 4 screen pixels (chunky pixel look)
const FOIL_SIZE := 81      # GRID * CELL / PIX
const CELL_PX := 27        # foil pixels per cell side
const BRUSH := 5           # scratch radius in foil pixels
const G := Vector2(-162, -150)  # grid top-left in local space

var VALUES = [1, 2, 5, 10, 25, 100]
# [value, weight]  value 0 = losing card. Expected value ~4.75 coins/card.
var WIN_TABLE = [[0, 40], [2, 25], [5, 18], [10, 11], [25, 5], [100, 1]]
var VALUE_COLORS = {
	1: Color("9aa0a6"), 2: Color("c08a5b"), 5: Color("7fb069"),
	10: Color("4aa3ff"), 25: Color("b65cff"), 100: Color("ffc23a"),
}

var bonus := 0
var state := State.SLIDING
var cells := []
var revealed := []
var cleared := []
var cell_pop := []
var win_value := 0
var win_cells := []
var card_offset := Vector2.ZERO
var card_rot := 0.0
var result_alpha := 0.0
var t := 0.0
var last_scratch := -1.0
var last_pos = null
var sound_cd := 0.0
var font: Font

var foil_img: Image
var foil_tex: ImageTexture
var foil_dirty := false
var shavings: CPUParticles2D
var burst: CPUParticles2D

var snd_scratch: AudioStreamWAV
var snd_reveal: AudioStreamWAV
var snd_win: AudioStreamWAV
var snd_lose: AudioStreamWAV
var snd_slide: AudioStreamWAV


func _ready() -> void:
	font = ThemeDB.fallback_font
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	foil_img = Image.create_empty(FOIL_SIZE, FOIL_SIZE, false, Image.FORMAT_RGBA8)
	foil_tex = ImageTexture.create_from_image(foil_img)

	shavings = CPUParticles2D.new()
	shavings.local_coords = false
	shavings.emitting = false
	shavings.amount = 40
	shavings.lifetime = 0.6
	shavings.direction = Vector2(0, -1)
	shavings.spread = 180.0
	shavings.initial_velocity_min = 60.0
	shavings.initial_velocity_max = 180.0
	shavings.gravity = Vector2(0, 700)
	shavings.scale_amount_min = 3.0
	shavings.scale_amount_max = 6.0
	shavings.color = Color("c9ccd4")
	add_child(shavings)

	burst = CPUParticles2D.new()
	burst.emitting = false
	burst.one_shot = true
	burst.explosiveness = 1.0
	burst.lifetime = 1.2
	burst.direction = Vector2(0, -1)
	burst.spread = 180.0
	burst.initial_velocity_min = 200.0
	burst.initial_velocity_max = 550.0
	burst.gravity = Vector2(0, 800)
	burst.scale_amount_min = 4.0
	burst.scale_amount_max = 10.0
	var grad := Gradient.new()
	grad.set_color(0, Color("ffe27a"))
	grad.set_color(1, Color(1.0, 0.75, 0.2, 0.0))
	burst.color_ramp = grad
	add_child(burst)

	snd_scratch = _make_wav(400, 300, 0.05, 0.25, 0.9)
	snd_reveal = _make_wav(660, 990, 0.1, 0.3)
	snd_win = _make_wav(880, 880, 0.5, 0.3)
	snd_lose = _make_wav(400, 200, 0.35, 0.25, 0.0, true)
	snd_slide = _make_wav(500, 900, 0.15, 0.2, 0.7)

	get_viewport().size_changed.connect(_layout)
	_layout()
	_new_card()


func _layout() -> void:
	position = get_viewport_rect().size / 2.0 + Vector2(0, 30)


# ---------------------------------------------------------------- card setup

func _generate() -> void:
	var total := 0
	for row in WIN_TABLE:
		total += row[1]
	var x := randi() % total
	win_value = 0
	for row in WIN_TABLE:
		x -= row[1]
		if x < 0:
			win_value = row[0]
			break

	# Every non-winning value appears at most twice, so there's only ever one triple
	# (and lots of tempting pairs).
	var pool := []
	for v in VALUES:
		if v != win_value:
			pool.append(v)
			pool.append(v)
	pool.shuffle()

	cells = []
	if win_value > 0:
		cells = [win_value, win_value, win_value]
	while cells.size() < GRID * GRID:
		cells.append(pool.pop_back())
	cells.shuffle()

	win_cells = []
	if win_value > 0:
		for i in cells.size():
			if cells[i] == win_value:
				win_cells.append(i)


func _new_card() -> void:
	_generate()
	revealed = []
	cleared = []
	cell_pop = []
	for i in GRID * GRID:
		revealed.append(false)
		cleared.append(0)
		cell_pop.append(1.0)

	# Silver foil with a bit of sparkle noise and diagonal sheen stripes
	for y in FOIL_SIZE:
		for x in FOIL_SIZE:
			var col := Color("b8bcc6")
			if (x + y) % 11 < 2:
				col = col.lightened(0.18)
			col = col.lightened(randf() * 0.06)
			foil_img.set_pixel(x, y, col)
	foil_tex.update(foil_img)

	result_alpha = 0.0
	last_pos = null
	state = State.SLIDING
	card_offset = Vector2(800, 0)
	card_rot = 0.15
	var tw := create_tween().set_parallel()
	tw.tween_property(self, "card_offset", Vector2.ZERO, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "card_rot", 0.0, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.chain().tween_callback(func(): state = State.SCRATCHING)
	_play(snd_slide)


func _next_card() -> void:
	state = State.SLIDING
	var tw := create_tween().set_parallel()
	tw.tween_property(self, "card_offset", Vector2(-900, 0), 0.3).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(self, "card_rot", -0.2, 0.3)
	tw.chain().tween_callback(_new_card)


# ---------------------------------------------------------------- scratching

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			if state == State.DONE:
				_next_card()
				return
			last_pos = null
			_scratch_to(get_local_mouse_position())
		else:
			last_pos = null
	elif event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_LEFT):
		_scratch_to(get_local_mouse_position())
	elif event.is_action_pressed("ui_accept") and state == State.DONE:
		_next_card()


func _scratch_to(p: Vector2) -> void:
	if state != State.SCRATCHING:
		return
	var hit := false
	if last_pos == null:
		hit = _scratch_at(p)
	else:
		# Fill in the gaps when the mouse moves fast
		var steps: int = maxi(1, int(p.distance_to(last_pos) / (BRUSH * PIX * 0.5)))
		for i in range(1, steps + 1):
			if _scratch_at(last_pos.lerp(p, float(i) / steps)):
				hit = true
	last_pos = p

	if hit:
		shavings.global_position = to_global(p)
		shavings.emitting = true
		last_scratch = t
		if sound_cd <= 0.0:
			_play(snd_scratch, randf_range(0.8, 1.4))
			sound_cd = 0.05
		_check_cells()


func _scratch_at(p: Vector2) -> bool:
	var fp := (p - card_offset - G) / PIX
	var cx := int(fp.x)
	var cy := int(fp.y)
	var hit := false
	for dy in range(-BRUSH, BRUSH + 1):
		for dx in range(-BRUSH, BRUSH + 1):
			if dx * dx + dy * dy > BRUSH * BRUSH:
				continue
			var x := cx + dx
			var y := cy + dy
			if x < 0 or y < 0 or x >= FOIL_SIZE or y >= FOIL_SIZE:
				continue
			if foil_img.get_pixel(x, y).a > 0.0:
				foil_img.set_pixel(x, y, Color(0, 0, 0, 0))
				cleared[(y / CELL_PX) * GRID + x / CELL_PX] += 1
				hit = true
	if hit:
		foil_dirty = true
	return hit


func _check_cells() -> void:
	for i in GRID * GRID:
		if not revealed[i] and cleared[i] > CELL_PX * CELL_PX * 0.5:
			_reveal_cell(i)


func _reveal_cell(i: int) -> void:
	revealed[i] = true
	# Clear the rest of the cell's foil
	var ox := (i % GRID) * CELL_PX
	var oy := (i / GRID) * CELL_PX
	for y in CELL_PX:
		for x in CELL_PX:
			foil_img.set_pixel(ox + x, oy + y, Color(0, 0, 0, 0))
	foil_dirty = true

	create_tween().tween_method(func(v: float): cell_pop[i] = v, 1.45, 1.0, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_play(snd_reveal, 0.8 + VALUES.find(cells[i]) * 0.12)

	if not revealed.has(false):
		state = State.RESOLVING
		get_tree().create_timer(0.3).timeout.connect(_finish)


func _finish() -> void:
	state = State.DONE
	var payout := win_value + bonus
	if win_value > 0:
		var tier := VALUES.find(win_value)
		burst.position = G + Vector2(CELL * GRID, CELL * GRID) / 2.0
		burst.amount = 20 + tier * 30
		burst.restart()
		burst.emitting = true
		var tw := create_tween()
		tw.tween_property(self, "card_rot", 0.06, 0.06)
		tw.tween_property(self, "card_rot", -0.05, 0.08)
		tw.tween_property(self, "card_rot", 0.0, 0.2).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
		var notes := [1.0, 1.26, 1.5, 2.0, 2.52, 3.0]
		for n in tier + 1:
			_play(snd_win, notes[n], n * 0.08)
	else:
		_play(snd_lose)
	create_tween().tween_property(self, "result_alpha", 1.0, 0.25)
	card_finished.emit(payout)


func _process(delta: float) -> void:
	t += delta
	sound_cd -= delta
	if foil_dirty:
		foil_tex.update(foil_img)
		foil_dirty = false
	if t - last_scratch > 0.06:
		shavings.emitting = false
	queue_redraw()


# ---------------------------------------------------------------- drawing

func _draw() -> void:
	draw_set_transform(card_offset, card_rot, Vector2.ONE)

	# Card
	var card := Rect2(-190, -215, 380, 470)
	draw_rect(Rect2(card.position + Vector2(8, 10), card.size), Color(0, 0, 0, 0.3))
	draw_rect(card, Color("2a9d8f"))
	draw_rect(card.grow(-10), Color("5fd3c3"), false, 3.0)
	draw_string_outline(font, Vector2(-190, -170), "SCRATCH & WIN", HORIZONTAL_ALIGNMENT_CENTER, 380, 34, 8, Color("1d6b62"))
	draw_string(font, Vector2(-190, -170), "SCRATCH & WIN", HORIZONTAL_ALIGNMENT_CENTER, 380, 34, Color("fff3c4"))

	# Cells
	for i in GRID * GRID:
		var r := Rect2(G + Vector2(i % GRID, i / GRID) * CELL + Vector2(4, 4), Vector2(CELL - 8, CELL - 8))
		draw_rect(r, Color("fff8ec"))
		if state == State.DONE and i in win_cells:
			draw_rect(r.grow(3), Color(1.0, 0.85, 0.2, 0.6 + 0.4 * sin(t * 8.0)), false, 5.0)
		var center := r.get_center()
		var v: int = cells[i]
		var col: Color = VALUE_COLORS[v]
		var pop: float = cell_pop[i]
		draw_circle(center, 37.0 * pop, col.darkened(0.4))
		draw_circle(center, 34.0 * pop, col)
		var fs := int(26 * pop)
		var tp := center + Vector2(-50, fs * 0.35)
		draw_string_outline(font, tp, str(v), HORIZONTAL_ALIGNMENT_CENTER, 100, fs, 6, Color(0, 0, 0, 0.6))
		draw_string(font, tp, str(v), HORIZONTAL_ALIGNMENT_CENTER, 100, fs, Color.WHITE)

	# Foil on top
	draw_texture_rect(foil_tex, Rect2(G, Vector2(CELL * GRID, CELL * GRID)), false)

	# Footer text
	if state == State.DONE:
		var won := win_value > 0
		var txt: String = ("WIN %d!" % win_value) if won else "No match"
		var tc: Color = Color("ffe27a") if won else Color("d8e2e0")
		draw_string_outline(font, Vector2(-190, 212), txt, HORIZONTAL_ALIGNMENT_CENTER, 380, 34, 8, Color(0, 0, 0, 0.5 * result_alpha))
		draw_string(font, Vector2(-190, 212), txt, HORIZONTAL_ALIGNMENT_CENTER, 380, 34, Color(tc, result_alpha))
		draw_string(font, Vector2(-190, 240), "+%d item bonus   |   click for next card" % bonus, HORIZONTAL_ALIGNMENT_CENTER, 380, 17, Color(1, 1, 1, 0.8 * result_alpha))
	else:
		draw_string(font, Vector2(-190, 205), "Scratch to reveal - match 3 to win!", HORIZONTAL_ALIGNMENT_CENTER, 380, 20, Color("e8fff9"))
		draw_string(font, Vector2(-190, 235), "Item bonus: +%d coins per card" % bonus, HORIZONTAL_ALIGNMENT_CENTER, 380, 17, Color(1, 1, 1, 0.7))

	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


# ---------------------------------------------------------------- sound

func _play(stream: AudioStream, pitch := 1.0, delay := 0.0) -> void:
	if delay > 0.0:
		await get_tree().create_timer(delay).timeout
	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.pitch_scale = pitch
	add_child(p)
	p.play()
	p.finished.connect(p.queue_free)


func _make_wav(f0: float, f1: float, dur: float, vol: float, noise := 0.0, square := false) -> AudioStreamWAV:
	var rate := 44100
	var n := int(rate * dur)
	var data := PackedByteArray()
	data.resize(n * 2)
	var phase := 0.0
	for i in n:
		var k := float(i) / n
		phase += TAU * lerpf(f0, f1, k) / rate
		var s: float
		if square:
			s = signf(sin(phase)) * 0.6
		else:
			s = sin(phase) + 0.3 * sin(phase * 2.0)
		s = lerpf(s, randf_range(-1.0, 1.0), noise)
		var env := minf(1.0, i / (rate * 0.004)) * pow(1.0 - k, 2.0)
		data.encode_s16(i * 2, int(clampf(s * env * vol, -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.stereo = false
	w.data = data
	return w
