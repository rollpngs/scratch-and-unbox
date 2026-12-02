extends Node2D
## Loot box opening prototype. Everything (visuals + sounds) is generated in code,
## so no assets are needed. Click / Space to open, click again to collect.
## Hold Space to auto-roll.

signal item_collected(item: Dictionary, rarity: int, is_new: bool)

enum State { EMPTY, IDLE, OPENING, REVEALED, RESETTING }

var RARITIES = [
	{"name": "Common",    "color": Color("dfe6ee"), "weight": 60},
	{"name": "Rare",      "color": Color("4aa3ff"), "weight": 25},
	{"name": "Epic",      "color": Color("b65cff"), "weight": 11},
	{"name": "Legendary", "color": Color("ffc23a"), "weight": 4},
]

# shape: 0 = circle, 1 = diamond, 2 = hexagon, 3 = star
var ITEMS = [
	[
		{"name": "Lost Sock",   "shape": 0, "color": Color("d9cfb8")},
		{"name": "Pebble",      "shape": 0, "color": Color("8f8a85")},
		{"name": "Bottle Cap",  "shape": 2, "color": Color("c9463d")},
		{"name": "Paperclip",   "shape": 1, "color": Color("aab4c0")},
		{"name": "Rubber Band", "shape": 0, "color": Color("e8a33c")},
		{"name": "Old Button",  "shape": 2, "color": Color("6b8f71")},
	],
	[
		{"name": "Rubber Duck", "shape": 0, "color": Color("ffd93d")},
		{"name": "Marble",      "shape": 0, "color": Color("4ab0ff")},
		{"name": "Toy Robot",   "shape": 1, "color": Color("9fb3c8")},
		{"name": "Seashell",    "shape": 2, "color": Color("f2b5a0")},
	],
	[
		{"name": "Crystal Skull", "shape": 2, "color": Color("b7e4ff")},
		{"name": "Pocket Watch",  "shape": 0, "color": Color("d4a84a")},
		{"name": "Dragon Egg",    "shape": 1, "color": Color("7d3cff")},
	],
	[
		{"name": "Golden Soy Bottle", "shape": 3, "color": Color("ffcf3a")},
		{"name": "Fallen Star",       "shape": 3, "color": Color("fff2a8")},
		{"name": "Tiny Crown",        "shape": 3, "color": Color("ffb000")},
	],
]

const BOX_BODY := Color("e0574f")
const BOX_DARK := Color("a83a35")
const RIBBON := Color("ffd34d")
const EMPTY_HINT := "No boxes left - buy one, or go scratch for coins"

var state := State.EMPTY
var boxes := 0
var rarity := 0
var item := {}
var counts := [0, 0, 0, 0]
var unique := {}
var total_items := 0
var t := 0.0
var reveal_time := 0.0

# Animated values (tweened, drawn in _draw)
var c := Vector2.ZERO
var box_pos := Vector2.ZERO
var box_rot := 0.0
var box_scale := Vector2.ONE
var box_alpha := 1.0
var shake_amt := 0.0
var shake_offset := Vector2.ZERO
var lid_offset := Vector2.ZERO
var lid_rot := 0.0
var glow_color := Color.WHITE
var glow_amt := 0.0
var rays_alpha := 0.0
var rays_rot := 0.0
var item_scale := 0.0
var item_pos := Vector2.ZERO
var trauma := 0.0

# Nodes
var camera: Camera2D
var particles: CPUParticles2D
var flash: ColorRect
var flash_layer: CanvasLayer
var counter_label: Label
var rarity_label: Label
var name_label: Label
var hint_label: Label

# Sounds
var snd_tick: AudioStreamWAV
var snd_upgrade: AudioStreamWAV
var snd_burst: AudioStreamWAV
var snd_chime: AudioStreamWAV
var snd_thump: AudioStreamWAV
var snd_collect: AudioStreamWAV


