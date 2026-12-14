# gdlint: disable=max-public-methods,max-returns
extends Node
## 功能链：items.json（物品/货币台账）+ exchange.json（兑换方向表）→ 内存计数（钱包）
## → 服务查询/增减/支付/兑换。
## 上游：Config 的 inventory 段（表路径、主币种、开局灵石）；data/config/items.json、
## data/config/exchange.json；/root/GlobalParams 的 ECO_* 经济参数。
## 下游：注册服务 "inventory"；经 Events 广播 item_changed；HUD 币种条、任务奖励、
## 商店、炼器消耗都拉这里。
## 大白话：全项目唯一的"随身仓库 + 钱包"。货币就是 TYPE=currency 的物品，
## 钱和物一套账、一种事件。
## 货币四层（按 ROLE 区分，规则不同）：
##   coin    流通币：可交易、有卖店（如灵石）
##   merit   声望/功德：绑定、常带 CAP 上限、不直接购物
##   world   世界专属：只在某世界赚/花（WORLD 字段标记）
##   premium 稀有/充值币：单独隔离，绝不与流通币自由兑换
## 纪律：货币一律 int；每币种上表前必须有至少一进一出（faucet/sink）。

const PRIMARY_FALLBACK := "lingshi"

## 物品表：id -> 定义
var _defs: Dictionary = {}
## 物品计数：id -> 数量（只存 >0 的）
var _items: Dictionary = {}
## 历史累计获得：id -> 累计量（只增不减，声望等级按它算，不随消费回落）
var _earned: Dictionary = {}
## 兑换表：Array[{from, to, spread, rate, rate_from, rate_to, fee, unlock, daily_max}]
var _exchanges: Array = []
## 每日兑换用量：键 "from>to" -> 今日已换出的手数
var _daily_used: Dictionary = {}
## 已记账的日期（GameTime.GAME_DAY；-1 = 尚未记账）
var _daily_day: int = -1
## 快捷栏：8 个槽位，存物品 id（空串=空槽）
var _hotbar: Array[String] = ["", "", "", "", "", "", "", ""]
## 当前选中的快捷栏下标
var _hotbar_index: int = 0
## 背包基础容量（品种数）
var _capacity: int = 20
## 主币种（int 价格糖语法的隐含币种）
var _primary: String = PRIMARY_FALLBACK


## 作用：读物品表与兑换表、发开局账目、把钱包挂成 Engine 单例。
## 大白话：把物品册子和汇率本翻出来，开局先给一笔灵石压兜，并通知 HUD。
## 上游：装配器挂载；Config。
## 下游：Services.register、Events("item_changed")、Engine.register_singleton。
func _ready() -> void:
	Services.register("inventory", self)
	_primary = String(Config.param("inventory", "primary_currency", PRIMARY_FALLBACK))
	_capacity = maxi(int(Config.param("inventory", "capacity", 20)), 1)
	_load_items()
	_grant_initial_items()
	_auto_fill_hotbar()
	_load_exchanges()
	var start_money: int = int(Config.param("inventory", "initial_money", 20))
	if start_money > 0:
		_add(_primary, start_money)
	if Engine.has_singleton("Wallet"):
		Engine.unregister_singleton("Wallet")
	Engine.register_singleton("Wallet", self)


## 作用：离开场景树时摘掉 Engine 单例 "Wallet"（只在确实是自己时摘）。
## 大白话：钱包关门，别把别人的钱包摘了。
## 上游：引擎生命周期。下游：Engine.unregister_singleton。
func _exit_tree() -> void:
	if Engine.has_singleton("Wallet") and Engine.get_singleton("Wallet") == self:
		Engine.unregister_singleton("Wallet")


## 作用：从配置读取开局物品并发放到库存。
## 大白话：开局送的种子、道具等，启动时一次性塞进仓库。
## 上游：_ready（_load_items 之后、_load_exchanges 之前）。
## 下游：add() 逐项入库，同时计入 earned 累计。
func _grant_initial_items() -> void:
	var raw: Variant = Config.param("inventory", "initial_items", {})
	if typeof(raw) != TYPE_DICTIONARY:
		return
	var items: Dictionary = raw
	for key in items.keys():
		var amount: int = int(items[key])
		if amount <= 0:
			continue
		add(String(key), amount)


