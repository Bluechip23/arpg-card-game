class_name ItemSilhouette
extends Control

## Draws a faint, shadowed silhouette representing an equipment slot type.
## No per-item art is used — every item of a given type shares the same shadow
## shape (a ring for rings, a boot for boots, etc.).

var item_type: int = 0
var weapon_subtype: int = -1  # ItemData.WeaponSubtype when a weapon is equipped; -1 = none/empty slot
var tint: Color = Color(0.34, 0.34, 0.44, 0.55)
var _faint := true

## Slot icons cut from the purchased icon packs (tools/build_craftpix_props.py,
## assets/textures/craftpix/ui/). Keys: ItemType index, or "w<subtype>" for
## an equipped weapon's ItemData.WeaponSubtype. An empty hand slot shows the
## any-weapon composite: four of the designer's icons in a 2x2 (COMPOSITE).
const ICON_DIR := "res://assets/textures/craftpix/ui/"
## The designer's own icons (tools/cut_icon_boards.py, 64 texels): used
## where one exists for the slot, the pack's 32 px icon otherwise.
const DESIGNER_ICON_DIR := "res://assets/textures/ui_icons/"
const ICONS := {
	0: "slot_helm", 1: "slot_chest", 2: "slot_ring", 3: "slot_belt", 4: "slot_boots", 5: "slot_gauntlets", 7: "slot_quiver",
	"w0": "slot_sword", "w1": "slot_bow", "w2": "slot_shield", "w4": "slot_polearm", "w5": "slot_dagger",
	"w6": "slot_axe", "w7": "slot_hammer", "w8": "slot_wand", "w9": "slot_tome", "w10": "slot_staff",
}

## The empty hand slot's 2x2, reading order (designer, 2026-10-29): sword,
## wooden shield / arrow, wand.
const COMPOSITE := ["slot_sword", "shield_wooden", "slot_quiver", "slot_wand"]
var _composite: Array[TextureRect] = []

func setup(t: int, faint: bool = true, w_subtype: int = -1) -> void:
	item_type = t
	weapon_subtype = w_subtype
	tint = Color(0.34, 0.34, 0.44, 0.55) if faint else Color(0.55, 0.55, 0.68, 0.8)
	_faint = faint
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rebuild_icon()
	queue_redraw()


## Pack icon as a nearest-filtered TextureRect child, scaled by whole texels
## (a texture first loaded inside _draw renders blank until the next redraw,
## so the icon is a node, not a draw command). Ghosted for an empty slot.
var _icon_rect: TextureRect = null

func _rebuild_icon() -> void:
	if _icon_rect:
		_icon_rect.queue_free()
		_icon_rect = null
	for r in _composite:
		r.queue_free()
	_composite.clear()
	var icon := _icon()
	if icon == null:
		if item_type == 6:
			_build_composite()
		return
	_icon_rect = TextureRect.new()
	_icon_rect.texture = icon
	_icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_icon_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_icon_rect.modulate = Color(1, 1, 1, 0.42) if _faint else Color.WHITE
	add_child(_icon_rect)
	if not resized.is_connected(_layout_icon):
		resized.connect(_layout_icon)
	_layout_icon()

## The any-weapon composite: four quarter-size icons.
func _build_composite() -> void:
	for n in COMPOSITE:
		var path: String = DESIGNER_ICON_DIR + n + ".png"
		if not ResourceLoader.exists(path):
			continue
		var r := TextureRect.new()
		r.texture = load(path)
		r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		r.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		r.modulate = Color(1, 1, 1, 0.42) if _faint else Color.WHITE
		add_child(r)
		_composite.append(r)
	if not resized.is_connected(_layout_icon):
		resized.connect(_layout_icon)
	_layout_icon()

