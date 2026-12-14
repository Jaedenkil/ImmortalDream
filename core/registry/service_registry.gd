extends Node
## 功能链：装配器注册模块 → 任意模块按 id 取服务
## 上游：main.gd（装配器）
## 下游：各模块驱动（按 id 查找其它模块）
## 大白话：一层“模块通讯录”，装配好什么就登记什么，谁要用谁来查。

## id -> Node
var _services: Dictionary = {}


## 作用：登记一个服务节点。
## 大白话：把造好的模块挂到通讯录上。
## 上游：main.gd
## 下游：get_service
func register(id: String, node: Node) -> void:
	if id == "" or node == null:
		push_warning("Services：登记失败（id 为空或节点为空）")
		return
	if _services.has(id) and _services[id] != node:
		push_warning("Services：服务 %s 被覆盖登记" % id)
	_services[id] = node


## 作用：按 id 取服务节点。
## 大白话：查通讯录，查不到返回 null。
## 上游：各模块驱动
## 下游：无
func get_service(id: String) -> Node:
	return _services.get(id, null)


## 作用：判断某服务是否已登记。
## 大白话：先问有没有，再决定要不要取。
## 上游：各模块驱动
## 下游：无
func has_service(id: String) -> bool:
	return _services.has(id)


## 作用：清空所有登记（注意：会把场景装置如 menu 的登记也抹掉，装配器请改用 unregister 精确注销）。
## 大白话：重开世界前把旧通讯录撕掉。
## 上游：main.gd 装配器。下游：无。
func clear() -> void:
	_services.clear()


## 作用：注销单个服务（装配器重建世界时只注销自己登记的模块）。
## 大白话：撕掉通讯录里的一页，别的页面不动。
## 上游：main.gd 装配器（结构重建前）。下游：无。
func unregister(id: String) -> void:
	_services.erase(id)


## 作用：返回已登记的服务数量。
## 大白话：通讯录里现在有几个模块。
## 上游：菜单开发信息角。下游：无。
func count() -> int:
	return _services.size()
