extends RefCounted
## BetterChat 语音编解码：8 kHz 单声道 IMA ADPCM（4 bit）+ 线性流式重采样。
## 目标：低 CPU、低码率，保证游戏不卡顿。不依赖任何第三方库。

const SAMPLE_RATE := 8000
const FRAME_MS := 20
const FRAMES_PER_PACKET := 2
const SAMPLES_PER_PACKET := SAMPLE_RATE * FRAME_MS * FRAMES_PER_PACKET / 1000
const HEADER_BYTES := 3
const PAYLOAD_BYTES := HEADER_BYTES + SAMPLES_PER_PACKET / 2

const INDEX_TABLE := [-1, -1, -1, -1, 2, 4, 6, 8]
const STEP_TABLE := [
	7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31,
	34, 37, 41, 45, 50, 55, 60, 66, 73, 80, 88, 97, 107, 118, 130, 143,
	157, 173, 190, 209, 230, 253, 279, 307, 337, 371, 408, 449, 494, 544, 598, 658,
	724, 796, 876, 963, 1060, 1166, 1282, 1411, 1552, 1707, 1878, 2066, 2272, 2499, 2749, 3024,
	3327, 3660, 4026, 4428, 4871, 5358, 5894, 6484, 7132, 7845, 8630, 9493, 10442, 11487, 12635, 13899,
	15289, 16818, 18500, 20350, 22385, 24623, 27086, 29794, 32767,
]

var _enc_pred := 0
var _enc_index := 0
var _enc_need_init := true
var _rs_in := PackedFloat32Array()
var _rs_pos := 0.0


func reset_encoder() -> void:
	_enc_pred = 0
	_enc_index = 0
	_enc_need_init = true


func reset_resampler() -> void:
	_rs_in = PackedFloat32Array()
	_rs_pos = 0.0


func reset_all() -> void:
	reset_encoder()
	reset_resampler()


## 把 AudioEffectCapture 的立体声帧（设备采样率）降混为单声道并重采样到 8 kHz。
## 返回本批次的 8 kHz float 采样（范围约 -1..1）。
func append_capture(frames: PackedVector2Array, in_rate: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	if frames.is_empty():
		return out
	if in_rate <= 0.0:
		in_rate = 48000.0
	var step: float = in_rate / float(SAMPLE_RATE)
	var n: int = frames.size()
	var mono := PackedFloat32Array()
	mono.resize(n)
	for i in n:
		var v: Vector2 = frames[i]
		mono[i] = (v.x + v.y) * 0.5
	_rs_in.append_array(mono)
	var total: int = _rs_in.size()
	while _rs_pos + 1.0 < float(total):
		var i0: int = int(floor(_rs_pos))
		var frac: float = _rs_pos - float(i0)
		out.append(lerpf(_rs_in[i0], _rs_in[i0 + 1], frac))
		_rs_pos += step
	var drop: int = int(floor(_rs_pos))
	if drop > 0:
		if drop >= total:
			var last: float = _rs_in[total - 1]
			_rs_in = PackedFloat32Array([last])
			_rs_pos = 0.0
		else:
			_rs_in = _rs_in.slice(drop)
			_rs_pos -= float(drop)
	return out


## 把 float 采样（-1..1）压成 int16 数组。
func floats_to_pcm16(samples: PackedFloat32Array) -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(samples.size())
	for i in samples.size():
		out[i] = clampi(int(round(samples[i] * 32767.0)), -32768, 32767)
	return out


## 编码一个包：3 字节头（初始预测值 int16 低/高、步长索引）+ 4bit 采样。
## 编码器状态跨包延续，包头记录起始状态；丢包后下一个包可无缝重新同步。
func encode_packet(pcm: PackedInt32Array) -> PackedByteArray:
	var count: int = SAMPLES_PER_PACKET
	if _enc_need_init:
		_enc_need_init = false
		_enc_pred = clampi(int(pcm[0]) if pcm.size() > 0 else 0, -32768, 32767)
		_enc_index = 40
	var out := PackedByteArray()
	out.resize(PAYLOAD_BYTES)
	out[0] = _enc_pred & 0xFF
	out[1] = (_enc_pred >> 8) & 0xFF
	out[2] = _enc_index & 0xFF
	var pred: int = _enc_pred
	var index: int = _enc_index
	var byte_pos: int = HEADER_BYTES
	var half: int = 0
	for i in count:
		var sample: int = pcm[i] if i < pcm.size() else 0
		var step: int = STEP_TABLE[index]
		var diff: int = sample - pred
		var code: int = 0
		if diff < 0:
			code = 8
			diff = -diff
		var vpdiff: int = step >> 3
		if diff >= step:
			code |= 4
			diff -= step
			vpdiff += step
		step >>= 1
		if diff >= step:
			code |= 2
			diff -= step
			vpdiff += step
		step >>= 1
		if diff >= step:
			code |= 1
			vpdiff += step
		if code & 8:
			pred -= vpdiff
		else:
			pred += vpdiff
		if pred > 32767:
			pred = 32767
		elif pred < -32768:
			pred = -32768
		index += INDEX_TABLE[code & 7]
		if index < 0:
			index = 0
		elif index > 88:
			index = 88
		if (i & 1) == 0:
			out[byte_pos] = (code & 0x0F) << 4
		else:
			out[byte_pos] = (out[byte_pos] & 0xF0) | (code & 0x0F)
			byte_pos += 1
	_enc_pred = pred
	_enc_index = index
	return out


## 解码一个包为 8 kHz float 采样（-1..1）；非法包返回空。
func decode_packet(data: PackedByteArray) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	if not (data is PackedByteArray) or data.size() != PAYLOAD_BYTES:
		return out
	var pred: int = int(data[0]) | (int(data[1]) << 8)
	if pred >= 32768:
		pred -= 65536
	var index: int = int(data[2])
	if index < 0 or index > 88:
		return out
	out.resize(SAMPLES_PER_PACKET)
	var byte_pos: int = HEADER_BYTES
	var cur_byte: int = 0
	var code: int = 0
	for i in SAMPLES_PER_PACKET:
		if (i & 1) == 0:
			cur_byte = data[byte_pos]
			byte_pos += 1
			code = (cur_byte >> 4) & 0x0F
		else:
			code = cur_byte & 0x0F
		var step: int = STEP_TABLE[index]
		var diff: int = step >> 3
		if code & 4:
			diff += step
		if code & 2:
			diff += step >> 1
		if code & 1:
			diff += step >> 2
		if code & 8:
			pred -= diff
		else:
			pred += diff
		if pred > 32767:
			pred = 32767
		elif pred < -32768:
			pred = -32768
		index += INDEX_TABLE[code & 7]
		if index < 0:
			index = 0
		elif index > 88:
			index = 88
		out[i] = float(pred) / 32768.0
	return out