## Centre the icon at a whole multiple of its texels (32 for a pack icon,
## 64 for the designer's) that fits the slot; never below its own size.
func _layout_icon() -> void:
	if not _composite.is_empty():
		# Each quarter at a whole fraction of its 64 texels (32 in most slots).
		var half: float = min(size.x, size.y) * 0.5
		var q: float = maxf(16.0, floorf(half / 16.0) * 16.0)
		var origin := (size - Vector2(q, q) * 2.0) * 0.5
		for i in range(_composite.size()):
			_composite[i].size = Vector2(q, q)
			_composite[i].position = origin + Vector2((i % 2) * q, (i / 2) * q)
		return
	if _icon_rect == null:
		return
	var s: float = min(size.x, size.y)
	var unit: float = float(_icon_rect.texture.get_width()) if _icon_rect.texture else 32.0
	var px: float = maxf(unit, floorf(s / unit) * unit)
	if px > s and unit > 32.0:
		px = maxf(32.0, floorf(s / 32.0) * 32.0)   # a slot narrower than the icon: halve it, still whole texels
	_icon_rect.size = Vector2(px, px)
	_icon_rect.position = (size - Vector2(px, px)) * 0.5


## The pack icon for this slot, or null when only a drawn shape exists.
func _icon() -> Texture2D:
	return icon_for(item_type, weapon_subtype)

## The inventory's slot icon for an item type (and weapon subtype), or null
## when only a drawn shape exists. Shared with the slotted-card badge.
static func icon_for(item_type: int, weapon_subtype: int = -1) -> Texture2D:
	var key = item_type
	if item_type == 6 and weapon_subtype >= 0:
		key = "w%d" % weapon_subtype
	if not ICONS.has(key):
		return null
	var own: String = DESIGNER_ICON_DIR + ICONS[key] + ".png"
	if ResourceLoader.exists(own):
		return load(own)
	var path: String = ICON_DIR + ICONS[key] + ".png"
	return load(path) if ResourceLoader.exists(path) else null

func _draw() -> void:
	var s: float = min(size.x, size.y)
	var c: Vector2 = size * 0.5
	var u: float = s * 0.52  # half-extent of the silhouette box
	if _icon_rect or not _composite.is_empty():
		return  # the icon children draw this slot
	match item_type:
		0: _draw_helm(c, u)
		1: _draw_chest(c, u)
		2: _draw_ring(c, u)
		3: _draw_belt(c, u)
		4: _draw_boots(c, u)
		5: _draw_gauntlets(c, u)
		6: _draw_weapon_subtype(c, u)
		7: _draw_quiver(c, u)

func _draw_weapon_subtype(c: Vector2, u: float) -> void:
	## An equipped weapon shows ITS shape, not the generic any-weapon composite.
	## Values follow ItemData.WeaponSubtype (kept as ints to avoid a compile
	## dependency): SWORD, BOW, SHIELD, OTHER, POLEARM, DAGGER, AXE, HAMMER,
	## WAND, TOME, STAFF. An empty slot (-1) keeps the composite.
	match weapon_subtype:
		0: _mini_sword(c, u * 0.95)
		1: _mini_bow(c, u * 0.95)
		2: _mini_shield(c, u * 0.95)
		4: _draw_polearm(c, u)
		5: _draw_dagger(c, u)
		6: _draw_axe(c, u)
		7: _draw_hammer(c, u)
		8: _draw_wand(c, u)
		9: _mini_book(c, u * 0.95)
		10: _draw_staff(c, u)
		_: _draw_weapon(c, u)  # OTHER / unknown keep the composite

func _draw_polearm(c: Vector2, u: float) -> void:
	# Long diagonal shaft with a leaf-shaped spearhead at the top-right.
	var w := maxf(1.5, u * 0.12)
	draw_line(c + Vector2(-u * 0.85, u * 0.9), c + Vector2(u * 0.55, -u * 0.5), tint, w)
	var head := PackedVector2Array([
		c + Vector2(u * 0.5, -u * 0.44),
		c + Vector2(u * 0.55, -u * 0.95),
		c + Vector2(u * 0.92, -u * 0.6),
	])
	draw_colored_polygon(head, tint)
	# Cross-lug beneath the head.
	draw_line(c + Vector2(u * 0.28, -u * 0.16), c + Vector2(u * 0.62, -u * 0.34), tint, w * 0.8)

