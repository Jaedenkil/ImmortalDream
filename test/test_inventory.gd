# gdlint: disable=max-public-methods
extends GdUnitTestSuite
## 回归测试：modules/inventory/inventory_module.gd（随身仓库/多货币钱包）。
## 覆盖：开局灵石、增减守恒、不足拒绝、未登记拒收、价格字典/糖语法、多币种原子支付、
##       兑换（汇率+手续费+解锁）、CAP 上限、币种排序。
## 隔离策略：独立实例；测试用 _parse_items/_parse_exchanges 注入第二币种，不依赖真实表。

const INVENTORY = preload("res://modules/inventory/inventory_module.gd")

var _inv: Node = null


## 作用：每个用例前建仓库并初始化。
func before_test() -> void:
	_inv = INVENTORY.new()
	_inv._ready()


## 作用：用例结束后释放。
func after_test() -> void:
	_inv.free()
	_inv = null


## 作用：为多币种用例注入测试币与兑换表（渊尘=世界币，青云声望=门派声望）。
func _inject_currencies() -> void:
	_inv._parse_items([
		{"ID": "xiyu", "NAME": "渊尘", "TYPE": "currency", "ROLE": "world",
			"WORLD": "xu_yuan", "HUD_PRIORITY": 3},
		{"ID": "rep_qingyun", "NAME": "青云宗声望", "TYPE": "currency",
			"ROLE": "reputation", "FACTION": "qingyun", "CAP": 5,
			"TRADABLE": false, "HUD_PRIORITY": 4},
	])
	_inv._parse_exchanges([
		{"FROM": "tongbao", "TO": "xiyu", "RATE": 10, "FEE": 0.0},
	])


## 作用：开局灵石按 Config 的 initial_money 到账；balance 与 money 别名一致。
func test_initial_money() -> void:
	assert_int(_inv.money()).is_equal(50)
	assert_int(_inv.balance("tongbao")).is_equal(50)
	assert_str(_inv.primary_currency()).is_equal("tongbao")


## 作用：add 之后 count 增加；spend 之后减少；增减守恒。
func test_add_and_spend() -> void:
	assert_bool(_inv.add("rice", 3)).is_true()
	assert_int(_inv.count("rice")).is_equal(3)
	assert_bool(_inv.spend("rice", 2)).is_true()
	assert_int(_inv.count("rice")).is_equal(1)


## 作用：数量不足时 spend 整体失败，一分不动。
func test_spend_insufficient() -> void:
	assert_bool(_inv.spend("tongbao", 9999)).is_false()
	assert_int(_inv.money()).is_equal(50)


## 作用：未登记物品拒收；非正数量拒绝。
func test_reject_unknown_and_non_positive() -> void:
	assert_bool(_inv.add("no_such_item", 1)).is_false()
	assert_int(_inv.count("no_such_item")).is_equal(0)
	assert_bool(_inv.add("rice", 0)).is_false()
	assert_bool(_inv.add("rice", -5)).is_false()


## 作用：价格两种写法归一——int 糖=主币种；字典=多币种；兼容价接口只取主币种份。
func test_price_schema_compat() -> void:
	assert_that(_inv.cost_of("lingdao_seed")).is_equal({"tongbao": 10})
	assert_that(_inv.cost_of("chixiaohua_seed")).is_equal({"tongbao": 15})
	assert_int(_inv.price_buy("lingdao_seed")).is_equal(10)
	assert_int(_inv.price_sell("rice")).is_equal(6)
	assert_int(_inv.price_buy("rice")).is_equal(0)
	assert_str(_inv.item_name("no_such_item")).is_equal("no_such_item")


## 作用：多币种混合支付原子性——一件不够整体失败，全够一起扣。
func test_pay_atomic_multi_currency() -> void:
	_inject_currencies()
	assert_bool(_inv.add("xiyu", 3)).is_true()
	# 50 通宝 + 3 渊尘，要付 15 通宝 + 2 渊尘 → 成功
	assert_bool(_inv.pay({"tongbao": 15, "xiyu": 2})).is_true()
	assert_int(_inv.balance("tongbao")).is_equal(35)
	assert_int(_inv.balance("xiyu")).is_equal(1)
	# 要付 40 通宝 + 5 渊尘 → 渊尘不够，一分不扣
	assert_bool(_inv.pay({"tongbao": 40, "xiyu": 5})).is_false()
	assert_int(_inv.balance("tongbao")).is_equal(35)
	assert_int(_inv.balance("xiyu")).is_equal(1)