## 作用：载入物品表。
## 大白话：翻册子；册子坏了就只剩空目录。
## 上游：_ready；Config inventory.table。
## 下游：_parse_items。
func _load_items() -> void:
	var path: String = String(Config.param(
		"inventory", "table", "res://data/config/items.json"))
	if not FileAccess.file_exists(path):
		push_warning("仓库：找不到物品表 %s" % path)
		return
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (data is Dictionary):
		push_warning("仓库：物品表不是合法 JSON %s" % path)
		return
	_parse_items((data as Dictionary).get("items", []))


## 作用：解析物品列表为 _defs（供 _load_items 与测试注入）。
## 大白话：一页页誊到字典里。
## 上游：_load_items。下游：_defs。
func _parse_items(list: Array) -> void:
	for raw in list:
		if not (raw is Dictionary):
			continue
		var d: Dictionary = raw
		var id := String(d.get("ID", d.get("id", ""))).strip_edges()
		if id.is_empty():
			continue
		_defs[id] = {
			"id": id,
			"name": String(d.get("NAME", d.get("name", id))),
			"type": String(d.get("TYPE", d.get("type", "misc"))),
			"role": String(d.get("ROLE", d.get("role", ""))),
			"tradable": bool(d.get("TRADABLE", d.get("tradable", true))),
			"cap": int(d.get("CAP", d.get("cap", 0))),
			"world": String(d.get("WORLD", d.get("world", ""))),
			"faction": String(d.get("FACTION", d.get("faction", ""))),
			"hud_priority": int(d.get("HUD_PRIORITY", d.get("hud_priority", 100))),
			"seed_of": String(d.get("SEED_OF", d.get("seed_of", ""))),
			"price_buy": _parse_price(d.get("PRICE_BUY", d.get("price_buy", 0))),
			"price_sell": _parse_price(d.get("PRICE_SELL", d.get("price_sell", 0))),
			"color": String(d.get("COLOR", d.get("color", "#EDE3C8"))),
			"stack": maxi(int(d.get("STACK", d.get("stack", 1))), 1),
			"rarity": String(d.get("RARITY", d.get("rarity", "凡品"))),
			"use": String(d.get("USE", d.get("use", ""))),
		}


## 作用：价格字段归一化——int 视为主币种价，字典视为多币种混合价。
## 大白话：老写法"10"就是"10 灵石"；新写法 {"lingshi":10,"lingyu":2} 照单全收。
## 上游：_parse_items。下游：无。
## 返回：币种 id -> 金额 的字典。
func _parse_price(v: Variant) -> Dictionary:
	var out: Dictionary = {}
	if v is int or v is float:
		if int(v) > 0:
			out[_primary] = int(v)
	elif v is Dictionary:
		var d: Dictionary = v
		for k in d:
			var kk := String(k)
			var kv: Variant = d[k]
			if (kv is int or kv is float) and int(kv) > 0:
				out[kk] = int(kv)
	return out


## 作用：载入兑换表（缺表不致命，兑换全拒）。
## 大白话：翻汇率本；没有就换不了。
## 上游：_ready；Config inventory.exchange_table。
## 下游：_parse_exchanges。
func _load_exchanges() -> void:
	var path: String = String(Config.param(
		"inventory", "exchange_table", "res://data/config/exchange.json"))
	if not FileAccess.file_exists(path):
		push_warning("仓库：找不到兑换表 %s（兑换将不可用）" % path)
		return
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (data is Dictionary):
		push_warning("仓库：兑换表不是合法 JSON %s" % path)
		return
	var list: Array = (data as Dictionary).get("exchanges", [])
	# 空表是合法状态（货币骨架期尚未开通兑换），不告警
	_parse_exchanges(list)


