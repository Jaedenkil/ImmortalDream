extends GdUnitTestSuite
## 回归测试：core/registry/service_registry.gd（服务注册表）。
## 覆盖：登记/查询/覆盖/清空/非法登记忽略。
## 隔离策略：独立实例，不碰全局 autoload Services。

const REGISTRY = preload("res://core/registry/service_registry.gd")

var _reg: Node = null


## 作用：每个用例前建独立通讯录。
func before_test() -> void:
	_reg = REGISTRY.new()


## 作用：用例结束后释放。
func after_test() -> void:
	_reg.free()
	_reg = null


## 作用：登记后能按 id 取到同一个节点。
func test_register_and_get() -> void:
	var n: Node = auto_free(Node.new())
	_reg.register("terrain", n)
	assert_that(_reg.get_service("terrain")).is_same(n)
	assert_bool(_reg.has_service("terrain")).is_true()
	assert_int(_reg.count()).is_equal(1)


## 作用：查不到返回 null / false。
func test_missing_service() -> void:
	assert_that(_reg.get_service("nope")).is_null()
	assert_bool(_reg.has_service("nope")).is_false()


## 作用：重复登记同名 id 后取到的是新节点，数量不涨。
func test_overwrite_keeps_single_entry() -> void:
	var a: Node = auto_free(Node.new())
	var b: Node = auto_free(Node.new())
	_reg.register("camera", a)
	_reg.register("camera", b)
	assert_that(_reg.get_service("camera")).is_same(b)
	assert_int(_reg.count()).is_equal(1)


## 作用：空 id / 空节点登记被忽略。
func test_invalid_register_ignored() -> void:
	var n: Node = auto_free(Node.new())
	_reg.register("", n)
	_reg.register("x", null)
	assert_int(_reg.count()).is_equal(0)


## 作用：clear 清空全部登记（粗放清理；装配器重建请用 unregister）。
func test_clear() -> void:
	var a: Node = auto_free(Node.new())
	_reg.register("a", a)
	_reg.clear()
	assert_int(_reg.count()).is_equal(0)
	assert_bool(_reg.has_service("a")).is_false()