## 作用：兑换按汇率+手续费执行；未登记兑换对拒绝。
func test_exchange_rate_and_fee() -> void:
	_inject_currencies()
	# 50 通宝 → 换 2 渊尘（rate=10, fee=0）
	assert_bool(_inv.exchange("tongbao", "xiyu", 2)).is_true()
	assert_int(_inv.balance("xiyu")).is_equal(2)
	assert_int(_inv.balance("tongbao")).is_equal(30)
	# 没有反向兑换登记 → 拒绝
	assert_bool(_inv.exchange("xiyu", "tongbao", 1)).is_false()


## 作用：手续费生效（rate=10, fee=0.1 → 换 1 个花 11）。
func test_exchange_fee_paid() -> void:
	_inject_currencies()
	_inv._parse_exchanges([{"FROM": "tongbao", "TO": "xiyu", "RATE": 10, "FEE": 0.1}])
	assert_bool(_inv.exchange("tongbao", "xiyu", 1)).is_true()
	assert_int(_inv.balance("tongbao")).is_equal(39)


## 作用：有 UNLOCK 任务的兑换在任务未完成时拒绝（无 QuestBridge 也算未完成）。
func test_exchange_unlock_gate() -> void:
	_inject_currencies()
	_inv._parse_exchanges([
		{"FROM": "tongbao", "TO": "xiyu", "RATE": 1, "FEE": 0.0, "UNLOCK": "q_some"},
	])
	assert_bool(_inv.exchange("tongbao", "xiyu", 1)).is_false()


## 作用：CAP 上限截断——功德上限 5，入 8 只收 5。
func test_cap_clamp() -> void:
	_inject_currencies()
	assert_bool(_inv.add("rep_qingyun", 8)).is_true()
	assert_int(_inv.balance("rep_qingyun")).is_equal(5)


## 作用：币种清单按 HUD_PRIORITY 升序；绑定币不可交易。
func test_currency_ids_and_tradable() -> void:
	_inject_currencies()
	var ids: Array = _inv.currency_ids()
	assert_array(ids).contains_exactly(["tongbao", "falu", "yuanchen", "xiyu", "rep_qingyun"])
	assert_bool(_inv.is_tradable("rep_qingyun")).is_false()
	assert_bool(_inv.is_tradable("tongbao")).is_true()


## 作用：earned 双计数——消费只减余额，不减历史累计（声望等级看 earned）。
func test_earned_survives_spending() -> void:
	_inject_currencies()
	assert_bool(_inv.add("rep_qingyun", 4)).is_true()
	assert_bool(_inv.add("rep_qingyun", 4)).is_true()
	# CAP=5：余额被截到 5，但累计应为请求量 8
	assert_int(_inv.balance("rep_qingyun")).is_equal(5)
	assert_int(_inv.earned("rep_qingyun")).is_equal(8)
	assert_bool(_inv.spend("rep_qingyun", 5)).is_true()
	assert_int(_inv.balance("rep_qingyun")).is_equal(0)
	assert_int(_inv.earned("rep_qingyun")).is_equal(8)


## 作用：角色/世界/门派三组元数据可查（供 HUD 与门禁判断）。
func test_role_world_faction() -> void:
	_inject_currencies()
	assert_str(_inv.role_of("tongbao")).is_equal("coin")
	assert_str(_inv.role_of("falu")).is_equal("cast")
	assert_str(_inv.role_of("yuanchen")).is_equal("world")
	assert_str(_inv.world_of("yuanchen")).is_equal("xu_yuan")
	assert_str(_inv.world_of("tongbao")).is_empty()
	assert_str(_inv.faction_of("rep_qingyun")).is_equal("qingyun")
	assert_bool(_inv.has_exchange()).is_true()