## 作用：解析兑换列表（供 _load_exchanges 与测试注入）。
## 大白话：一条"从哪到哪、买卖价差、额度多少"誊进数组。
## 上游：_load_exchanges。下游：_exchanges。
func _parse_exchanges(list: Array) -> void:
	_exchanges.clear()
	for raw in list:
		if not (raw is Dictionary):
			continue
		var d: Dictionary = raw
		var from := String(d.get("FROM", d.get("from", ""))).strip_edges()
		var to := String(d.get("TO", d.get("to", ""))).strip_edges()
		if from.is_empty() or to.is_empty() or from == to:
			continue
		var spread := String(d.get("SPREAD", d.get("spread", ""))).strip_edges()
		spread = spread.to_upper()
		if spread != "SELL" and spread != "BUY":
			spread = ""
		_exchanges.append({
			"from": from,
			"to": to,
			# SPREAD = 价差类型：SELL / BUY / 空串（旧路径）
			"spread": spread,
			# RATE = 换 1 个目标币要花多少个来源币（旧路径）
			"rate": maxf(float(d.get("RATE", d.get("rate", 0))), 0.0),
			# RATE_FROM/RATE_TO = 整数比率对（旧路径）
			"rate_from": maxi(int(d.get("RATE_FROM", d.get("rate_from", 0))), 0),
			"rate_to": maxi(int(d.get("RATE_TO", d.get("rate_to", 0))), 0),
			# FEE = 手续比例（0.05 = 额外多付 5%，旧路径）
			"fee": clampf(float(d.get("FEE", d.get("fee", 0.0))), 0.0, 1.0),
			# UNLOCK = 解锁任务 id（空=始终可用）
			"unlock": String(d.get("UNLOCK", d.get("unlock", ""))),
			# DAILY_MAX = 每日最多换出多少手（0 = 不限量）
			"daily_max": maxi(int(d.get("DAILY_MAX", d.get("daily_max", 0))), 0),
		})


## 作用：读取全局经济参数（/root/GlobalParams 上的同名属性）。
## 大白话：去全局参数面板问一嘴；没有面板或没这项就用兜底值。
## 上游：_lot。下游：场景树 /root/GlobalParams。
## 返回：参数值；节点不存在、属性取不到或值不是数字时返回 fallback。
func _global_param(name: String, fallback: float) -> float:
	var loop: MainLoop = Engine.get_main_loop()
	if not (loop is SceneTree):
		return fallback
	var tree := loop as SceneTree
	var root: Window = tree.root
	if root == null:
		return fallback
	var gp: Node = root.get_node_or_null("GlobalParams")
	if gp == null:
		return fallback
	var value: Variant = gp.get(name)
	if value == null:
		return fallback
	if not (value is int or value is float):
		return fallback
	return float(value)


## 作用：计算某个兑换对的标准手：花 from 个来源币，得到 to 个目标币。
## 大白话：SELL 是一手 1 换 90；BUY 是一手 1000 换 1；旧路径按旧汇率折算一手。
## 上游：exchange、exchange_info、_exchange_cost。下游：_global_param。
## 返回：{"from": int, "to": int}；非法参数回退为 {"from": 1, "to": 1}。
func _lot(entry: Dictionary) -> Dictionary:
	var spread := String(entry.get("spread", "")).to_upper()
	var base := _global_param("ECO_FALU_BASE_TONGBAO", 100.0)
	var sell_ratio := _global_param("ECO_EXCHANGE_SELL_RATIO", 0.9)
	var buy_ratio := _global_param("ECO_EXCHANGE_BUY_RATIO", 10.0)
	if spread == "SELL":
		var sell_to: int = roundi(base * sell_ratio)
		if sell_to < 1:
			return {"from": 1, "to": 1}
		return {"from": 1, "to": sell_to}
	if spread == "BUY":
		var buy_from: int = roundi(base * buy_ratio)
		if buy_from < 1:
			return {"from": 1, "to": 1}
		return {"from": buy_from, "to": 1}
	var rate_from := int(entry.get("rate_from", 0))
	var rate_to := int(entry.get("rate_to", 0))
	if rate_from > 0 and rate_to > 0:
		# 整数比率对面值：RATE_FROM 个来源币 换 RATE_TO 个目标币，本身就是一手
		return {"from": maxi(rate_from, 1), "to": maxi(rate_to, 1)}
	var legacy_from: int = 1
	var rate := float(entry.get("rate", 0.0))
	var fee := float(entry.get("fee", 0.0))
	if rate > 0.0:
		legacy_from = int(ceil(rate * (1.0 + fee)))
	if legacy_from < 1:
		legacy_from = 1
	return {"from": legacy_from, "to": 1}