func _draw_dagger(c: Vector2, u: float) -> void:
	# Short vertical blade, wide guard, stubby grip with a pommel.
	var blade := PackedVector2Array([
		c + Vector2(-u * 0.16, u * 0.05),
		c + Vector2(u * 0.16, u * 0.05),
		c + Vector2(0, -u * 0.95),
	])
	draw_colored_polygon(blade, tint)
	draw_rect(Rect2(c + Vector2(-u * 0.45, u * 0.05), Vector2(u * 0.9, u * 0.16)), tint)
	draw_rect(Rect2(c + Vector2(-u * 0.1, u * 0.21), Vector2(u * 0.2, u * 0.5)), tint)
	draw_circle(c + Vector2(0, u * 0.82), u * 0.14, tint)

func _draw_axe(c: Vector2, u: float) -> void:
	# Diagonal haft with a crescent blade on the upper-left of the head.
	var w := maxf(1.5, u * 0.13)
	draw_line(c + Vector2(u * 0.6, u * 0.9), c + Vector2(-u * 0.35, -u * 0.65), tint, w)
	var blade := PackedVector2Array([
		c + Vector2(-u * 0.3, -u * 0.75),
		c + Vector2(-u * 0.95, -u * 0.55),
		c + Vector2(-u * 0.8, -u * 0.05),
		c + Vector2(-u * 0.18, -u * 0.38),
	])
	draw_colored_polygon(blade, tint)

func _draw_hammer(c: Vector2, u: float) -> void:
	# Vertical haft with a broad rectangular head across the top.
	draw_rect(Rect2(c + Vector2(-u * 0.09, -u * 0.5), Vector2(u * 0.18, u * 1.4)), tint)
	draw_rect(Rect2(c + Vector2(-u * 0.7, -u * 0.95), Vector2(u * 1.4, u * 0.55)), tint)

func _draw_wand(c: Vector2, u: float) -> void:
	# Short slender rod with a four-point spark at the tip.
	var w := maxf(1.5, u * 0.1)
	draw_line(c + Vector2(-u * 0.55, u * 0.7), c + Vector2(u * 0.3, -u * 0.35), tint, w)
	var tip := c + Vector2(u * 0.42, -u * 0.5)
	var spark := PackedVector2Array()
	for i in range(8):
		var a := TAU / 8.0 * i - PI / 2.0
		var r := u * 0.4 if i % 2 == 0 else u * 0.15
		spark.append(tip + Vector2(cos(a), sin(a)) * r)
	draw_colored_polygon(spark, tint)

func _draw_staff(c: Vector2, u: float) -> void:
	# Full-height vertical rod topped with an orb held by two prongs.
	draw_rect(Rect2(c + Vector2(-u * 0.08, -u * 0.45), Vector2(u * 0.16, u * 1.4)), tint)
	draw_arc(c + Vector2(0, -u * 0.62), u * 0.3, 0, TAU, 20, tint, maxf(1.5, u * 0.1))
	draw_circle(c + Vector2(0, -u * 0.62), u * 0.16, tint)

func _draw_helm(c: Vector2, u: float) -> void:
	# Dome + brow band
	var pts := PackedVector2Array()
	var steps := 18
	for i in range(steps + 1):
		var a: float = PI + PI * float(i) / float(steps)
		pts.append(c + Vector2(cos(a), sin(a)) * u * 0.9 + Vector2(0, u * 0.25))
	pts.append(c + Vector2(u * 0.9, u * 0.55))
	pts.append(c + Vector2(-u * 0.9, u * 0.55))
	draw_colored_polygon(pts, tint)
	draw_rect(Rect2(c + Vector2(-u * 0.95, u * 0.35), Vector2(u * 1.9, u * 0.32)), tint)

