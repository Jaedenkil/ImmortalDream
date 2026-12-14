extends RefCounted
## 作用：全项目唯一的锚点解析实现。
## 大白话：你告诉我「贴哪一角、留多少空、多大」，我还你屏幕上一个矩形。
## 上游：各 UI 脚本通过 preload 静态调用。
## 下游：resolve() 纯计算；place()/viewport_size() 会触碰视口。

## UI 布局配置表（只读，禁止在本文件修改它）。
const UI_LAYOUT = preload("res://data/ui/ui_layout.gd")


## 作用：按锚点方式算出控件矩形（左上角坐标与尺寸）。
## 返回：Rect2(position, size)
## 大白话：给出贴角方式、留空、控件大小、屏幕大小，算出控件该待的矩形。
## 上游：place()、toast_layer 等直接调用。
## 下游：无，纯计算。
static func resolve(mount: int, offset: Vector2, size: Vector2,
		viewport: Vector2) -> Rect2:
	var pos: Vector2
	match mount:
		UI_LAYOUT.MOUNT_CENTER:
			pos = (viewport - size) * 0.5 + offset
		UI_LAYOUT.MOUNT_TOP_RIGHT:
			pos = Vector2(viewport.x - offset.x - size.x, offset.y)
		UI_LAYOUT.MOUNT_BOTTOM_LEFT:
			pos = Vector2(offset.x, viewport.y - offset.y - size.y)
		UI_LAYOUT.MOUNT_BOTTOM_RIGHT:
			pos = Vector2(viewport.x - offset.x - size.x,
				viewport.y - offset.y - size.y)
		UI_LAYOUT.MOUNT_TOP_CENTER:
			pos = Vector2((viewport.x - size.x) * 0.5 + offset.x, offset.y)
		UI_LAYOUT.MOUNT_BOTTOM_CENTER:
			pos = Vector2((viewport.x - size.x) * 0.5 + offset.x,
				viewport.y - offset.y - size.y)
		_:
			# MOUNT_TOP_LEFT 与未知值都按左上角处理。
			pos = offset
	return Rect2(pos, size)


## 作用：直接按表把 Control 摆好（位置+尺寸+缩放）。
## 大白话：算好矩形就直接按上去，连缩放也一并设好。
## 上游：hud.gd 的 _place()。
## 下游：只改控件自身属性，不动 anchor。
static func place(ctrl: Control, mount: int, offset: Vector2, size: Vector2,
		viewport: Vector2, scale_mul: float = 1.0) -> void:
	if ctrl == null:
		return
	var rect: Rect2 = resolve(mount, offset, size, viewport)
	ctrl.position = rect.position
	ctrl.size = rect.size
	ctrl.pivot_offset = rect.size * 0.5
	ctrl.scale = Vector2(scale_mul, scale_mul)


## 作用：取当前视口尺寸；取不到时回落 ui_layout.BASE_SIZE。
## 大白话：屏幕多大？拿不到就按配置表里的基准大小凑合用。
## 上游：hud.gd、toast_layer.gd 调用。
## 下游：无。
static func viewport_size(node: Node) -> Vector2:
	if node != null and node.is_inside_tree():
		var vp: Viewport = node.get_viewport()
		if vp != null:
			var sz: Vector2 = vp.get_visible_rect().size
			if sz.x > 0.0 and sz.y > 0.0:
				return sz
	return UI_LAYOUT.BASE_SIZE