## 作用：查物品数量。
## 大白话：问仓库里某个东西有几份。
## 上游：HUD、任务、商店、农场。下游：无。
func count(id: String) -> int:
	return int(_items.get(id, 0))


## 作用：余额（count 的货币语义别名）。
## 大白话：钱包里这币种有多少。
## 上游：商店/兑换/UI。下游：无。
func balance(id: String) -> int:
	return count(id)


## 作用：历史累计获得量（只增不减）。
## 大白话：这辈子的总贡献，买东西不会把它扣掉——声望等级看这个。
## 上游：门派等级判定、成就统计。下游：无。
func earned(id: String) -> int:
	return int(_earned.get(id, 0))


## 作用：主币种余额（兼容旧调用的糖）。
## 大白话：灵石剩多少。
## 上游：旧代码。下游：balance。
func money() -> int:
	return balance(_primary)


## 作用：增加物品并广播变化（受 CAP 上限约束）。
## 大白话：入库；没登记过的名字不收，超过上限的部分不收。
## 上游：任务奖励、农场收获、商店购买。下游：Events("item_changed")。
## 返回：是否入库成功。
func add(id: String, n: int = 1) -> bool:
	if n <= 0:
		return false
	if not _defs.has(id):
		push_warning("仓库：未登记物品 %s，拒收" % id)
		return false
	# 累计量按"请求量"记账：声望到上限后余额不再涨，但等级进度照常累积
	_earned[id] = int(_earned.get(id, 0)) + n
	return _add(id, n)


## 作用：消耗物品（数量不足整体失败）。
## 大白话：出库；不够就一件都不动。
## 上游：商店购买、种子消耗、炼器消耗。下游：Events("item_changed")。
## 返回：是否扣成功。
func spend(id: String, n: int = 1) -> bool:
	if n <= 0 or count(id) < n:
		return false
	_items[id] = count(id) - n
	if int(_items[id]) <= 0:
		_items.erase(id)
	Events.emit_event("item_changed", {"id": id, "count": count(id), "delta": -n})
	# 扣空后清掉所有指向它的快捷栏槽位，避免快捷栏留着已用光的东西
	if count(id) <= 0:
		for i in _hotbar.size():
			if _hotbar[i] == id:
				_hotbar[i] = ""
	return true


## 作用：多币种混合支付（原子：任一不足整体失败）。
## 大白话：太贵了买不起就一分不扣；够就一起扣。
## 上游：商店/兑换。下游：spend、Events("item_changed")。
## 返回：是否支付成功。
func pay(costs: Dictionary) -> bool:
	if costs.is_empty():
		return true
	for id in costs:
		if count(String(id)) < int(costs[id]):
			return false
	for id in costs:
		spend(String(id), int(costs[id]))
	return true


## 作用：算兑换花费（按 _lot 折算，供旧调用与兼容）。
## 大白话：换 n 个目标币要掏多少来源币；不足一手时向上取整。
## 上游：旧代码。下游：_lot。
## 返回：来源币花费（0 = 该条目不可用）。
func _exchange_cost(entry: Dictionary, n: int) -> int:
	if n <= 0:
		return 0
	var lot := _lot(entry)
	var step_from := int(lot.get("from", 1))
	var step_to := int(lot.get("to", 1))
	if step_from <= 0 or step_to <= 0:
		return 0
	var lots: int = int(ceil(float(n) / float(step_to)))
	return lots * step_from