func _ready() -> void:
	randomize()
	RenderingServer.set_default_clear_color(Color("1b1726"))
	for pool in ITEMS:
		total_items += pool.size()

	camera = Camera2D.new()
	add_child(camera)

	particles = CPUParticles2D.new()
	particles.emitting = false
	particles.one_shot = true
	particles.explosiveness = 1.0
	particles.lifetime = 1.3
	particles.direction = Vector2(0, -1)
	particles.spread = 180.0
	particles.initial_velocity_min = 250.0
	particles.initial_velocity_max = 700.0
	particles.gravity = Vector2(0, 900)
	particles.damping_min = 40.0
	particles.damping_max = 120.0
	particles.scale_amount_min = 4.0
	particles.scale_amount_max = 11.0
	particles.angular_velocity_min = -400.0
	particles.angular_velocity_max = 400.0
	add_child(particles)

	counter_label = _make_label(22, Color("cfc8e6"))
	rarity_label = _make_label(44, Color.WHITE)
	name_label = _make_label(30, Color.WHITE)
	hint_label = _make_label(20, Color(1, 1, 1, 0.5))

	flash_layer = CanvasLayer.new()
	flash_layer.layer = 10
	add_child(flash_layer)
	flash = ColorRect.new()
	flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	flash.color = Color(1, 1, 1, 0)
	flash_layer.add_child(flash)

	snd_tick = _make_wav(1100, 1400, 0.05, 0.25, 0.0, true)
	snd_upgrade = _make_wav(700, 1700, 0.2, 0.35)
	snd_burst = _make_wav(320, 50, 0.55, 0.9, 0.55)
	snd_chime = _make_wav(880, 880, 0.6, 0.3)
	snd_thump = _make_wav(170, 45, 0.18, 0.8, 0.2)
	snd_collect = _make_wav(1200, 2200, 0.09, 0.3)

	get_viewport().size_changed.connect(_layout)
	_layout()
	_update_counter()
	rarity_label.modulate.a = 0
	name_label.modulate.a = 0
	box_alpha = 0.0
	hint_label.text = EMPTY_HINT


func _layout() -> void:
	var s := get_viewport_rect().size
	c = s / 2.0
	camera.position = c
	particles.position = c + Vector2(0, -20)
	for l in [counter_label, rarity_label, name_label, hint_label]:
		l.size = Vector2(s.x, 60)
		l.position.x = 0
		l.pivot_offset = l.size / 2.0
	counter_label.position.y = 80
	rarity_label.position.y = c.y + 85
	name_label.position.y = c.y + 140
	hint_label.position.y = s.y - 60


func _make_label(font_size: int, color: Color) -> Label:
	var l := Label.new()
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_constant_override("outline_size", 10)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(l)
	return l


# ---------------------------------------------------------------- input / loop

func _unhandled_input(event: InputEvent) -> void:
	var pressed := false
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		pressed = true
	elif event.is_action_pressed("ui_accept"):
		pressed = true
	if pressed:
		_on_press()


func _on_press() -> void:
	match state:
		State.IDLE:
			_open()
		State.REVEALED:
			if reveal_time > 0.25:
				_collect()


func _process(delta: float) -> void:
	t += delta
	rays_rot += delta * 0.4

	match state:
		State.IDLE:
			box_rot = sin(t * 2.0) * 0.03
			shake_offset = Vector2.ZERO
			if Input.is_action_pressed("ui_accept"):
				_open()
		State.OPENING:
			shake_offset = Vector2(randf_range(-1, 1), randf_range(-1, 1)) * shake_amt
			box_rot = randf_range(-1, 1) * shake_amt * 0.006
		State.REVEALED:
			reveal_time += delta
			# Hold Space to keep rolling
			if Input.is_action_pressed("ui_accept") and reveal_time > 0.7:
				_collect()

	camera.offset = Vector2(randf_range(-1, 1), randf_range(-1, 1)) * trauma * trauma * 30.0
	trauma = max(trauma - delta * 1.6, 0.0)
	queue_redraw()


# ---------------------------------------------------------------- the opening

func _roll_rarity() -> int:
	var total := 0
	for r in RARITIES:
		total += r["weight"]
	var x := randi() % total
	for i in RARITIES.size():
		x -= RARITIES[i]["weight"]
		if x < 0:
			return i
	return 0


func _open() -> void:
	if boxes <= 0:
		return
	boxes -= 1
	state = State.OPENING
	rarity = _roll_rarity()
	item = ITEMS[rarity].pick_random()
	hint_label.text = ""
	glow_color = RARITIES[0]["color"]

	# Anticipation: squash, then a series of shaking "ticks".
	# The first 3 ticks are always plain; each extra tick upgrades the glow colour,
	# so the player sees the rarity climb before the reveal.
	var ticks := 3 + rarity
	var tw := create_tween()
	tw.tween_property(self, "box_scale", Vector2(1.2, 0.78), 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "box_scale", Vector2(0.9, 1.12), 0.1)
	tw.tween_property(self, "box_scale", Vector2.ONE, 0.1)
	for i in ticks:
		tw.tween_callback(_tick.bind(i))
		tw.tween_interval(max(0.42 - i * 0.04, 0.24))
	tw.tween_interval(0.05)  # tiny pause before the pop
	tw.tween_callback(_burst)