## 作用：整数汇率对——RATE_FROM 个来源币兑换 RATE_TO 个目标币，并校验反向 cost。
func test_exchange_integer_rate_pair() -> void:
	_inv._parse_exchanges([
		{"FROM": "falu", "TO": "tongbao", "RATE_FROM": 1, "RATE_TO": 90},
		{"FROM": "tongbao", "TO": "falu", "RATE_FROM": 1000, "RATE_TO": 1},
	])
	assert_bool(_inv.add("falu", 2)).is_true()
	assert_bool(_inv.exchange("falu", "tongbao", 90)).is_true()
	assert_int(_inv.balance("falu")).is_equal(1)
	assert_int(_inv.balance("tongbao")).is_equal(140)
	assert_int(_inv.exchange_info("tongbao", "falu").step_from).is_equal(1000)


## 作用：未设置 DAILY_MAX 的兑换以及未登记兑换对，daily_remaining 都返回 -1。
func test_daily_remaining_unlimited() -> void:
	_inv._parse_exchanges([
		{"FROM": "falu", "TO": "tongbao", "RATE_FROM": 1, "RATE_TO": 90},
	])
	assert_int(_inv.daily_remaining("falu", "tongbao")).is_equal(-1)
	assert_int(_inv.daily_remaining("tongbao", "falu")).is_equal(-1)


## 作用：余额不足时兑换失败，通宝不被扣除。
func test_exchange_blocked_by_missing_currency() -> void:
	_inv._parse_exchanges([
		{"FROM": "tongbao", "TO": "falu", "RATE_FROM": 1000, "RATE_TO": 1},
	])
	assert_bool(_inv.exchange("tongbao", "falu", 1)).is_false()
	assert_int(_inv.balance("tongbao")).is_equal(50)


## 作用：SPREAD=SELL 时一手为 1 法箓换 90 通宝，按目标币 90 的整手兑换。
func test_spread_sell_lot() -> void:
	_inv._parse_exchanges([
		{"FROM": "falu", "TO": "tongbao", "SPREAD": "SELL"},
	])
	assert_bool(_inv.add("falu", 2)).is_true()
	assert_bool(_inv.exchange("falu", "tongbao", 90)).is_true()
	assert_int(_inv.balance("falu")).is_equal(1)
	assert_int(_inv.balance("tongbao")).is_equal(140)


## 作用：兑换目标币数量必须是一手的整数倍，45 通宝不是 90 的整手，拒绝且不扣。
func test_spread_lot_must_be_multiple() -> void:
	_inv._parse_exchanges([
		{"FROM": "falu", "TO": "tongbao", "SPREAD": "SELL"},
	])
	assert_bool(_inv.add("falu", 2)).is_true()
	assert_bool(_inv.exchange("falu", "tongbao", 45)).is_false()
	assert_int(_inv.balance("falu")).is_equal(2)


## 作用：DAILY_MAX 计的是手数；两次整手兑换后剩余 0，第三次失败。
func test_daily_limit_counts_lots() -> void:
	_inv._parse_exchanges([
		{"FROM": "falu", "TO": "tongbao", "SPREAD": "SELL", "DAILY_MAX": 2},
	])
	assert_bool(_inv.add("falu", 5)).is_true()
	assert_bool(_inv.exchange("falu", "tongbao", 90)).is_true()
	assert_bool(_inv.exchange("falu", "tongbao", 90)).is_true()
	assert_bool(_inv.exchange("falu", "tongbao", 90)).is_false()
	assert_int(_inv.daily_remaining("falu", "tongbao")).is_equal(0)
	assert_int(_inv.balance("falu")).is_equal(3)


## 作用：exchange_info 按手报告 step_from/step_to；BUY 带未完成 UNLOCK 时 ok=false。
func test_exchange_info_report_lot() -> void:
	_inv._parse_exchanges([
		{"FROM": "falu", "TO": "tongbao", "SPREAD": "SELL"},
		{"FROM": "tongbao", "TO": "falu", "SPREAD": "BUY", "UNLOCK": "q_some"},
	])
	var sell_info: Dictionary = _inv.exchange_info("falu", "tongbao")
	assert_int(sell_info.step_from).is_equal(1)
	assert_int(sell_info.step_to).is_equal(90)
	var buy_info: Dictionary = _inv.exchange_info("tongbao", "falu")
	assert_int(buy_info.step_from).is_equal(1000)
	assert_int(buy_info.step_to).is_equal(1)
	assert_bool(buy_info.ok).is_false()