## 作用：币种间兑换（按标准手交易，汇率由 GlobalParams 的 ECO_* 参数派生）。
## 大白话：按汇率本把 A 币整手换成 B 币；任务没解锁、额度不够、钱不够都不动账。
## 上游：商店/兑换界面、Dialogue Manager 的 .dialogue 表达式。下游：spend、add、_lot。
## 返回：是否兑换成功。
func exchange(from_id: String, to_id: String, n: int = 1) -> bool:
	_reset_daily_if_needed()
	var entry: Dictionary = _find_exchange(from_id, to_id)
	if entry.is_empty():
		push_warning("仓库：没有 %s → %s 的兑换登记" % [from_id, to_id])
		return false
	if n <= 0:
		return false
	var unlock := String(entry.get("unlock", ""))
	if unlock != "" and not _unlock_satisfied(unlock):
		return false
	var lot := _lot(entry)
	var lot_from := int(lot.get("from", 1))
	var lot_to := int(lot.get("to", 1))
	if lot_from <= 0 or lot_to <= 0:
		return false
	if n % lot_to != 0:
		push_warning("仓库：%s → %s 须按整手兑换（一手 %d 换 %d）"
			% [from_id, to_id, lot_from, lot_to])
		return false
	var lots: int = int(n / lot_to)
	var cost: int = lots * lot_from
	var key := "%s>%s" % [from_id, to_id]
	var daily_max := int(entry.get("daily_max", 0))
	if daily_max > 0:
		var used := int(_daily_used.get(key, 0))
		if used + lots > daily_max:
			push_warning("仓库：%s → %s 今日额度不足（已用 %d / %d 手）"
				% [from_id, to_id, used, daily_max])
			return false
	if not _can_hold(to_id, n):
		return false
	if not spend(from_id, cost):
		return false
	if not add(to_id, n):
		_add(from_id, cost)  # 目标不可入账则回滚来源
		return false
	_daily_used[key] = int(_daily_used.get(key, 0)) + lots
	return true


## 作用：查询某个兑换对的情况（供 UI/对话显示整手汇率与剩余手数）。
## 大白话：这行汇率开不开、一手要多少换多少、今天还能换几手。
## 上游：坊市/钱庄 UI、对话脚本。下游：_find_exchange、_lot、_unlock_satisfied。
## 返回：{"ok","from","to","step_from","step_to","daily_max","remaining"}。
func exchange_info(from_id: String, to_id: String) -> Dictionary:
	_reset_daily_if_needed()
	var out: Dictionary = {
		"ok": false,
		"from": from_id,
		"to": to_id,
		"step_from": 1,
		"step_to": 1,
		"daily_max": 0,
		"remaining": -1,
	}
	var entry: Dictionary = _find_exchange(from_id, to_id)
	if entry.is_empty():
		return out
	var unlock := String(entry.get("unlock", ""))
	out["ok"] = unlock == "" or _unlock_satisfied(unlock)
	var lot := _lot(entry)
	out["step_from"] = int(lot.get("from", 1))
	out["step_to"] = int(lot.get("to", 1))
	out["daily_max"] = int(entry.get("daily_max", 0))
	out["remaining"] = daily_remaining(from_id, to_id)
	return out


## 作用：查兑换条目。
## 大白话：汇率本里翻 from→to 那一行。
## 上游：exchange、exchange_info、daily_remaining。下游：无。
func _find_exchange(from_id: String, to_id: String) -> Dictionary:
	for e in _exchanges:
		var d: Dictionary = e
		if String(d.get("from", "")) == from_id and String(d.get("to", "")) == to_id:
			return d
	return {}


## 作用：取当前游戏天数（/root/GameTime 的 GAME_DAY）。
## 大白话：今儿是游戏里第几天；没装日晷就当第 0 天。
## 上游：_reset_daily_if_needed。下游：场景树 /root/GameTime。
## 返回：天数；节点或属性缺失时返回 0。
func _current_day() -> int:
	var loop: MainLoop = Engine.get_main_loop()
	if not (loop is SceneTree):
		return 0
	var tree := loop as SceneTree
	var root: Window = tree.root
	if root == null:
		return 0
	var gt: Node = root.get_node_or_null("GameTime")
	if gt == null:
		return 0
	var day_value: Variant = gt.get("GAME_DAY")
	if day_value == null:
		return 0
	return int(day_value)


## 作用：跨日则清空每日兑换用量。
## 大白话：过了零点，今天的兑换额度重新算。
## 上游：exchange、exchange_info、daily_remaining。下游：_current_day。
func _reset_daily_if_needed() -> void:
	var day := _current_day()
	if day == _daily_day:
		return
	_daily_used.clear()
	_daily_day = day


