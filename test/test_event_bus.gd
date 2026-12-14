extends GdUnitTestSuite
## 回归测试：core/event/event_bus.gd（事件总线）。
## 覆盖：按 order 升序分发、payload 透传、失效回调跳过、无订阅静默。
## 隔离策略：独立实例，不碰全局 autoload Events。

const EVENT_BUS = preload("res://core/event/event_bus.gd")

var _bus: Node = null


## 作用：每个用例前建独立总线并载入事件表。
func before_test() -> void:
	_bus = EVENT_BUS.new()
	_bus._ready()


## 作用：用例结束后释放。
func after_test() -> void:
	_bus.free()
	_bus = null


## 作用：order 小的先收到（乱序订阅也要按 order 分发）。
func test_dispatch_order_by_order_field() -> void:
	var seq: Array = []
	_bus.subscribe("rice_changed", func(_p: Dictionary) -> void: seq.append("late"), 5)
	_bus.subscribe("rice_changed", func(_p: Dictionary) -> void: seq.append("early"), 1)
	_bus.subscribe("rice_changed", func(_p: Dictionary) -> void: seq.append("mid"), 3)
	_bus.emit_event("rice_changed", {})
	assert_array(seq).contains_exactly(["early", "mid", "late"])


## 作用：payload 原样透传给所有订阅者。
func test_payload_delivered() -> void:
	var got: Dictionary = {}
	_bus.subscribe("quest_progress", func(p: Dictionary) -> void: got = p)
	_bus.emit_event("quest_progress", {"id": "q_rice", "done": 3})
	assert_str(str(got.get("id", ""))).is_equal("q_rice")
	assert_int(int(got.get("done", 0))).is_equal(3)


## 作用：失效回调（对象方法不存在）被跳过，其余照常收。
func test_invalid_callable_is_skipped() -> void:
	var scratch: Node = auto_free(Node.new())
	var hits: Array = []
	_bus.subscribe("rice_changed", Callable(scratch, "_no_such_method"), 1)
	_bus.subscribe("rice_changed", func(_p: Dictionary) -> void: hits.append(1), 2)
	_bus.emit_event("rice_changed", {})
	assert_int(hits.size()).is_equal(1)


## 作用：没有任何订阅者时发事件不崩。
func test_emit_without_subscribers() -> void:
	_bus.emit_event("skin_switched", {"id": "xu_yuan"})
	assert_bool(true).is_true()


## 作用：同一回调重复订阅会收到多次（总线语义=每次登记都算）。
func test_duplicate_subscription_receives_twice() -> void:
	var hits: Array = []
	var cb := func(_p: Dictionary) -> void: hits.append(1)
	_bus.subscribe("rice_changed", cb, 1)
	_bus.subscribe("rice_changed", cb, 1)
	_bus.emit_event("rice_changed", {})
	assert_int(hits.size()).is_equal(2)
