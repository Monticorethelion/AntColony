class_name CrowdMetric
extends RefCounted
## Automated crowd-quality check (dev aid). Launch any scene that has an AntColony with
## `-- --crowd-metric` and every 30 physics frames the colony is sampled for:
##   overlap  ground ants (same depth) whose BODIES (gaster/thorax/head circles, no personal space) interpenetrate
##            by more than 0.75 px
##   float    ground ants whose body centre is further than 4.5 px x size from any solid tile
##   still    ants that have not moved for > 3 s and are not working (sleepy colony)
##   close    ground pairs whose centres are < 10 px x size apart (legs tangle: reads as a clump)
##   heap     most GROUND ants whose centres lie within 9 px of one ant (a pile; climbers excluded)
## A summary line is printed every 300 frames: "CROWD f=.. ants=.. overlap=.. float=.. still=.. heap=..".
## `--crowd-verbose` also prints where each overlap / float happens.

var colony: AntColony
var frames := 0
var samples := 0
var sum_overlap := 0
var sum_float := 0
var sum_still := 0.0
var max_heap := 0
var sum_climb := 0
var sum_close := 0
var verbose := false

func _init(c: AntColony) -> void:
	colony = c
	verbose = OS.get_cmdline_user_args().has("--crowd-verbose")

func step() -> void:
	frames += 1
	if frames % 30 != 0:
		return
	var ants := colony.ants
	var n := ants.size()
	if n == 0:
		return
	samples += 1
	var ov := 0
	var fl := 0
	var still := 0
	var heap := 0
	for i in n:
		var a := ants[i]
		if a.height < 0.1:
			var g := _gap(a.position)
			if g > 4.5 * a.size:
				fl += 1
				if verbose:
					print("  FLOAT ", a.caste, " ", a.position.round(), " gap=", snappedf(g, 0.1), " moving=", a.moving, " push=", a.push.round(), " sep=", a.sep.round(), " dodge=", a.dodge.round())
		if a.height > 0.25:
			sum_climb += 1
		if not a.moving and a.work_t <= 0.0 and a.idle_t > 3.0 and a.caste != "queen":
			still += 1
			if verbose:
				print("  STILL ", a.caste, " ", a.role, " ", a.errand, " dwell=", snappedf(a.dwell, 0.1), " ", WorldData.pos_to_cell(a.position))
		var near := 0
		for j in n:
			if j == i:
				continue
			var b := ants[j]
			var d2 := a.position.distance_squared_to(b.position)
			if d2 < 81.0 and b.height < 0.25 and a.height < 0.25:
				near += 1
			if j > i and d2 < 400.0 and a.height < 0.25 and b.height < 0.25 and (a.far > 0.3) == (b.far > 0.3):
				if d2 < pow(10.0 * (a.size + b.size) * 0.5, 2.0):
					sum_close += 1
				var pen := _pen(a, b)
				if pen > 0.75:
					ov += 1
					if verbose:
						print("  OVERLAP ", a.caste, "/", b.caste, " at ", WorldData.pos_to_cell(a.position), " pen=", snappedf(pen, 0.1), " mv=", a.moving, b.moving, " cos=", snappedf(Vector2.from_angle(a.body_rot).dot(Vector2.from_angle(b.body_rot)), 0.1), " upd=", snappedf(a.up.dot(b.up), 0.1), " climb=", a.climb_t > 0.0, b.climb_t > 0.0, " far=", snappedf(a.far, 0.1), snappedf(b.far, 0.1))
		heap = maxi(heap, near + 1)
	sum_overlap += ov
	sum_float += fl
	sum_still += float(still) / n
	max_heap = maxi(max_heap, heap)
	if frames % 300 == 0:
		print("CROWD f=%d ants=%d overlap/sample=%.2f float/sample=%.2f still=%.0f%% heap_max=%d climb/sample=%.2f close/sample=%.2f (now: ov=%d fl=%d heap=%d)" % [
			frames, n, float(sum_overlap) / samples, float(sum_float) / samples, 100.0 * sum_still / samples, max_heap, float(sum_climb) / samples, float(sum_close) / samples, ov, fl, heap])

static func _circles(a: ColonyAnt) -> Array:
	var f := Vector2.from_angle(a.body_rot) * a.size
	var sh: Vector4 = AntCastes.SHAPE[a.caste_index]
	# side-view body (see AntColony._circles, without the personal-space margin)
	return [
		[a.position - f * (1.7 + 2.6 * sh.z), (2.1 * sh.z + 0.2) * a.size],
		[a.position + f * 0.3, 1.6 * a.size],
		[a.position + f * (2.4 + 1.25 * sh.x), (1.2 * sh.x + 0.3) * a.size],
	]

static func _pen(a: ColonyAnt, b: ColonyAnt) -> float:
	var best := 0.0
	for p in _circles(a):
		for q in _circles(b):
			var r: float = p[1] + q[1]
			var d: float = (p[0] as Vector2).distance_to(q[0])
			best = maxf(best, r - d)
	return best

## Distance (px) from p to the nearest solid tile.
static func _gap(p: Vector2) -> float:
	var w := Game.world
	var c := WorldData.pos_to_cell(p)
	var ts := float(Tiles.TILE_SIZE)
	var best := INF
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			var nc := c + Vector2i(dx, dy)
			if w.is_solid(nc):
				var r0 := Vector2(nc) * ts
				best = minf(best, p.clamp(r0, r0 + Vector2(ts, ts)).distance_to(p))
	return best