## 作用：查今日某兑换对还能换多少手。
## 大白话：今天这行汇率还剩几手；不存在的对或不限量返回 -1。
## 上游：UI/对话/exchange_info。下游：_reset_daily_if_needed、_find_exchange。
## 返回：剩余手数；-1 = 不限量。
func daily_remaining(from_id: String, to_id: String) -> int:
	_reset_daily_if_needed()
	var entry: Dictionary = _find_exchange(from_id, to_id)
	if entry.is_empty():
		return -1
	var daily_max := int(entry.get("daily_max", 0))
	if daily_max <= 0:
		return -1
	var used := int(_daily_used.get("%s>%s" % [from_id, to_id], 0))
	return maxi(daily_max - used, 0)


## 作用：兑换解锁条件检查（UNLOCK 任务必须已完成）。
## 大白话：任务没做完，这汇率开不了。
## 上游：exchange、exchange_info。下游：Engine 单例 QuestBridge。
func _unlock_satisfied(quest_id: String) -> bool:
	if not Engine.has_singleton("QuestBridge"):
		return false
	var qb: Object = Engine.get_singleton("QuestBridge")
	if not qb.has_method("state_of"):
		return false
	return String(qb.call("state_of", quest_id)) == "COMPLETED"


## 作用：入账前检查 CAP 上限。
## 大白话：这个币种满仓了吗。
## 上游：add/exchange。下游：无。
func _can_hold(id: String, n: int) -> bool:
	var cap := int(item_def(id).get("cap", 0))
	if cap <= 0:
		return true
	return count(id) + n <= cap


## 作用：币种/物品的角色（coin/cast/world/reputation/premium，非货币为空串）。
## 大白话：这钱属于哪一层——凡俗、修行、虚渊还是门派。
## 上游：HUD、商店开门逻辑。下游：无。
func role_of(id: String) -> String:
	return String(item_def(id).get("role", ""))


## 作用：币种绑定的世界（空串 = 两界通用）。
## 大白话：这钱只在某个世界管用。
## 上游：虚渊进出口、HUD。下游：无。
func world_of(id: String) -> String:
	return String(item_def(id).get("world", ""))


## 作用：声望币所属门派 id（非声望为空串）。
## 大白话：这份声望是哪家的。
## 上游：门派面板、门派商店。下游：无。
func faction_of(id: String) -> String:
	return String(item_def(id).get("faction", ""))


## 作用：兑换表是否已配置（供 UI 决定要不要显示兑换入口）。
## 大白话：汇率本上有没有任何一条。
## 上游：坊市/钱庄 UI。下游：无。
func has_exchange() -> bool:
	return not _exchanges.is_empty()


## 作用：返回背包基础容量（品种数上限）。
## 大白话：册子最多列几行。
## 上游：装配器/配置。下游：slots 截断、UI 分页。
func capacity() -> int:
	return _capacity


## 作用：把背包里所有「可用物」按 id 字典序填进快捷栏前 8 个空槽。
## 大白话：开局把能用的家伙先摆一排，像种子/道具。
## 上游：_ready（_grant_initial_items 之后）。
## 下游：_hotbar。
func _auto_fill_hotbar() -> void:
	var ids: Array[String] = []
	for id in _items.keys():
		if count(String(id)) <= 0:
			continue
		var def := item_def(String(id))
		if def.is_empty():
			continue
		if String(def.get("use", "")) == "":
			continue
		ids.append(String(id))
	# 不排序：保持 _items 的插入顺序，即 Config initial_items 的书写顺序
	# （开局第一个给的就是默认手持，玩家一进场就拿对了种子）
	var slot: int = 0
	for id in ids:
		if slot >= _hotbar.size():
			break
		while slot < _hotbar.size() and _hotbar[slot] != "":
			slot += 1
		if slot >= _hotbar.size():
			break
		_hotbar[slot] = id
		slot += 1


