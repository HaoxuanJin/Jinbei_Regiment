class_name CameraRig
extends Node3D
## 沙盘相机：右键/中键拖动平移，滚轮缩放，Q/E 或 Alt+右键/中键+Shift 拖动旋转，WASD 平移。

var focus: Vector3 = Vector3.ZERO
var yaw: float = 0.0
var pitch: float = deg_to_rad(52.0)
var distance: float = 21.0
var bounds_min: Vector3 = Vector3(-12, 0, -9)
var bounds_max: Vector3 = Vector3(12, 0, 9)
var min_dist: float = 6.0
var max_dist: float = 34.0
var input_enabled: bool = true
var auto_orbit: float = 0.0

var _t_focus: Vector3 = Vector3.ZERO
var _t_yaw: float = 0.0
var _t_pitch: float = deg_to_rad(52.0)
var _t_dist: float = 21.0
var _drag_pan: bool = false
var _drag_rot: bool = false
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


func look_at_point(p: Vector3) -> void:
	_t_focus = Vector3(p.x, 0, p.z).clamp(bounds_min, bounds_max)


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
			if mb.alt_pressed or mb.ctrl_pressed:
				_drag_rot = mb.pressed
			else:
				_drag_pan = mb.pressed
			if not mb.pressed:
				_drag_rot = false
				_drag_pan = false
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
	var k: float = 1.0 - exp(-delta * 9.0)
	focus = focus.lerp(_t_focus, k)
	yaw = lerpf(yaw, _t_yaw, k)
	pitch = lerpf(pitch, _t_pitch, k)
	distance = lerpf(distance, _t_dist, k)
	_apply()


func _apply() -> void:
	if camera == null:
		return
	var off: Vector3 = Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * distance
	camera.global_position = focus + off
	camera.look_at(focus, Vector3.UP)
