class_name AOEIndicator
extends Node3D

## The area a selected card will hit, drawn on the ground (designer's
## "Targeting overlay concepts", 2026-12-05): a translucent red field, a
## glowing orange edge with a band of runes inside it, gold-lit diamonds at
## its points, and on a line chevrons running toward the aim. Four shapes —
## line, circle, cone and ring (a circle with a safe centre). Drawn by one
## shader on a flat quad (OVERLAY_SHADER): no pack covers a targeting
## overlay, so it is bespoke, in the painted UI's red-and-gold.

var shape: String = "cone"  # "cone", "circle", "line", "ring"
var aoe_range: float = 2.0  # In world units (grid cells)
var inner_range: float = 0.0  # ring: the safe centre's radius
var cone_angle: float = 60.0  # degrees for cone
## A line's half width: the corridor its resolution reads (get_enemies_in_line, 0.8).
const LINE_HALF_WIDTH := 0.8

var _mesh_instance: MeshInstance3D
var _material: ShaderMaterial
var _quad := PlaneMesh.new()
var _built_key: Array = []  # what the current uniforms were set from (see _build_key)

## Stores the mouse world position (XZ plane), updated from main.gd
var mouse_world_pos: Vector3 = Vector3.ZERO

## A point-placed burst (Fireball, Poison Bomb…) wears a green dot on its
## centre tile: the card's target point, though it hits a whole area — what
## a "targets an empty tile" passive (Jeremy's Seance) reads (designer,
## 2026-11-08). Lines and cones from the hero have no centre and no dot.
const CENTER_DOT_COLOR := Color(0.2, 0.95, 0.3, 0.95)
const CENTER_DOT_RADIUS := 0.17   # tiles: a dot inside the centre tile
var _center_dot: MeshInstance3D

const SHAPE_IDS := {"circle": 0, "cone": 1, "line": 2, "ring": 3}

## The overlay. Distances are in world units (a tile is 1). `sd` is the
## shape's signed distance (inside < 0); the rune band runs just inside the
## edge, its runes laid along the nearest edge ((u, v): along it, into it).
const OVERLAY_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, shadows_disabled;

uniform int shape = 0;
uniform float radius = 2.0;
uniform float inner = 0.0;
uniform float half_angle = 0.5236;
uniform float half_width = 0.8;
uniform vec2 aim = vec2(0.0, -1.0);
uniform vec3 edge_col : source_color = vec3(1.0, 0.36, 0.1);
uniform vec3 fill_col : source_color = vec3(0.62, 0.03, 0.02);
uniform vec3 rune_col : source_color = vec3(1.0, 0.4, 0.12);
uniform vec3 gold_col : source_color = vec3(1.0, 0.82, 0.45);

const float BAND = 0.36;   // the rune band's depth inside the edge
const float CELL = 0.36;   // a rune's length along the edge
const float GLOW = 0.45;   // how far the glow reaches outside

varying vec2 lp;

void vertex() {
	lp = VERTEX.xz;
	// Lifted toward the camera for the depth test only: it clears a few
	// terrain steps (DungeonManager.ELEV_STEP 0.06) around where it is cast,
	// yet stays behind the figures, which stand SPRITE_LIFT (0.3) up.
	vec4 v = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	v.z += 0.25;
	POSITION = PROJECTION_MATRIX * v;
}

float hash(float n) { return fract(sin(n * 91.345 + 7.13) * 43758.5453); }

float seg(vec2 p, vec2 a, vec2 b) {
	vec2 pa = p - a, ba = b - a;
	float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
	return length(pa - ba * h);
}

// One rune in its cell ((0..1, 0..1)): three or four strokes picked by its id.
float rune(vec2 c, float id) {
	vec2 g = (c - 0.5) / 0.62 + 0.5;
	if (g.x < -0.1 || g.x > 1.1 || g.y < -0.1 || g.y > 1.1) { return 0.0; }
	float d = 9.0;
	float h1 = hash(id), h2 = hash(id + 1.7), h3 = hash(id + 3.1), h4 = hash(id + 5.9);
	d = min(d, seg(g, vec2(0.5, 0.05), vec2(0.5, 0.95)));                 // the stem
	if (h1 > 0.45) { d = min(d, seg(g, vec2(0.5, 0.25), vec2(0.15 + 0.7 * step(0.7, h1), 0.05))); }
	if (h2 > 0.4) { d = min(d, seg(g, vec2(0.5, 0.55), vec2(0.85, 0.3 + 0.4 * h3))); }
	if (h3 > 0.5) { d = min(d, seg(g, vec2(0.2, 0.75), vec2(0.8, 0.75))); }
	if (h4 > 0.6) { d = min(d, abs(length(g - vec2(0.5, 0.35)) - 0.18)); }
	if (h4 < 0.3) { d = min(d, seg(g, vec2(0.5, 0.95), vec2(0.15, 0.7))); }
	return 1.0 - smoothstep(0.05, 0.11, d);
}