func _tick(i: int) -> void:
	var tier: int = clampi(i - 2, 0, rarity)
	glow_color = RARITIES[tier]["color"]
	shake_amt = 2.0 + i * 2.5
	trauma = min(trauma + 0.15 + tier * 0.05, 1.0)

	box_scale = Vector2(1.12, 0.9)
	var tw := create_tween().set_parallel()
	tw.tween_property(self, "box_scale", Vector2.ONE, 0.15).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "glow_amt", 0.6 + 0.15 * i, 0.12)

	_play(snd_tick, 1.0 + i * 0.15)
	if i >= 3:
		_play(snd_upgrade, 0.9 + tier * 0.15)


func _burst() -> void:
	var r: Dictionary = RARITIES[rarity]
	var col: Color = r["color"]
	state = State.REVEALED
	reveal_time = 0.0
	shake_amt = 0.0
	shake_offset = Vector2.ZERO
	trauma = 0.5 + rarity * 0.17

	counts[rarity] += 1
	var is_new := not unique.has(item["name"])
	unique[item["name"]] = true
	item_collected.emit(item, rarity, is_new)

	# Flash
	flash.color = Color(col.lightened(0.6), 0.55 + rarity * 0.13)
	create_tween().tween_property(flash, "color:a", 0.0, 0.35 + rarity * 0.15)

	# Particles
	var grad := Gradient.new()
	grad.set_color(0, col.lightened(0.3))
	grad.set_color(1, Color(col, 0.0))
	particles.color_ramp = grad
	particles.amount = [40, 70, 120, 200][rarity]
	particles.restart()
	particles.emitting = true

	# Lid flies off, box squashes and vanishes
	var tw := create_tween().set_parallel()
	tw.tween_property(self, "lid_offset", Vector2(randf_range(-250, 250), -900), 0.7).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "lid_rot", randf_range(-7, 7), 0.7)
	tw.tween_property(self, "box_scale", Vector2(1.35, 0.55), 0.12)
	tw.tween_property(self, "box_alpha", 0.0, 0.25).set_delay(0.08)
	tw.tween_property(self, "glow_amt", 0.0, 0.3)
	tw.tween_property(self, "rays_alpha", 1.0, 0.3)

	# Item pops out
	item_pos = Vector2(0, -40)
	item_scale = 0.0
	tw.tween_property(self, "item_scale", 1.0, 0.9).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)

	# Text
	rarity_label.text = String(r["name"]).to_upper()
	rarity_label.add_theme_color_override("font_color", col)
	name_label.text = item["name"]
	rarity_label.scale = Vector2(1.8, 1.8)
	tw.tween_property(rarity_label, "modulate:a", 1.0, 0.15).set_delay(0.15)
	tw.tween_property(rarity_label, "scale", Vector2.ONE, 0.35).set_delay(0.15).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(name_label, "modulate:a", 1.0, 0.25).set_delay(0.35)
	hint_label.text = "Click to collect  (hold Space to auto-roll)"

	# Sound: boom + a chime arpeggio that gets longer with rarity
	_play(snd_burst, 1.0 - rarity * 0.05)
	var notes := [1.0, 1.26, 1.5, 2.0, 2.52]
	for n in 1 + rarity:
		_play(snd_chime, notes[n], 0.05 + n * 0.09)


