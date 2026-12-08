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
const COMMAND_BYTES := 22


static func encode(batch: Array) -> PackedByteArray:
	var data := PackedByteArray()
	data.resize(batch.size() * COMMAND_BYTES)
	for i in batch.size():
		var row: Array = batch[i]
		var at := i * COMMAND_BYTES
		var direction: Vector2 = row[1]
		data.encode_u32(at, row[0])
		data.encode_float(at + 4, direction.x)
		data.encode_float(at + 8, direction.y)
		data.encode_float(at + 12, row[2])
		data.encode_float(at + 16, row[3])
		data[at + 20] = row[4]
		data[at + 21] = row[5]
	return data


static func decode_command(data: PackedByteArray, at: int) -> Array:
	return validate([data.decode_u32(at), Vector2(data.decode_float(at + 4), data.decode_float(at + 8)),
		data.decode_float(at + 12), data.decode_float(at + 16), data[at + 20], data[at + 21]])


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
