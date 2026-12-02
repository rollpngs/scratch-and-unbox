extends Node2D
## Owns the economy: scratch cards earn coins, coins buy boxes,
## new items raise the per-card bonus, duplicates sell for coins.

const ScratchCard = preload("res://scratch_card.gd")
const BoxOpener = preload("res://box_opener.gd")

const BOX_COST := 10
const BONUS_PER_RARITY := [1, 2, 4, 10]   # +coins per card for each NEW item
const DUPE_COINS := [2, 5, 15, 50]        # coins for a duplicate
var RARITY_COLORS = [Color("dfe6ee"), Color("4aa3ff"), Color("b65cff"), Color("ffc23a")]

var coins := 0
var shown_coins := 0.0
var bonus := 0
var in_box_mode := false

var scratch: ScratchCard
var opener: BoxOpener
var coin_label: Label
var bonus_label: Label
var toast: Label
var buy_btn: Button
var switch_btn: Button


func _ready() -> void:
	scratch = ScratchCard.new()
	add_child(scratch)
	scratch.card_finished.connect(_on_card_finished)

	opener = BoxOpener.new()
	add_child(opener)
	opener.item_collected.connect(_on_item_collected)

	var hud := CanvasLayer.new()
	hud.layer = 5
	add_child(hud)

	coin_label = _make_label(32, Color("ffd34d"))
	coin_label.position = Vector2(24, 12)
	hud.add_child(coin_label)

	bonus_label = _make_label(18, Color("cfc8e6"))
	bonus_label.position = Vector2(26, 56)
	hud.add_child(bonus_label)

	toast = _make_label(20, Color.WHITE)
	toast.position = Vector2(26, 86)
	toast.modulate.a = 0.0
	hud.add_child(toast)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 12)
	buy_btn = _make_button(_on_buy)
	switch_btn = _make_button(_on_switch)
	hbox.add_child(buy_btn)
	hbox.add_child(switch_btn)
	hud.add_child(hbox)
	hbox.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	hbox.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 16)

	_set_mode(false)


func _make_label(font_size: int, color: Color) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_constant_override("outline_size", 8)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	return l


func _make_button(callback: Callable) -> Button:
	var b := Button.new()
	b.add_theme_font_size_override("font_size", 20)
	b.custom_minimum_size = Vector2(170, 48)
	b.focus_mode = Control.FOCUS_NONE  # so Space doesn't press buttons
	b.pressed.connect(callback)
	return b


func _set_mode(box: bool) -> void:
	in_box_mode = box
	scratch.visible = not box
	scratch.process_mode = Node.PROCESS_MODE_DISABLED if box else Node.PROCESS_MODE_INHERIT
	opener.set_active(box)


func _on_buy() -> void:
	if coins < BOX_COST:
		return
	coins -= BOX_COST
	opener.add_box()
	if not in_box_mode:
		_set_mode(true)


func _on_switch() -> void:
	_set_mode(not in_box_mode)


func _on_card_finished(payout: int) -> void:
	coins += payout
	_pop(coin_label)


func _on_item_collected(item: Dictionary, rarity: int, is_new: bool) -> void:
	if is_new:
		var gain: int = BONUS_PER_RARITY[rarity]
		bonus += gain
		scratch.bonus = bonus
		_toast("NEW: %s!  +%d coins per card" % [item["name"], gain], RARITY_COLORS[rarity])
		_pop(bonus_label)
	else:
		var sell: int = DUPE_COINS[rarity]
		coins += sell
		_toast("Duplicate %s sold for %d coins" % [item["name"], sell], Color("cfc8e6"))
		_pop(coin_label)


func _process(delta: float) -> void:
	# Coin counter counts up/down instead of snapping
	shown_coins = move_toward(shown_coins, coins, maxf(4.0, absf(coins - shown_coins) * 6.0) * delta)
	coin_label.text = "%d coins" % roundi(shown_coins)
	bonus_label.text = "Item bonus: +%d per card" % bonus

	buy_btn.text = "Buy box (%d)" % BOX_COST
	buy_btn.disabled = coins < BOX_COST or opener.is_busy()
	switch_btn.disabled = opener.is_busy()
	switch_btn.text = "Scratch cards" if in_box_mode else "Boxes (%d)" % opener.boxes


func _pop(l: Label) -> void:
	l.pivot_offset = Vector2(0, l.size.y / 2.0)
	l.scale = Vector2(1.3, 1.3)
	create_tween().tween_property(l, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _toast(text: String, color: Color) -> void:
	toast.text = text
	toast.add_theme_color_override("font_color", color)
	toast.modulate.a = 1.0
	var tw := create_tween()
	tw.tween_interval(2.0)
	tw.tween_property(toast, "modulate:a", 0.0, 0.5)
