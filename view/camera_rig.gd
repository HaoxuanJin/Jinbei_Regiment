class_name CameraRig
extends Node3D
## 沙盘相机：右键拖动平移（短按<6px 触发取消）、滚轮缩放、Q/E 或中键拖动旋转、WASD 平移、trauma 震动。

signal short_right_click

var focus: Vector3 = Vector3.ZERO
var yaw: float = 0.0
var pitch: float = deg_to_rad(52.0)
var distance: float = 21.0
var bounds_min: Vector3 = Vector3(-12, 0, -9)
var bounds_max: Vector3 = Vector3(12, 0, 9)
var min_dist: float = 6.0
var max_dist: float = 34.0
var input_enabled: bool = true:
	set(v):
		input_enabled = v
		if not v:
			_rmb_down = false
			_drag_pan = false
			_drag_rot = false
var auto_orbit: float = 0.0

var _t_focus: Vector3 = Vector3.ZERO
var _t_yaw: float = 0.0
var _t_pitch: float = deg_to_rad(52.0)
var _t_dist: float = 21.0
var _drag_pan: bool = false
var _drag_rot: bool = false
var _rmb_down: bool = false
var _rmb_start: Vector2 = Vector2.ZERO
var _rmb_moved: float = 0.0
var _trauma: float = 0.0
var _shake_t: float = 0.0
var camera: Camera3D


func _ready() -> void:
	camera = Camera3D.new()
	camera.fov = 40.0
	camera.near = 0.1
	camera.far = 200.0
	add_child(camera)
	camera.current = true
	_apply()


func set_view(p_focus: Vector3, p_yaw: float, p_pitch_deg: float, p_dist: float, snap: bool = true) -> void:
	_t_focus = p_focus
	_t_yaw = p_yaw
	_t_pitch = deg_to_rad(p_pitch_deg)
	_t_dist = p_dist
	if snap:
		focus = _t_focus
		yaw = _t_yaw
		pitch = _t_pitch
		distance = _t_dist
		_apply()


func look_at_point(p: Vector3, snap: bool = false) -> void:
	_t_focus = Vector3(p.x, 0, p.z).clamp(bounds_min, bounds_max)
	if snap:
		focus = _t_focus
		_apply()


## 叠加相机震动（trauma 0..1，平方衰减，步枪 ~0.18、机枪 ~0.3、爆炸/冲锋号 ~0.65）
func add_shake(amount: float) -> void:
	_trauma = clampf(_trauma + amount, 0.0, 1.0)


func _unhandled_input(event: InputEvent) -> void:
	if not input_enabled:
		return
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_t_dist = clampf(_t_dist * 0.9, min_dist, max_dist)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_t_dist = clampf(_t_dist * 1.1, min_dist, max_dist)
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			if mb.pressed:
				_rmb_down = true
				_rmb_start = mb.position
				_rmb_moved = 0.0
				if mb.alt_pressed or mb.ctrl_pressed:
					_drag_rot = true
				else:
					_drag_pan = false
			else:
				var was_short: bool = _rmb_down and _rmb_moved < 6.0 and not _drag_rot
				_rmb_down = false
				_drag_pan = false
				_drag_rot = false
				if was_short:
					short_right_click.emit()
		elif mb.button_index == MOUSE_BUTTON_MIDDLE:
			if mb.shift_pressed:
				_drag_pan = mb.pressed
			else:
				_drag_rot = mb.pressed
			if not mb.pressed:
				_drag_rot = false
				_drag_pan = false
	elif event is InputEventMouseMotion:
		var mm: InputEventMouseMotion = event
		if _rmb_down and not _drag_rot:
			_rmb_moved += mm.relative.length()
			if _rmb_moved >= 6.0:
				_drag_pan = true
		if _drag_pan:
			var k: float = _t_dist * 0.0016
			var right: Vector3 = Vector3(cos(yaw), 0, -sin(yaw))
			var fwd: Vector3 = Vector3(sin(yaw), 0, cos(yaw))
			_t_focus -= right * mm.relative.x * k
			_t_focus -= fwd * mm.relative.y * k
			_t_focus = _t_focus.clamp(bounds_min, bounds_max)
		elif _drag_rot:
			_t_yaw -= mm.relative.x * 0.006
			_t_pitch = clampf(_t_pitch + mm.relative.y * 0.004, deg_to_rad(25.0), deg_to_rad(82.0))


func _process(delta: float) -> void:
	if input_enabled:
		var rot: float = 0.0
		if Input.is_action_pressed(&"cam_rotate_left"):
			rot += 1.0
		if Input.is_action_pressed(&"cam_rotate_right"):
			rot -= 1.0
		_t_yaw += rot * delta * 1.6
		var pan: Vector2 = Vector2.ZERO
		if Input.is_action_pressed(&"cam_pan_left"):
			pan.x -= 1.0
		if Input.is_action_pressed(&"cam_pan_right"):
			pan.x += 1.0
		if Input.is_action_pressed(&"cam_pan_up"):
			pan.y -= 1.0
		if Input.is_action_pressed(&"cam_pan_down"):
			pan.y += 1.0
		if pan != Vector2.ZERO:
			var right: Vector3 = Vector3(cos(yaw), 0, -sin(yaw))
			var fwd: Vector3 = Vector3(sin(yaw), 0, cos(yaw))
			_t_focus += (right * pan.x + fwd * pan.y) * delta * _t_dist * 0.7
			_t_focus = _t_focus.clamp(bounds_min, bounds_max)
	if auto_orbit != 0.0:
		_t_yaw += auto_orbit * delta
	if _trauma > 0.0:
		_trauma = maxf(0.0, _trauma - delta * 2.2)
		_shake_t += delta * 55.0
	var k: float = 1.0 - exp(-delta * 9.0)
	focus = focus.lerp(_t_focus, k)
	yaw = lerpf(yaw, _t_yaw, k)
	pitch = lerpf(pitch, _t_pitch, k)
	distance = lerpf(distance, _t_dist, k)
	_apply()


func _apply() -> void:
	if camera == null:
		return
	var shake: float = _trauma * _trauma
	var off: Vector3 = Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * distance
	var jitter: Vector3 = Vector3.ZERO
	if shake > 0.001:
		jitter = Vector3(sin(_shake_t * 1.3), cos(_shake_t * 1.7) * 0.6, sin(_shake_t * 2.1)) * shake * 0.45
	camera.global_position = focus + off + jitter
	camera.look_at(focus + jitter * 0.35, Vector3.UP)