## 作用：返回背包视图（不含货币），按类型/稀有度/id 排序后截断容量。
## 大白话：把仓库里能看见的东西列成一页，钱不显示。
## 上游：UI 背包面板。下游：GameUI/HUD。
func slots() -> Array:
	var type_weight := {
		"seed": 0, "crop": 1, "material": 2, "consumable": 3,
	}
	var rarity_weight := {
		"凡品": 0, "下品": 1, "中品": 2, "上品": 3, "极品": 4,
	}
	var result: Array = []
	for id in _items.keys():
		var sid := String(id)
		if count(sid) <= 0:
			continue
		var def := item_def(sid)
		if def.is_empty():
			continue
		if String(def.get("type", "")) == "currency":
			continue
		result.append({
			"id": sid,
			"count": count(sid),
			"name": String(def.get("name", sid)),
			"type": String(def.get("type", "")),
			"rarity": String(def.get("rarity", "凡品")),
			"color": String(def.get("color", "")),
			"stack": int(def.get("stack", 1)),
		})
	result.sort_custom(func(a, b) -> bool:
		var ta: int = int(type_weight.get(a["type"], 4))
		var tb: int = int(type_weight.get(b["type"], 4))
		if ta != tb:
			return ta < tb
		var ra: int = int(rarity_weight.get(a["rarity"], 0))
		var rb: int = int(rarity_weight.get(b["rarity"], 0))
		if ra != rb:
			return ra < rb
		return String(a["id"]) < String(b["id"])
	)
	if result.size() > _capacity:
		result = result.slice(0, _capacity)
	return result


## 作用：返回背包视图条目数。
## 大白话：一页几行。
## 上游：UI 分页。下游：slots()。
func slot_count() -> int:
	return slots().size()


## 作用：返回快捷栏槽位数。
## 大白话：快捷栏固定 8 格。
## 上游：UI 快捷栏。下游：_hotbar。
func hotbar_size() -> int:
	return 8


## 作用：返回指定快捷栏槽的物品 id（越界返回空串）。
## 大白话：看看第几格放的是啥。
## 上游：UI 快捷栏。下游：_hotbar。
func hotbar_id(index: int) -> String:
	if index < 0 or index >= _hotbar.size():
		return ""
	return _hotbar[index]


## 作用：返回当前选中的快捷栏下标。
## 大白话：现在点亮的是哪一格。
## 上游：UI 快捷栏。下游：_hotbar_index。
func hotbar_index() -> int:
	return _hotbar_index


## 作用：返回当前选中槽的物品 id（空槽返回空串）。
## 大白话：手里拿着的是啥。
## 上游：UI/使用逻辑。下游：_hotbar、_hotbar_index。
func selected_item() -> String:
	if _hotbar_index < 0 or _hotbar_index >= _hotbar.size():
		return ""
	return _hotbar[_hotbar_index]


## 作用：选中某个快捷栏槽位（clamp 到合法范围）并广播变更。
## 大白话：点了第几格，就点亮它并喊一声。
## 上游：输入/UI。下游：Events("hotbar_changed")。
func select_hotbar(index: int) -> void:
	_hotbar_index = clampi(index, 0, _hotbar.size() - 1)
	Events.emit_event("hotbar_changed", {
		"index": _hotbar_index,
		"id": selected_item(),
	})


## 作用：设置某槽内容的物品 id（越界忽略）并广播变更。
## 大白话：把某格换成别的家伙，然后喊一声。
## 上游：拖拽/按键。下游：Events("hotbar_changed")。
## 作用：判断整条快捷栏是否一格物品都没有。
## 大白话：看一眼八格，是不是全空。
## 上游：交互校验/UI。下游：无。
func hotbar_is_empty() -> bool:
	for slot in _hotbar:
		if String(slot) != "":
			return false
	return true


## 作用：取当前选中槽里物品的剩余数量；选中槽为空或索引越界时返回 0。
## 大白话：手上这个家伙还剩几个。
## 上游：交互校验/UI。下游：selected_item()、count()。
func selected_count() -> int:
	var id: String = selected_item()
	if id == "":
		return 0
	return count(id)


## 作用：只从当前选中格扣物品，绝不跨格补扣；成功后按参数决定是否自动跳格。
## 大白话：用掉手里那一格的家伙；用完了就空着，除非设置里允许自动换格。
## 上游：交互逻辑（种田等）。下游：spend()、Events("hotbar_changed")。
func consume_selected(n: int = 1) -> bool:
	var id: String = selected_item()
	if id == "":
		return false
	if count(id) < n:
		return false
	if not spend(id, n):
		return false
	# 耗尽处理：仅当显式开启自动换格时，才替玩家切到下一个非空槽。
	var auto_switch: bool = false
	var gp: Node = get_node_or_null("/root/GlobalParams")
	if gp != null:
		var raw_flag: Variant = gp.get("INTERACT_AUTO_SWITCH_ON_EMPTY")
		if raw_flag != null:
			auto_switch = bool(raw_flag)
	if not auto_switch:
		return true
	if count(id) > 0:
		return true
	for i in range(_hotbar.size()):
		if i == _hotbar_index:
			continue
		if String(_hotbar[i]) == "":
			continue
		_hotbar_index = i
		Events.emit_event("hotbar_changed", {
			"index": _hotbar_index,
			"id": selected_item(),
		})
		break
	return true