func _draw_chest(c: Vector2, u: float) -> void:
	# Cuirass: broad shoulders tapering to the waist
	var pts := PackedVector2Array([
		c + Vector2(-u * 0.95, -u * 0.75),
		c + Vector2(-u * 0.35, -u * 0.9),
		c + Vector2(u * 0.35, -u * 0.9),
		c + Vector2(u * 0.95, -u * 0.75),
		c + Vector2(u * 0.6, u * 0.9),
		c + Vector2(-u * 0.6, u * 0.9),
	])
	draw_colored_polygon(pts, tint)

func _draw_ring(c: Vector2, u: float) -> void:
	# Band (annulus) with a gem on top
	draw_circle(c + Vector2(0, u * 0.15), u * 0.78, tint)
	draw_circle(c + Vector2(0, u * 0.15), u * 0.44, Color(0, 0, 0, 0))
	# Punch the hole by redrawing centre in transparent — use blend by drawing bg-ish.
	# Godot has no true "erase"; approximate an annulus with an arc ring.
	draw_arc(c + Vector2(0, u * 0.15), u * 0.6, 0, TAU, 40, tint, u * 0.32)
	var gem := PackedVector2Array([
		c + Vector2(0, -u * 0.95),
		c + Vector2(u * 0.28, -u * 0.55),
		c + Vector2(0, -u * 0.2),
		c + Vector2(-u * 0.28, -u * 0.55),
	])
	draw_colored_polygon(gem, tint)

func _draw_belt(c: Vector2, u: float) -> void:
	draw_rect(Rect2(c + Vector2(-u * 0.98, -u * 0.28), Vector2(u * 1.96, u * 0.56)), tint)
	# Buckle
	draw_rect(Rect2(c + Vector2(-u * 0.26, -u * 0.42), Vector2(u * 0.52, u * 0.84)), tint)
	draw_rect(Rect2(c + Vector2(-u * 0.12, -u * 0.24), Vector2(u * 0.24, u * 0.48)), Color(0.1, 0.1, 0.13, 0.9))

func _draw_boots(c: Vector2, u: float) -> void:
	var pts := PackedVector2Array([
		c + Vector2(-u * 0.35, -u * 0.9),
		c + Vector2(u * 0.1, -u * 0.9),
		c + Vector2(u * 0.1, u * 0.3),
		c + Vector2(u * 0.9, u * 0.35),
		c + Vector2(u * 0.9, u * 0.85),
		c + Vector2(-u * 0.35, u * 0.85),
	])
	draw_colored_polygon(pts, tint)

func _draw_gauntlets(c: Vector2, u: float) -> void:
	# Palm block + thumb
	draw_rect(Rect2(c + Vector2(-u * 0.5, -u * 0.55), Vector2(u * 1.0, u * 1.35)), tint)
	var thumb := PackedVector2Array([
		c + Vector2(-u * 0.5, -u * 0.15),
		c + Vector2(-u * 0.95, -u * 0.35),
		c + Vector2(-u * 0.8, u * 0.1),
		c + Vector2(-u * 0.5, u * 0.2),
	])
	draw_colored_polygon(thumb, tint)
	# Finger gaps
	for i in range(3):
		var x: float = -u * 0.3 + i * u * 0.32
		draw_rect(Rect2(c + Vector2(x - u * 0.04, -u * 0.55), Vector2(u * 0.08, u * 0.3)), Color(0.1, 0.1, 0.13, 0.9))

func _draw_weapon(c: Vector2, u: float) -> void:
	# A hand slot takes any weapon: sword (top-left), shield (top-right),
	# bow & arrow (bottom-left), and a spell book (bottom-right).
	var q: float = u * 0.5   # quadrant offset from centre
	var r: float = u * 0.42  # mini-icon half-extent
	_mini_sword(c + Vector2(-q, -q), r)
	_mini_shield(c + Vector2(q, -q), r)
	_mini_bow(c + Vector2(-q, q), r)
	_mini_book(c + Vector2(q, q), r)

