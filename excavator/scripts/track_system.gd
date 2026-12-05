extends RefCounted
## Articulated crawler track for the MX-22.
## Keeps the CAD running gear (sprocket, idler, four road wheels), wraps a belt around
## them, and rests the rigid track outline on sampled terrain to find the chassis pose.

const HALF := 0.715 # Track centre line from the machine axis.
const SHOE := 0.022 # Belt centre line to the shoe ground face.
const END_Y := 0.270 # Sprocket (rear) and idler (front) axle height.
const END_Z := 0.926
const END_RADIUS := 0.244 # Belt centre radius around the sprocket and idler.
const WHEEL_Z: Array[float] = [-0.550, -0.185, 0.185, 0.550]
const WHEEL_Y := 0.156
const WHEEL_RADIUS := 0.107
const WHEEL_BELT := 0.130 # Belt centre radius around a road wheel.
const WHEEL_DROOP := 0.065 # Road wheels hang this far into a dip before the belt lifts off.
const SHOES := 52
# The front idler (and the sprocket in reverse) grips an edge up to this angle above
# its axle. Lugs and belt tension let a crawler claw onto a face a little above the hub.
const GRIP_ANGLE := deg_to_rad(120.0)
const CLIMB_HEIGHT := END_Y + (END_RADIUS + SHOE) * 0.5 # cos(120 deg) = -0.5
const MAX_PITCH := 0.70
const MAX_ROLL := 0.60
const SAMPLE_START := -1.52
const SAMPLE_STEP := 0.08
const SAMPLE_COUNT := 39
const CONTACT_LIFT := 0.008 # Keeps the shoe faces a hair above the sampled surface.

var outline := PackedVector2Array() # (z, y) of the rigid ground-contact outline, per side.
var front_z := 0.0
var rear_z := 0.0


func _init() -> void:
	var face := END_RADIUS + SHOE
	var steps := 6
	for i in range(steps + 1):
		var a := GRIP_ANGLE * float(i) / float(steps)
		outline.append(Vector2(-END_Z - face * sin(a), END_Y - face * cos(a)))
		outline.append(Vector2(END_Z + face * sin(a), END_Y - face * cos(a)))
	var bottom := END_Y - END_RADIUS - SHOE
	var count := 8
	for i in range(1, count):
		outline.append(Vector2(lerpf(-END_Z, END_Z, float(i) / float(count)), bottom))
	front_z = -END_Z - face * sin(GRIP_ANGLE)
	rear_z = -front_z


static func line_height(line: PackedFloat32Array, z: float) -> float:
	var f := (z - SAMPLE_START) / SAMPLE_STEP
	if f <= 0.0:
		return line[0]
	if f >= SAMPLE_COUNT - 1:
		return line[SAMPLE_COUNT - 1]
	var i := int(f)
	return lerpf(line[i], line[i + 1], f - i)


func side_lift(line: PackedFloat32Array, c: float, s: float) -> float:
	var lift := -INF
	var last := SAMPLE_COUNT - 1
	for p in outline:
		var f := (p.y * s + p.x * c - SAMPLE_START) / SAMPLE_STEP
		var h: float
		if f <= 0.0:
			h = line[0]
		elif f >= last:
			h = line[last]
		else:
			var i := int(f)
			h = line[i] + (line[i + 1] - line[i]) * (f - i)
		lift = maxf(lift, h - (p.y * c - p.x * s))
	# Terrain corners under the straight bottom run, so a sharp edge between outline
	# points still carries the belt instead of poking through it.
	var bottom := END_Y - END_RADIUS - SHOE
	for i in SAMPLE_COUNT:
		var z := SAMPLE_START + SAMPLE_STEP * i
		var y := line[i]
		if absf(c * z - s * y) <= END_Z:
			lift = maxf(lift, y + (s * z - bottom) / c)
	return lift


