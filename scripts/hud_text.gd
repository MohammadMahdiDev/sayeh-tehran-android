class_name HudText
extends Control
## B1: the small HUD numbers (race timer, top-bar coins, level and reputation, game clock) drawn by one
## control: every outline first, then every fill. A Label with an outline draws its outline glyphs and its
## fill glyphs from two different glyph textures, so five such labels in a row cost up to ten canvas draw
## calls (the texture changes between every pair); here they cost two. The Labels stay in the tree as the
## data and layout (the game and the smoke keep writing their text and visibility), but their
## visibility_layer is outside the viewport's canvas_cull_mask, so the renderer skips them.

const HIDDEN_LAYER := 1 << 19
const SIZE := 20
const OUTLINE := 6
const OUTLINE_COL := Color(0, 0, 0, 0.8)

var labels: Array[Label] = []
## Review stage 2d: the objective and message lines and the stats line, drawn here too with their own
## theme font, size and outline (multi-line, wrapped to the Label's width). Items are drawn grouped by
## glyph texture (font and size; outlines apart from fills), so each group costs one draw for its
## outlines and one for its fills however many lines it has.
var rich: Array[Label] = []
var font: Font
var _sig := ""
var drawn := 0   # texts drawn last time (smoke)

func setup(f: Font, ls: Array[Label]) -> void:
	font = f
	labels = ls
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for l in labels:
		l.visibility_layer = HIDDEN_LAYER

func add_rich(ls: Array[Label]) -> void:
	for l in ls:
		rich.append(l)
		l.visibility_layer = HIDDEN_LAYER

func _ready() -> void:
	get_viewport().canvas_cull_mask &= ~HIDDEN_LAYER

## Called by TouchUI every frame; redraws only when a text, its place or its visibility changed.
func refresh() -> void:
	var s := ""
	for l in labels + rich:
		if l.is_visible_in_tree() and l.text != "":
			s += "%s|%s|%s|%.2f;" % [l.text, l.global_position, l.size, l.modulate.a]
	if s != _sig:
		_sig = s
		queue_redraw()

func _items() -> Array:
	var out := []
	var asc := font.get_ascent(SIZE)
	var h := asc + font.get_descent(SIZE)
	for l in labels:
		if not (l.is_visible_in_tree() and l.text != ""):
			continue
		var r := l.get_global_rect()
		var y := r.position.y + asc
		if l.vertical_alignment == VERTICAL_ALIGNMENT_CENTER:
			y = r.position.y + (r.size.y - h) * 0.5 + asc
		var p := Vector2(r.position.x, y) - global_position
		out.append([p, l.text, l.horizontal_alignment, maxf(r.size.x, 1.0), font, SIZE, OUTLINE, OUTLINE_COL, false, 0, Color(1, 1, 1)])
	for l in rich:
		if not (l.is_visible_in_tree() and l.text != ""):
			continue
		var f: Font = l.get_theme_font("font")
		var fs: int = l.get_theme_font_size("font_size")
		var r := l.get_global_rect()
		var brk := TextServer.BREAK_MANDATORY
		if l.autowrap_mode != TextServer.AUTOWRAP_OFF:
			brk |= TextServer.BREAK_WORD_BOUND
		var p := Vector2(r.position.x, r.position.y + f.get_ascent(fs)) - global_position
		var al := l.modulate.a
		var oc: Color = l.get_theme_color("font_outline_color")
		oc.a *= al
		var fc: Color = l.get_theme_color("font_color")
		fc.a *= al
		out.append([p, l.text, l.horizontal_alignment, maxf(r.size.x, 1.0), f, fs,
			l.get_theme_constant("outline_size"), oc, true, brk, fc])
	# group by glyph texture so the renderer batches each group into one draw
	out.sort_custom(func(a, b):
		var ia: int = a[4].get_instance_id()
		var ib: int = b[4].get_instance_id()
		if ia != ib:
			return ia < ib
		if a[5] != b[5]:
			return a[5] < b[5]
		return a[6] < b[6])
	return out

func _text(it: Array, outline: bool) -> void:
	if it[8]:
		if outline:
			draw_multiline_string_outline(it[4], it[0], it[1], it[2], it[3], it[5], -1, it[6], it[7], it[9])
		else:
			draw_multiline_string(it[4], it[0], it[1], it[2], it[3], it[5], -1, it[10], it[9])
	elif outline:
		draw_string_outline(it[4], it[0], it[1], it[2], it[3], it[5], it[6], it[7])
	else:
		draw_string(it[4], it[0], it[1], it[2], it[3], it[5], it[10])

## glyph-texture groups among the shown texts (smoke and bench: about two draws per group)
func groups() -> int:
	var keys := {}
	for it in _items():
		keys["%d|%d" % [it[4].get_instance_id(), it[5]]] = true
	return keys.size()

func _draw() -> void:
	if font == null:
		return
	var items := _items()
	for it in items:
		if it[6] > 0:
			_text(it, true)
	for it in items:
		_text(it, false)
	drawn = items.size()