func _mini_sword(p: Vector2, r: float) -> void:
	var blade := PackedVector2Array([
		p + Vector2(-r * 0.7, r * 0.7), p + Vector2(-r * 0.4, r * 0.4),
		p + Vector2(r * 0.85, -r * 0.75), p + Vector2(r * 0.95, -r * 0.35),
	])
	draw_colored_polygon(blade, tint)
	# Cross-guard + short grip toward the lower-left.
	draw_line(p + Vector2(-r * 0.85, r * 0.25), p + Vector2(-r * 0.2, r * 0.9), tint, maxf(1.5, r * 0.2))
	draw_line(p + Vector2(-r * 0.55, r * 0.55), p + Vector2(-r * 0.95, r * 0.95), tint, maxf(1.5, r * 0.22))

func _mini_shield(p: Vector2, r: float) -> void:
	var pts := PackedVector2Array([
		p + Vector2(-r * 0.8, -r * 0.8), p + Vector2(r * 0.8, -r * 0.8),
		p + Vector2(r * 0.8, r * 0.2), p + Vector2(0, r),
		p + Vector2(-r * 0.8, r * 0.2),
	])
	draw_colored_polygon(pts, tint)

func _mini_bow(p: Vector2, r: float) -> void:
	# Curved bow (right-opening arc) + a nocked arrow.
	draw_arc(p + Vector2(-r * 0.2, 0), r * 0.95, -PI * 0.55, PI * 0.55, 18, tint, maxf(1.5, r * 0.2))
	draw_line(p + Vector2(-r * 0.9, -r * 0.8), p + Vector2(-r * 0.9, r * 0.8), tint, maxf(1.0, r * 0.12))  # string
	draw_line(p + Vector2(-r * 0.9, 0), p + Vector2(r * 0.9, 0), tint, maxf(1.0, r * 0.14))  # shaft
	var head := PackedVector2Array([
		p + Vector2(r * 0.9, 0), p + Vector2(r * 0.55, -r * 0.28), p + Vector2(r * 0.55, r * 0.28),
	])
	draw_colored_polygon(head, tint)

func _mini_book(p: Vector2, r: float) -> void:
	# Closed spell book: cover, a spine down the left, page edges on the right,
	# and a small clasp crossing the fore-edge.
	draw_rect(Rect2(p + Vector2(-r * 0.78, -r * 0.7), Vector2(r * 1.56, r * 1.4)), tint)
	# Spine along the left edge, darker so it reads as a book.
	draw_rect(Rect2(p + Vector2(-r * 0.78, -r * 0.7), Vector2(r * 0.22, r * 1.4)), Color(0.1, 0.1, 0.13, 0.9))
	# Page edges: a thin dark inset just inside the right (fore) edge.
	draw_rect(Rect2(p + Vector2(r * 0.48, -r * 0.52), Vector2(r * 0.12, r * 1.04)), Color(0.1, 0.1, 0.13, 0.9))
	# Clasp: a short band poking off the fore-edge, centred vertically.
	draw_rect(Rect2(p + Vector2(r * 0.6, -r * 0.14), Vector2(r * 0.32, r * 0.28)), tint)

func _draw_quiver(c: Vector2, u: float) -> void:
	draw_rect(Rect2(c + Vector2(-u * 0.4, -u * 0.35), Vector2(u * 0.8, u * 1.2)), tint)
	# Arrow shafts poking out
	for i in range(3):
		var x: float = -u * 0.28 + i * u * 0.28
		draw_line(c + Vector2(x, -u * 0.35), c + Vector2(x, -u * 0.95), tint, u * 0.06)
		var head := PackedVector2Array([
			c + Vector2(x, -u * 0.98),
			c + Vector2(x - u * 0.1, -u * 0.78),
			c + Vector2(x + u * 0.1, -u * 0.78),
		])
		draw_colored_polygon(head, tint)