## Rests both track outlines on the sampled lines (heights relative to the origin).
## Starting from the current pitch, the chassis rolls downhill in centre-of-mass height
## to the nearest rest: it stays balanced on an edge until the centre of mass passes it.
## `extra` holds chassis-local support points with their surface height (relative to
## the origin, along the same heading), e.g. a bucket pressed onto a ledge.
func solve(lines: Array[PackedFloat32Array], com: Vector3, extra: Array = [], start := 0.0) -> Dictionary:
	var pitch := clampf(start, -MAX_PITCH, MAX_PITCH)
	var best := energy_at(lines, com, pitch, extra)
	for step: float in [0.04, 0.01, 0.0025]:
		var moved := true
		while moved:
			moved = false
			for direction: float in [-1.0, 1.0]:
				var candidate := pitch + direction * step
				if absf(candidate) > MAX_PITCH:
					continue
				var energy := energy_at(lines, com, candidate, extra)
				if energy < best - 0.000001:
					best = energy
					pitch = candidate
					moved = true
					break
	return pose_at(lines, com, pitch, extra)


func energy_at(lines: Array[PackedFloat32Array], com: Vector3, pitch: float, extra: Array) -> float:
	var c := cos(pitch)
	var s := sin(pitch)
	var left := side_lift(lines[0], c, s)
	var right := side_lift(lines[1], c, s)
	var limit := sin(MAX_ROLL)
	var sin_roll := clampf((right - left) / (2.0 * HALF), -limit, limit)
	var base := maxf((left + right) * 0.5, maxf(left + HALF * sin_roll, right - HALF * sin_roll))
	for support: Array in extra:
		var p: Vector3 = support[0]
		base = maxf(base, float(support[1]) - (p.y * c - p.z * s + p.x * sin_roll))
	return base + com.y * c - com.z * s + com.x * sin_roll


func pose_at(lines: Array[PackedFloat32Array], com: Vector3, pitch: float, extra: Array) -> Dictionary:
	var c := cos(pitch)
	var s := sin(pitch)
	var left := side_lift(lines[0], c, s)
	var right := side_lift(lines[1], c, s)
	var limit := sin(MAX_ROLL)
	var sin_roll := clampf((right - left) / (2.0 * HALF), -limit, limit)
	var base := maxf((left + right) * 0.5, maxf(left + HALF * sin_roll, right - HALF * sin_roll))
	for support: Array in extra:
		var p: Vector3 = support[0]
		base = maxf(base, float(support[1]) - (p.y * c - p.z * s + p.x * sin_roll))
	var energy := base + com.y * c - com.z * s + com.x * sin_roll
	return {"energy": energy, "y": base + CONTACT_LIFT, "pitch": pitch, "roll": asin(sin_roll)}


## True when a face ahead of the track (in travel direction) rises above what the
## idler or sprocket can claw onto in the given pose.
func wall_ahead(lines: Array[PackedFloat32Array], pose: Dictionary, direction: float, reach: float) -> bool:
	var basis := Basis.from_euler(Vector3(pose.pitch, 0.0, pose.roll)).inverse()
	var lead := front_z if direction > 0.0 else rear_z
	for side in 2:
		var x := -HALF if side == 0 else HALF
		for i in SAMPLE_COUNT:
			var z := SAMPLE_START + SAMPLE_STEP * i
			var local := basis * Vector3(x, lines[side][i] - pose.y, z)
			var ahead := (lead - local.z) if direction > 0.0 else (local.z - lead)
			if ahead >= -0.02 and ahead <= reach and local.y > CLIMB_HEIGHT:
				return true
	return false


## Downward hang of each road wheel into the ground below it, for the visual belt.
func wheel_droop(lines: Array[PackedFloat32Array], y: float, pitch: float, roll: float) -> PackedFloat32Array:
	var result := PackedFloat32Array()
	var basis := Basis.from_euler(Vector3(pitch, 0.0, roll))
	var bottom := END_Y - END_RADIUS - SHOE
	for side in 2:
		var x := -HALF if side == 0 else HALF
		for z0 in WHEEL_Z:
			var contact := basis * Vector3(x, bottom, z0)
			var gap := contact.y + y - line_height(lines[side], contact.z)
			result.append(clampf(gap / maxf(0.5, basis.y.y), 0.0, WHEEL_DROOP))
	return result