func _collect() -> void:
	state = State.RESETTING
	var center := c + Vector2(0, -20)
	var target := Vector2(c.x, 100) - center

	var tw := create_tween().set_parallel()
	tw.tween_property(self, "item_pos", target, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tw.tween_property(self, "item_scale", 0.15, 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(self, "rays_alpha", 0.0, 0.2)
	tw.tween_property(rarity_label, "modulate:a", 0.0, 0.15)
	tw.tween_property(name_label, "modulate:a", 0.0, 0.15)
	tw.chain().tween_callback(_on_collected)


func _on_collected() -> void:
	item_scale = 0.0
	_update_counter()
	_play(snd_collect, 1.0 + rarity * 0.1)
	counter_label.scale = Vector2(1.25, 1.25)
	create_tween().tween_property(counter_label, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	if boxes > 0:
		_drop_box()
	else:
		state = State.EMPTY
		box_alpha = 0.0
		hint_label.text = EMPTY_HINT


func _drop_box() -> void:
	state = State.RESETTING
	box_alpha = 1.0
	box_scale = Vector2.ONE
	lid_offset = Vector2.ZERO
	lid_rot = 0.0
	box_pos = Vector2(0, -600)
	var tw := create_tween()
	tw.tween_property(self, "box_pos", Vector2.ZERO, 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(_on_land)
	tw.tween_property(self, "box_scale", Vector2(1.25, 0.75), 0.06)
	tw.tween_property(self, "box_scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	tw.tween_callback(_on_ready_to_roll)


func _on_ready_to_roll() -> void:
	state = State.IDLE
	hint_label.text = "Click or press Space to open  (%d left)" % boxes


## Called by the game when a box is bought.
func add_box() -> void:
	boxes += 1
	if state == State.EMPTY:
		_drop_box()
	elif state == State.IDLE:
		hint_label.text = "Click or press Space to open  (%d left)" % boxes


func set_active(on: bool) -> void:
	visible = on
	flash_layer.visible = on
	camera.enabled = on
	process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED


func is_busy() -> bool:
	return state == State.OPENING or state == State.RESETTING


func _on_land() -> void:
	trauma = 0.35
	_play(snd_thump)


func _update_counter() -> void:
	var rolls := 0
	for n in counts:
		rolls += n
	counter_label.text = "Opened %d  |  C %d  R %d  E %d  L %d  |  Collection %d/%d" % [
		rolls, counts[0], counts[1], counts[2], counts[3], unique.size(), total_items]


# ---------------------------------------------------------------- drawing

func _draw() -> void:
	var center := c + Vector2(0, -20)

	# Light rays behind the item
	if rays_alpha > 0.01:
		var rc: Color = RARITIES[rarity]["color"]
		var origin := center + item_pos
		for i in 12:
			var a := rays_rot + i * TAU / 12.0
			var p1 := origin + Vector2.from_angle(a - 0.1) * 900.0
			var p2 := origin + Vector2.from_angle(a + 0.1) * 900.0
			draw_colored_polygon(PackedVector2Array([origin, p1, p2]), Color(rc, rays_alpha * (0.12 + rarity * 0.05)))
		draw_circle(origin, 110.0, Color(rc, rays_alpha * 0.15))

	# Glow behind the box
	if glow_amt > 0.01:
		for k in 4:
			draw_circle(center + box_pos, (110.0 + k * 35.0) * glow_amt, Color(glow_color, 0.1))

	# Box (pivot at its bottom so squash looks grounded)
	if box_alpha > 0.01:
		var base := center + box_pos + shake_offset + Vector2(0, 80)
		draw_set_transform(base, box_rot, box_scale)
		draw_rect(Rect2(-80, -120, 160, 120), Color(BOX_BODY, box_alpha))
		draw_rect(Rect2(-80, -22, 160, 22), Color(BOX_DARK, box_alpha))
		draw_rect(Rect2(-12, -120, 24, 120), Color(RIBBON, box_alpha))

		var lid_center := base + Vector2(0, -137 * box_scale.y).rotated(box_rot) + lid_offset
		draw_set_transform(lid_center, box_rot + lid_rot, box_scale)
		draw_rect(Rect2(-92, -17, 184, 34), Color(BOX_DARK.lightened(0.15), box_alpha))
		draw_rect(Rect2(-12, -17, 24, 34), Color(RIBBON, box_alpha))
		draw_circle(Vector2(-16, -26), 13, Color(RIBBON, box_alpha))
		draw_circle(Vector2(16, -26), 13, Color(RIBBON, box_alpha))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# Item
	if item_scale > 0.01 and not item.is_empty():
		var ip := center + item_pos + Vector2(0, sin(t * 2.5) * 6.0)
		draw_set_transform(ip, sin(t * 1.3) * 0.08, Vector2.ONE * item_scale)
		var shape: int = item["shape"]
		var col: Color = item["color"]
		draw_colored_polygon(_shape_points(shape, 78.0), col.darkened(0.6))
		draw_colored_polygon(_shape_points(shape, 68.0), col)
		draw_circle(Vector2(-20, -22), 10.0, Color(1, 1, 1, 0.55))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _shape_points(kind: int, r: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	match kind:
		0:
			for i in 28:
				pts.append(Vector2.from_angle(i * TAU / 28.0) * r)
		1:
			for i in 4:
				pts.append(Vector2.from_angle(-PI / 2 + i * PI / 2) * r * 1.15)
		2:
			for i in 6:
				pts.append(Vector2.from_angle(-PI / 2 + i * TAU / 6.0) * r)
		3:
			for i in 10:
				var rr: float = r * 1.15 if i % 2 == 0 else r * 0.5
				pts.append(Vector2.from_angle(-PI / 2 + i * TAU / 10.0) * rr)
	return pts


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


## Builds a tiny synth sound: a pitch sweep from f0 to f1 with optional noise.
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
