class_name SimRng
extends RefCounted
## 唯一合法随机源。包装 RandomNumberGenerator，种子可复现，状态可序列化。

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var seed_value: int = 0


func _init(p_seed: int = 0) -> void:
	set_seed(p_seed)


func set_seed(p_seed: int) -> void:
	seed_value = p_seed
	_rng.seed = p_seed
	_rng.state = _rng.state  # 确保状态从种子初始化


func roll_2d6() -> Array[int]:
	var d1: int = _rng.randi_range(1, 6)
	var d2: int = _rng.randi_range(1, 6)
	var out: Array[int] = [d1, d2]
	return out


func roll_d6() -> int:
	return _rng.randi_range(1, 6)


func randi_range(from: int, to: int) -> int:
	return _rng.randi_range(from, to)


func randf() -> float:
	return _rng.randf()


func randi() -> int:
	return _rng.randi()


## 50/50 等概率
func coin() -> bool:
	return _rng.randi_range(0, 1) == 1


## 从数组中等概率取一个（空数组返回 null）
func pick(arr: Array) -> Variant:
	if arr.is_empty():
		return null
	return arr[_rng.randi_range(0, arr.size() - 1)]


## 按权重取下标
func weighted_index(weights: Array) -> int:
	var total: float = 0.0
	for w: Variant in weights:
		total += float(w)
	if total <= 0.0:
		return -1
	var x: float = _rng.randf() * total
	for i: int in range(weights.size()):
		x -= float(weights[i])
		if x < 0.0:
			return i
	return weights.size() - 1


func shuffle(arr: Array) -> void:
	for i: int in range(arr.size() - 1, 0, -1):
		var j: int = _rng.randi_range(0, i)
		var tmp: Variant = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp


func get_state() -> int:
	return _rng.state


func set_state(s: int) -> void:
	_rng.state = s


## 64 位状态用字符串保存，避免 JSON 浮点丢精度
func to_dict() -> Dictionary:
	return {"seed": str(seed_value), "state": str(_rng.state)}


static func from_dict(d: Dictionary) -> SimRng:
	var r: SimRng = SimRng.new(int(str(d.get("seed", "0"))))
	r.set_state(int(str(d.get("state", str(r.get_state())))))
	return r


func duplicate_rng() -> SimRng:
	return SimRng.from_dict(to_dict())