## Belt centre path around the wheels (z, y), starting on the top run at the sprocket
## and moving forward. Each road wheel lowered by its droop.
static func belt_path(droop: PackedFloat32Array, side: int) -> Dictionary:
	var circles: Array[Vector3] = [Vector3(END_Z, END_Y, END_RADIUS), Vector3(-END_Z, END_Y, END_RADIUS)]
	for k in WHEEL_Z.size():
		circles.append(Vector3(WHEEL_Z[k], WHEEL_Y - droop[side * WHEEL_Z.size() + k], WHEEL_BELT))
	var touching := true
	var pieces := []
	while touching:
		pieces = wrap_circles(circles)
		touching = false
		for k in range(2, circles.size()):
			if pieces[k].sweep > PI:
				circles.remove_at(k)
				touching = true
				break
	var length := 0.0
	for piece: Dictionary in pieces:
		length += piece.line + piece.sweep * piece.circle.z
	return {"pieces": pieces, "length": length}


static func wrap_circles(circles: Array[Vector3]) -> Array:
	var count := circles.size()
	var normals_out := []
	var normals_in := []
	normals_out.resize(count)
	normals_in.resize(count)
	for k in count:
		var a := circles[k]
		var b := circles[(k + 1) % count]
		var delta := Vector2(b.x - a.x, b.y - a.y)
		var d := delta.length()
		var u := delta / d
		var c := clampf((a.z - b.z) / d, -1.0, 1.0)
		var n := u * c + Vector2(u.y, -u.x) * sqrt(1.0 - c * c)
		normals_out[k] = n
		normals_in[(k + 1) % count] = n
	var pieces := []
	for k in count:
		var a := circles[k]
		var b := circles[(k + 1) % count]
		var n_in: Vector2 = normals_in[k]
		var n_out: Vector2 = normals_out[k]
		var start := atan2(n_in.y, n_in.x)
		var sweep := fposmod(atan2(n_out.y, n_out.x) - start, TAU)
		var from := Vector2(a.x, a.y) + n_out * a.z
		var to := Vector2(b.x, b.y) + n_out * b.z
		pieces.append({"circle": a, "start": start, "sweep": sweep, "from": from, "to": to,
			"line": from.distance_to(to)})
	return pieces


## Shoe poses spaced evenly along the belt, `offset` metres from the top-run start.
## Each entry is (z, y, angle about X that turns the shoe's +Y to the belt normal).
static func belt_shoes(path: Dictionary, offset: float, count: int) -> PackedVector3Array:
	var pieces: Array = path.pieces
	var total: float = path.length
	# Flatten to [line from sprocket..., arc of the next circle...] in travel order.
	var ends := PackedFloat32Array()
	var segments := []
	var run := 0.0
	for k in pieces.size():
		var piece: Dictionary = pieces[k]
		run += piece.line
		ends.append(run)
		segments.append(piece)
		var next: Dictionary = pieces[(k + 1) % pieces.size()]
		run += next.sweep * next.circle.z
		ends.append(run)
		segments.append(next)
	var result := PackedVector3Array()
	result.resize(count)
	var k := 0
	var previous := INF
	for i in count:
		var s := fposmod(offset + total * float(i) / float(count), total)
		if s < previous:
			k = 0
		previous = s
		while k < ends.size() - 1 and s > ends[k]:
			k += 1
		var piece: Dictionary = segments[k]
		var into := s - (ends[k - 1] if k > 0 else 0.0)
		if k % 2 == 0:
			var from: Vector2 = piece.from
			var to: Vector2 = piece.to
			var dir := (to - from) / maxf(piece.line, 0.00001)
			var at := from + dir * into
			result[i] = Vector3(at.x, at.y, atan2(dir.y, -dir.x))
		else:
			var circle: Vector3 = piece.circle
			var a: float = piece.start + into / circle.z
			result[i] = Vector3(circle.x + cos(a) * circle.z, circle.y + sin(a) * circle.z, atan2(cos(a), sin(a)))
	return result