func set_hotbar(index: int, item_id: String) -> void:
	if index < 0 or index >= _hotbar.size():
		return
	_hotbar[index] = item_id
	Events.emit_event("hotbar_changed", {
		"index": _hotbar_index,
		"id": selected_item(),
	})


## 作用：物品定义查询（未登记返回空表）。
## 大白话：翻某一页物品册子。
## 上游：商店/UI/测试。下游：无。
func item_def(id: String) -> Dictionary:
	var d: Variant = _defs.get(id, {})
	if d is Dictionary:
		return (d as Dictionary).duplicate(true)
	return {}


## 作用：物品显示名（未登记回显 id）。
## 大白话：把 id 翻译成人话。
## 上游：商店/UI。下游：无。
func item_name(id: String) -> String:
	return String(item_def(id).get("name", id))


## 作用：买价查询（多币种字典）。
## 大白话：这东西要花哪些币、各多少。
## 上游：商店。下游：无。
func cost_of(id: String) -> Dictionary:
	var d: Variant = item_def(id).get("price_buy", {})
	if d is Dictionary:
		return (d as Dictionary).duplicate(true)
	return {}


## 作用：卖价查询（多币种字典）。
## 大白话：这东西卖掉能换回哪些币、各多少。
## 上游：商店。下游：无。
func sell_gain(id: String) -> Dictionary:
	var d: Variant = item_def(id).get("price_sell", {})
	if d is Dictionary:
		return (d as Dictionary).duplicate(true)
	return {}


## 作用：主币种口径的买价（兼容旧调用）。
## 大白话：用灵石算这东西多少钱（混合价时只取主币种那份）。
## 上游：旧代码。下游：cost_of。
func price_buy(id: String) -> int:
	return int(cost_of(id).get(_primary, 0))


## 作用：主币种口径的卖价（兼容旧调用）。
## 大白话：用灵石算这东西卖多少。
## 上游：旧代码。下游：sell_gain。
func price_sell(id: String) -> int:
	return int(sell_gain(id).get(_primary, 0))


## 作用：是否可交易（流通币/普通物 true，功德/绑定币 false）。
## 大白话：这东西能不能进商店。
## 上游：商店。下游：无。
func is_tradable(id: String) -> bool:
	return bool(item_def(id).get("tradable", true))


## 作用：按 HUD_PRIORITY 升序返回所有货币 id。
## 大白话：界面上币种条该怎么排。
## 上游：HUD。下游：无。
func currency_ids() -> Array:
	var out: Array = []
	for id in _defs:
		var d: Dictionary = _defs[id]
		if String(d.get("type", "")) == "currency":
			out.append(id)
	out.sort_custom(func(a, b):
		return int(item_def(String(a)).get("hud_priority", 100)) \
			< int(item_def(String(b)).get("hud_priority", 100)))
	return out


## 作用：主币种 id。
## 大白话：默认拿哪种币算价。
## 上游：UI/兼容层。下游：无。
func primary_currency() -> String:
	return _primary


## 作用：内部记账（校验在调用方，受 CAP 约束，超量截断并告警）。
## 大白话：真正的入库动作，装不下的部分退回。
## 上游：_ready、add、exchange 回滚。下游：Events("item_changed")。
func _add(id: String, n: int) -> bool:
	if n <= 0:
		return false
	var cap := int(item_def(id).get("cap", 0))
	if cap > 0 and count(id) + n > cap:
		n = cap - count(id)
		if n <= 0:
			push_warning("仓库：%s 已达上限 %d" % [id, cap])
			return false
		push_warning("仓库：%s 超上限 %d，已截断" % [id, cap])
	_items[id] = count(id) + n
	Events.emit_event("item_changed", {"id": id, "count": count(id), "delta": n})
	return true