float diamond(vec2 p, vec2 at, float r) {
	vec2 q = abs(p - at);
	return 1.0 - smoothstep(r - 0.03, r, q.x + q.y * 1.25);
}

void fragment() {
	vec2 p = lp;
	vec2 f = normalize(aim);
	vec2 r = vec2(-f.y, f.x);
	vec2 q = vec2(dot(p, r), dot(p, f));   // sideways, forward (cones and lines)
	float sd;
	vec2 uv = vec2(0.0);                    // along the edge, into it
	float gold = 0.0;
	float chev = 0.0;
	float inner_line = 0.0;
	float rl = length(p);
	float ang = atan(p.y, p.x);
	if (shape == 0 || shape == 3) {
		sd = rl - radius;
		float rb = max(0.5, radius - BAND * 0.5);
		float n = max(6.0, floor(6.2831853 * rb / CELL));
		uv = vec2((ang / 6.2831853 + 0.5) * n, -sd / BAND);
		for (int i = 0; i < 4; i++) {
			float a = float(i) * 1.5707963;
			gold = max(gold, diamond(p, vec2(cos(a), sin(a)) * radius, 0.16));
		}
		if (shape == 3) {
			float si = inner - rl;
			sd = max(sd, si);
			inner_line = 1.0 - smoothstep(0.02, 0.06, abs(rl - inner));
		}
	} else if (shape == 1) {
		// A pie: the arc, and two straight sides from the hero.
		vec2 cs = vec2(sin(half_angle), cos(half_angle));
		vec2 w = vec2(abs(q.x), q.y);
		float l = length(w) - radius;
		float m = length(w - cs * clamp(dot(w, cs), 0.0, radius));
		float side = sign(cs.y * w.x - cs.x * w.y);
		sd = max(l, m * side);
		float aa = atan(q.x, q.y);
		if (-l < m) {
			float rb = max(0.5, radius - BAND * 0.5);
			uv = vec2((aa + half_angle) * rb / CELL, -l / BAND);
		} else {
			uv = vec2(dot(w, cs) / CELL + 50.0 * step(0.0, q.x), m / BAND);
		}
		gold = max(diamond(q, vec2(0.0), 0.14),
			max(diamond(q, vec2(-cs.x, cs.y) * radius, 0.15), diamond(q, vec2(cs.x, cs.y) * radius, 0.15)));
	} else {
		// A corridor from the hero to the line's end.
		vec2 c = q - vec2(0.0, radius * 0.5);
		vec2 dd = abs(c) - vec2(half_width, radius * 0.5);
		sd = length(max(dd, 0.0)) + min(max(dd.x, dd.y), 0.0);
		uv = vec2(q.y / CELL + 50.0 * step(0.0, q.x), (half_width - abs(q.x)) / BAND);
		gold = max(diamond(q, vec2(0.0, radius), 0.17), 0.0);
		// Chevrons running toward the aim, in the corridor's middle.
		float y = fract((q.y - TIME * 0.9) / 1.3);
		float cv = abs(abs(q.x) * 0.9 + (y - 0.5) * 1.3 - 0.35);
		chev = (1.0 - smoothstep(0.04, 0.1, cv)) * step(abs(q.x), half_width - BAND - 0.08)
			* step(0.4, q.y) * step(q.y, radius - 0.4);
	}
	if (sd > GLOW) { discard; }
	float pulse = 0.88 + 0.12 * sin(TIME * 2.4);
	float edge = 1.0 - smoothstep(0.03, 0.08, abs(sd));
	float glow = exp(-abs(sd) * 7.0) * 0.75;
	float inner_rim = (1.0 - smoothstep(0.012, 0.035, abs(sd + BAND))) * step(BAND * 2.2, radius);
	float band = step(sd, 0.0) * step(-BAND, sd);
	float glyph = band * rune(vec2(fract(uv.x), clamp(uv.y, 0.0, 1.0)), floor(uv.x)) * step(BAND * 2.2, radius);
	float inside = step(sd, 0.0);
	float fill_a = inside * (0.32 + 0.22 * exp(sd * 2.0));   // deeper toward the edge
	vec3 col = fill_col * inside;
	float a = fill_a;
	col = mix(col, rune_col, glyph); a = max(a, glyph * 0.9);
	col = mix(col, edge_col * 0.9, inner_rim * 0.8); a = max(a, inner_rim * 0.55);
	col = mix(col, edge_col, glow); a = max(a, glow * pulse);
	col = mix(col, vec3(1.0, 0.62, 0.36), edge); a = max(a, edge * pulse);
	col = mix(col, edge_col, chev * 0.9); a = max(a, chev * 0.6);
	col = mix(col, edge_col, inner_line); a = max(a, inner_line * 0.9);
	col = mix(col, gold_col, gold); a = max(a, gold);
	ALBEDO = col;
	ALPHA = clamp(a, 0.0, 1.0);
}
"""

func _ready() -> void:
	_mesh_instance = MeshInstance3D.new()
	_mesh_instance.mesh = _quad
	# Depth-tested (not written): the figures standing in the area are drawn
	# over it, as in the concept, and it still lies over the floor.
	_mesh_instance.position = Vector3(0, 0.03, 0)
	_mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mesh_instance)
	var sh := Shader.new()
	sh.code = OVERLAY_SHADER
	_material = ShaderMaterial.new()
	_material.shader = sh
	_mesh_instance.material_override = _material
	_center_dot = MeshInstance3D.new()
	_center_dot.name = "CenterDot"
	var disc := CylinderMesh.new()
	disc.top_radius = CENTER_DOT_RADIUS
	disc.bottom_radius = CENTER_DOT_RADIUS
	disc.height = 0.01
	disc.radial_segments = 24
	disc.rings = 1
	_center_dot.mesh = disc
	_center_dot.position = Vector3(0, 0.04, 0)
	var dot_mat := StandardMaterial3D.new()
	dot_mat.albedo_color = CENTER_DOT_COLOR
	dot_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dot_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dot_mat.no_depth_test = true
	dot_mat.render_priority = 1   # over the area's shading
	_center_dot.material_override = dot_mat
	_center_dot.visible = false
	add_child(_center_dot)
	# Start hidden so the indicator doesn't flash at origin (0,0,0) / upper-left
	visible = false

## The aim direction on the XZ plane (cones and lines point at the mouse).
func _aim_dir() -> Vector3:
	var local_mouse = mouse_world_pos - global_position
	var dir = Vector3(local_mouse.x, 0, local_mouse.z).normalized()
	if dir.length() < 0.01:
		dir = Vector3(0, 0, -1)
	return dir

## Everything the overlay depends on. Circles and rings ignore the aim.
func _build_key() -> Array:
	if shape == "cone" or shape == "line":
		var dir := _aim_dir()
		return [shape, aoe_range, cone_angle, dir.x, dir.z]
	return [shape, aoe_range, inner_range]

## Sets the overlay's quad and uniforms only when their inputs changed.
func _rebuild_mesh() -> void:
	var key := _build_key()
	if key == _built_key or _material == null:
		return
	_built_key = key
	if not SHAPE_IDS.has(shape):
		# No shape (an AOE card resolved by its own rules): draw nothing.
		_mesh_instance.visible = false
		return
	_mesh_instance.visible = true
	var reach: float = aoe_range + 1.0   # room for the outer glow
	_quad.size = Vector2(reach, reach) * 2.0
	var dir := _aim_dir()
	_material.set_shader_parameter("shape", SHAPE_IDS[shape])
	_material.set_shader_parameter("radius", aoe_range)
	_material.set_shader_parameter("inner", clampf(inner_range, 0.0, aoe_range))
	_material.set_shader_parameter("half_angle", deg_to_rad(cone_angle / 2.0))
	_material.set_shader_parameter("half_width", LINE_HALF_WIDTH)
	_material.set_shader_parameter("aim", Vector2(dir.x, dir.z))

func update_indicator(new_shape: String, new_range: float, new_inner: float = 0.0) -> void:
	shape = new_shape
	aoe_range = new_range
	inner_range = new_inner
	_rebuild_mesh()

## Show the centre-tile dot (point-placed circles only).
func set_center_dot(on: bool) -> void:
	if _center_dot:
		_center_dot.visible = on

func has_center_dot() -> bool:
	return _center_dot != null and _center_dot.visible

func show_indicator() -> void:
	# Only show if position has been set (not at origin/upper-left)
	if global_position.length() < 0.01 and mouse_world_pos.length() < 0.01:
		return
	visible = true
	_rebuild_mesh()

func hide_indicator() -> void:
	visible = false

func _process(delta: float) -> void:
	if visible:
		_rebuild_mesh()
		_refresh_rng_tiles()

func set_mouse_world_position(pos: Vector3) -> void:
	mouse_world_pos = pos

# ============================================
# PER-ENEMY CHANCE TILES (green = hit, red = miss)
# ============================================

var _rng_card: Card = null
var _rng_enemies: Array = []
var _rng_tiles: Dictionary = {}  # enemy instance id -> MeshInstance3D

func update_enemy_rng_indicators(enemies: Array, card: Card) -> void:
	## While a chance AOE card is selected, tile each enemy inside the shape
	## green or red for its PRE-ROLLED outcome (card.get_rng_outcome), so the
	## preview always matches what resolves when the card is played.
	_rng_enemies = enemies
	_rng_card = card if (card != null and card.chance_effect_percent > 0.0) else null
	_refresh_rng_tiles()

func _refresh_rng_tiles() -> void:
	var wanted := {}
	if visible and _rng_card != null:
		for enemy in _rng_enemies:
			if is_instance_valid(enemy) and not enemy.is_dead and _is_enemy_in_aoe(enemy):
				wanted[enemy.get_instance_id()] = enemy
	for id in wanted:
		var tile: MeshInstance3D = _rng_tiles.get(id)
		if tile == null:
			tile = _make_rng_tile()
			_rng_tiles[id] = tile
		var enemy = wanted[id]
		tile.visible = true
		tile.global_position = Vector3(enemy.global_position.x, 0.03, enemy.global_position.z)
		var mat := tile.material_override as StandardMaterial3D
		mat.albedo_color = Color(0.15, 0.9, 0.25, 0.45) if _rng_card.get_rng_outcome(enemy) \
			else Color(0.95, 0.12, 0.1, 0.45)
	for id in _rng_tiles:
		if not wanted.has(id):
			_rng_tiles[id].visible = false

func _make_rng_tile() -> MeshInstance3D:
	var tile := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(0.9, 0.9)  # slightly inside a 1.0 grid cell
	tile.mesh = plane
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.no_depth_test = true
	tile.material_override = mat
	add_child(tile)  # inherits the indicator's visibility, so hide_indicator() hides tiles too
	return tile

func _is_enemy_in_aoe(enemy) -> bool:
	var diff = enemy.global_position - global_position
	var flat_diff = Vector3(diff.x, 0, diff.z)
	var distance = flat_diff.length()

	if distance > aoe_range:
		return false

	if shape == "cone":
		var local_mouse = mouse_world_pos - global_position
		var direction = Vector3(local_mouse.x, 0, local_mouse.z).normalized()
		var enemy_direction = flat_diff.normalized()
		if direction.length() < 0.01 or enemy_direction.length() < 0.01:
			return false
		var dot = direction.dot(enemy_direction)
		var angle_threshold = cos(deg_to_rad(cone_angle / 2.0))
		return dot >= angle_threshold

	if shape == "line":
		# Match the resolution corridor (get_enemies_in_line uses width 0.8):
		# inside the segment along the aim direction AND close enough sideways.
		var local_mouse = mouse_world_pos - global_position
		var dir = Vector3(local_mouse.x, 0, local_mouse.z).normalized()
		if dir.length() < 0.01:
			return false
		var along = flat_diff.dot(dir)
		if along < 0.0 or along > aoe_range:
			return false
		return (flat_diff - dir * along).length() <= LINE_HALF_WIDTH

	if shape == "ring":
		return distance >= inner_range  # the safe centre is spared

	return true  # Circle - just check range
