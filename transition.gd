extends CanvasLayer

## 全局场景过渡层（Autoload 单例 "Transition"）。
## 在任意两个场景切换、或场景内「再来一次」重启时，用马赛克扫屏着色器
## 先覆盖旧画面、执行切换/重启回调、再揭开新画面，避免切换瞬间的生硬闪现。
##
## 用法（各场景直接调用）：
##   Transition.transition_to("res://character_select.tscn")   # 切到指定场景文件
##   Transition.transition_with(callable)                     # 执行任意切换回调（如手动 instantiate）
##
## 已在进行中时忽略重复调用，避免叠加。
##
## 【重要】本脚本【不能】声明 class_name Transition：脚本类名会与同名 autoload 单例冲突，
## 导致其它脚本里的 `Transition.xxx` 报 "Identifier not declared in the current scope"。
## 单例名由 project.godot 的 [autoload] 段提供，无需 class_name。

const SHADER := preload("res://shaders/transition_mosaic.gdshader")
const COVER_COLOR := Color(0.06, 0.06, 0.10, 1.0)   # 覆盖色（贴合游戏暗色调）
const DURATION := 0.5                                # 单边时长（秒）

var _rect: ColorRect = null
var _mat: ShaderMaterial = null
var _busy: bool = false

func _ready() -> void:
	# 置于最上层，且初始完全透明（不挡视线、不拦截输入）。
	layer = 128
	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	_mat.set_shader_parameter("progress", 0.0)
	_mat.set_shader_parameter("color", COVER_COLOR)
	_mat.set_shader_parameter("mosaic", 28.0)
	_mat.set_shader_parameter("direction", Vector2(1.0, 0.0))
	_mat.set_shader_parameter("softness", 0.10)
	_rect = ColorRect.new()
	_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.material = _mat
	add_child(_rect)

## 切到指定场景文件（内部走 change_scene_to_file）。
func transition_to(scene_path: String) -> void:
	transition_with(func(): get_tree().change_scene_to_file(scene_path))

## 通用过渡：覆盖旧场景(progress 0→1) → 在完全覆盖时执行 swap 回调 → 揭开新场景(1→0)。
func transition_with(swap: Callable) -> void:
	if _busy:
		return
	_busy = true
	# 过渡期间拦截鼠标，避免玩家在覆盖层下误触旧场景/新场景的按钮。
	_rect.mouse_filter = Control.MOUSE_FILTER_STOP
	var out_tween := create_tween()
	out_tween.tween_method(_set_progress, 0.0, 1.0, DURATION).set_ease(Tween.EASE_IN)
	await out_tween.finished
	# 在完全覆盖时执行场景切换 / 重启（此时玩家看不到任何闪现）。
	swap.call()
	# 等若干帧让新场景 _ready 完成，避免切换瞬间边角闪现。
	await get_tree().process_frame
	await get_tree().process_frame
	var in_tween := create_tween()
	in_tween.tween_method(_set_progress, 1.0, 0.0, DURATION).set_ease(Tween.EASE_OUT)
	await in_tween.finished
	# 完全揭开后恢复穿透，覆盖层不再影响任何输入。
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_busy = false

func _set_progress(p: float) -> void:
	_mat.set_shader_parameter("progress", p)
