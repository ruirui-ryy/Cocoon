extends RefCounted

const JUMP := 1
const SLIDE := 2
const FIRE := 4
const SCULPT := 8
const TETHER := 16
const HARDEN := 32
const DEMAG := 64
const HELD := SLIDE | FIRE | TETHER
const ALL := JUMP | HELD | SCULPT | HARDEN | DEMAG
const HISTORY := 6


static func validate(row: Variant) -> Array:
	if not row is Array or row.size() != 6:
		return []
	if (not row[0] is int or not row[1] is Vector2 or not row[2] is float or not row[3] is float
			or not row[4] is int or not row[5] is int):
		return []
	var direction: Vector2 = row[1]
	var yaw: float = row[2]
	var pitch: float = row[3]
	if not direction.is_finite() or not is_finite(yaw) or not is_finite(pitch) or row[0] <= 0:
		return []
	return [row[0], direction.clamp(-Vector2.ONE, Vector2.ONE).limit_length(),
		wrapf(yaw, -PI, PI), clampf(pitch, -1.48, 1.48), row[4] & ALL, clampi(row[5], 0, 2)]