## 作用：开局物品按 Config 的 inventory.initial_items 发放，并计入累计获得。
func test_initial_items_granted() -> void:
	assert_int(_inv.count("lingdao_seed")).is_equal(10)
	assert_int(_inv.count("chixiaohua_seed")).is_equal(3)
	assert_int(_inv.earned("lingdao_seed")).is_equal(10)


## 作用：模拟一次播种扣种 + 收获入米，验证仓库增减守恒。
func test_harvest_flow_simulation() -> void:
	assert_bool(_inv.spend("lingdao_seed", 1)).is_true()
	assert_bool(_inv.add("rice", 1)).is_true()
	assert_int(_inv.count("lingdao_seed")).is_equal(9)
	assert_int(_inv.count("rice")).is_equal(1)


## 作用：确认 slots() 不包含货币，且包含开局种子的背包视图。
func test_slots_exclude_currency() -> void:
	var slots: Array = _inv.slots()
	var ids: Array = []
	for slot in slots:
		ids.append(slot["id"])
	assert_bool(ids.has("tongbao")).is_false()
	assert_bool(ids.has("falu")).is_false()
	assert_bool(ids.has("yuanchen")).is_false()
	assert_bool(ids.has("lingdao_seed")).is_true()


## 作用：确认 slots() 按类型权重排序时种子最前，且 slot_count 与 capacity 约束正确。
func test_slots_sorted_seed_first() -> void:
	_inv.add("rice", 2)
	var slots: Array = _inv.slots()
	assert_bool(slots.is_empty()).is_false()
	assert_str(slots[0]["type"]).is_equal("seed")
	assert_int(_inv.slot_count()).is_equal(slots.size())
	assert_bool(_inv.slot_count() <= _inv.capacity()).is_true()


## 作用：确认快捷栏自动填充、选择逻辑，以及选中空格时返回空串。
func test_hotbar_autofill_and_select() -> void:
	assert_int(_inv.hotbar_size()).is_equal(8)
	assert_str(_inv.hotbar_id(0)).is_equal("lingdao_seed")
	_inv.select_hotbar(0)
	assert_str(_inv.selected_item()).is_equal("lingdao_seed")
	_inv.set_hotbar(1, "")
	_inv.select_hotbar(1)
	assert_str(_inv.selected_item()).is_equal("")


## 作用：确认物品被扣空后，指向该物品的快捷栏槽位会被清空。
func test_hotbar_cleared_when_item_runs_out() -> void:
	_inv.select_hotbar(0)
	assert_bool(_inv.spend("lingdao_seed", 10)).is_true()
	assert_str(_inv.hotbar_id(0)).is_equal("")


## 作用：确认 consume_selected 只扣当前选中格，不会影响其他快捷栏格子。
func test_consume_selected_only_selected_slot() -> void:
	_inv.select_hotbar(0)
	assert_bool(_inv.consume_selected(1)).is_true()
	assert_int(_inv.count("lingdao_seed")).is_equal(9)
	assert_int(_inv.count("chixiaohua_seed")).is_equal(3)


## 作用：确认选中空格时 consume_selected 失败，且不会去扣其它格子。
func test_consume_selected_empty_slot_fails() -> void:
	_inv.set_hotbar(2, "")
	_inv.select_hotbar(2)
	assert_bool(_inv.consume_selected(1)).is_false()
	assert_int(_inv.count("lingdao_seed")).is_equal(10)


## 作用：确认扣空选中格后默认不自动跳格，再次扣空格失败且不影响其它格子。
func test_consume_exhausted_keeps_index_when_no_auto_switch() -> void:
	_inv.select_hotbar(1)
	assert_bool(_inv.consume_selected(3)).is_true()
	assert_int(_inv.hotbar_index()).is_equal(1)
	assert_bool(_inv.consume_selected(1)).is_false()
	assert_int(_inv.count("lingdao_seed")).is_equal(10)


## 作用：确认 hotbar_is_empty 与 selected_count 在开局和清空后的返回值。
func test_hotbar_is_empty_and_selected_count() -> void:
	_inv.select_hotbar(0)
	assert_bool(_inv.hotbar_is_empty()).is_false()
	assert_int(_inv.selected_count()).is_equal(10)
	assert_bool(_inv.consume_selected(10)).is_true()
	_inv.select_hotbar(1)
	assert_bool(_inv.consume_selected(3)).is_true()
	assert_bool(_inv.hotbar_is_empty()).is_true()
