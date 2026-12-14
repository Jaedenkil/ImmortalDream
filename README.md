# 灵枢仙梦 / ImmortalDream

Godot 4.6.3 · Forward Plus · Jolt Physics

## 目录结构

数据驱动架构：**配置表（data）** 提供数据，**模块（modules）** 读取配置，
由**框架层（core）**提供基础设施，最终在**唯一根节点（scene/main）**下展开。

```
ImmortalDream/
├─ addons/
│  └─ godot_mcp_toolkit/      第三方 MCP 插件（内部目录未展开）
├─ assets/                    全局共用资源：字体、音效、UI 图
│  ├─ fonts/                  字体（Ark Pixel 中文像素字体）
│  ├─ sounds/                 （空）
│  └─ textures/               （空）
├─ core/                      框架层：不实现任何具体玩法
│  ├─ global_params.gd        全局变量总表（autoload GlobalParams）
│  ├─ time/                   时间模块（autoload GameTime，项目里唯一的时间源）
│  ├─ config/                 （空，表加载层待用）
│  ├─ schema/                 （空，表结构定义待用）
│  ├─ module/                 （空）
│  ├─ build/                  （空）
│  ├─ event/                  （空）
│  ├─ save/                   （空）
│  └─ util/                   （空）
├─ data/                      纯配置数据
│  ├─ ui/ui_layout.gd         UI 布局总表（全部界面几何与配色，唯一来源）
│  ├─ building/               （空）
│  ├─ item/                   （空）
│  ├─ skill/                  （空）
│  ├─ character/              （空）
│  ├─ scene/                  （空）
│  └─ _index/                 （空）
├─ modules/                   玩法层：一个域一个目录
│  ├─ ui/
│  │  ├─ hud.gd               HUD 根：读表摆位 + 网格开关接线
│  │  ├─ hud_time.gd          时间显示（读 GameTime.GAME_HOUR）
│  │  └─ hud_grid_overlay.gd  网格绘制（读 GlobalParams 的网格参数）
│  ├─ building/               （空，含 builders/ 与 art/）
│  ├─ terrain/                （空）
│  ├─ weather/
│  │  └─ celestial_bodies.gd  天气天体装置（日/月轨迹，读 GameTime + Config weather 段；非装配模块）
│  └─ character/              （空）
├─ scene/                     入口场景（唯一根节点）
│  ├─ main.tscn               主场景：Main → Box / HUD / Camera3D / Sun
│  ├─ main.gd                 根脚本：目前只驱动占位立方体自转
│  └─ gui/                    （空）
├─ .godot/                    引擎缓存，已被 git 忽略
├─ .mcp.json                  MCP 服务配置
├─ AGENTS.md                  项目规则
├─ project.godot              工程配置（主场景已设为 scene/main.tscn）
├─ icon.svg                   工程图标
├─ icon.svg.import            引擎导入生成
├─ .editorconfig
├─ .gitattributes
└─ .gitignore
```

## 已注册的 autoload

| 名字 | 脚本 | 职责 |
|---|---|---|
| `GlobalParams` | `core/global_params.gd` | 全局变量：时间参数、HUD 网格开关与间距 |
| `GameTime` | `core/time/game_time.gd` | 唯一时间源：现实时间 + 游戏时间 |
| `MCPRuntimeServer` | 插件自带 | 运行时 MCP 服务 |

## 节点说明（scene/main.tscn）

```
Main (Node)                      根节点，唯一（规则 7）
├─ Box (MeshInstance3D)          占位立方体，悬在 y=1，自转
├─ HUD (CanvasLayer)             界面根，覆盖在 3D 画面上
│  ├─ GridOverlay (Control)      全屏网格绘制层（鼠标穿透）
│  ├─ GridToggle (CheckButton)   网格开关，文字「网格」
│  ├─ GridCellSize (SpinBox)     网格间距 4–128
│  ├─ time (Label)               时间显示 HH:MM
│  ├─ TimeControlToggle          时间操控开关，文字「时间操控」
│  ├─ HourSlider (HSlider)       0–24 小时拖动，直接跳时
│  └─ TimeSpeed (SpinBox)        时间流速倍率 0–20
├─ Camera3D                      相机 (0, 2, 5)，俯视 15°
├─ Sun (DirectionalLight3D)      太阳，开启阴影
├─ Ground (MeshInstance3D)       地面 20×20，位于 y=0，用来看阴影
├─ MoonA (DirectionalLight3D)    大月亮
└─ MoonB (DirectionalLight3D)    小月亮
```

| 节点 | 类型 | 脚本 | 职责 | 依赖/影响 |
|---|---|---|---|---|
| `Main` | Node | `scene/main.gd` | 场景唯一根。目前只驱动占位立方体自转；将来是配置装配入口 | 读 `$Box` |
| `Box` | MeshInstance3D | 无 | 占位立方体 1×1×1，位于 y=1，悬浮在地面上方 | 被 `Main` 每帧旋转 |
| `HUD` | CanvasLayer | `modules/ui/hud.gd` | 界面装配者：读表摆位 + 给控件接线 | 读 `data/ui/ui_layout.gd` 的 `HUD_ENTRIES`；写 `HUD_GRID_*` |
| `GridOverlay` | Control | `hud_grid_overlay.gd` | 铺满全屏画网格线，不挡鼠标 | 读 `HUD_GRID_ENABLED`、`HUD_GRID_CELL_SIZE` |
| `GridToggle` | CheckButton | 无（由 `hud.gd` 接线） | 网格开关 | 写 `HUD_GRID_ENABLED` |
| `GridCellSize` | SpinBox | 无（由 `hud.gd` 接线） | 网格间距，仅网格开启时显示 | 写 `HUD_GRID_CELL_SIZE` |
| `time` | Label | `hud_time.gd` | 显示当前游戏时间 | 读 `GameTime.GAME_HOUR` |
| `TimeControlToggle` | CheckButton | 无（由 `hud.gd` 接线） | 时间操控总开关，控制下面两个控件显隐 | 无 |
| `HourSlider` | HSlider | 无（由 `hud.gd` 接线） | 拖动即把游戏时间跳到该小时 | 调 `GameTime.set_hour()` |
| `TimeSpeed` | SpinBox | 无（由 `hud.gd` 接线） | 时间流速倍率 | 写 `TIME_SPEED_SCALE` |
| `Camera3D` | Camera3D | 无 | 观察视角，用于看立方体与地面阴影 | 无 |
| `Sun` | DirectionalLight3D | `Weather` 装置的子节点 | 白天的太阳弧线与亮度，开启阴影 | 读 `GameTime` + Config 的 `weather` 段 |
| `Ground` | MeshInstance3D | 无 | 地面平面（PlaneMesh 20×20），承接阴影 | 无 |
| `MoonA` | DirectionalLight3D | `Weather` 装置的子节点 | 大月亮，角直径 2.5° | 读 `GameTime` + Config 的 `weather` 段 |
| `MoonB` | DirectionalLight3D | `Weather` 装置的子节点 | 小月亮，角直径 0.8° | 读 `GameTime` + Config 的 `weather` 段 |

### 几点约定

- **装配四问（进 modules.json 的判据）**：①会被别的模块拉取/收发事件？②会被不同 world 档案增删替换？③有独立的参数热载/结构重建语义？④存在换实现需求？——命中任一 → 装配模块；四条全否 → **装置**（场景直挂、只吃参数，如 `Environment`、`Weather` 日月）。
- **世界模块经装配**：地形/水/植被/建筑/农场/玩家/相机/皮肤驱动由 `data/config/modules.json` 装配；日月（`Weather` 装置）、HUD、Menu 为场景直挂。
- **UI 层豁免装配**：HUD 与 Menu 是场景资产直挂（界面与场景树强绑定，不走 modules.json）——这是约定的豁免边界，不是遗漏。
- **太阳与月亮互斥**：太阳在地平线上时月亮自动熄灭并隐藏，反之亦然，交接处亮度都接近 0，不会出现两者同时亮。
- **全部 UI 几何来自 `data/ui/ui_layout.gd`**（唯一来源）：HUD 条目、背包的快捷栏/面板/栅格/详情栏、飘字位置与时长、菜单面板尺寸与控件宽度、配色与字体。
  锚点→坐标的算法只有一份：`modules/ui/ui_anchor.gd` 的 `resolve()/place()/viewport_size()`。脚本里不许再出现写死的坐标。
  `GridToggle` / `GridCellSize` 仍是早期在场景里写死锚点的例外，尚未并入表。
- **没有脚本的节点**（Box、Ground、Camera3D、两个网格控件、两个时间控件）不是遗漏：它们只是被别的模块读或写，不需要自己的脚本。
- **地面与阴影**是验证用的临时布置，不是最终美术。


## 对话 × 任务闭环（Dialogue Manager）

- `dialogue` 是第 10 个装配模块（`modules/dialogue/dialogue_module.gd`，`node_type: Node`）：注册服务 `dialogue`，`open_dialogue(路径, 起播点) -> bool` / `is_open()`；内部调 `DialogueManager.show_example_dialogue_balloon`（example balloon，layer 100，播完自毁），并把 `dialogue_started` / `dialogue_ended` 翻译成 Events。
- 任务桥：`quest_module` 在 `_ready` 注册 Engine 单例 `QuestBridge`（`_exit_tree` 注销）。`.dialogue` 表达式直接调 `QuestBridge.state_of()`（AVAILABLE/ACTIVE/READY/COMPLETED/NONE）、`QuestBridge.accept()`、`QuestBridge.deliver()`；状态合法性由 accept/deliver 内部校验，对话写错了也改不了状态机。
- 交互链：右键点老修士或 F（5 米内）→ quest 模块经服务拉 `dialogue` 开对话（无对话模块时自动退回 v0 直连状态机）。
- 对话窗口开时不暂停世界（WoW 式）：InputRouter / player / farm / quest / menu 各自懒查询 `dialogue.is_open()` 冻结鼠标、移动、种植、交互与 ESC 菜单；气泡自己吃 GUI 点击。
- 内容配置：`data/dialogue/lao_xiu_shi.dialogue`（四状态分支，`~ start` 起播）；路径三级兜底 `quests.json` 的 `DIALOGUE` → Config `quest.dialogue_path` → 模块内置默认。
- 加 NPC 对话 = 新 `.dialogue` + quests.json 一条（含 DIALOGUE 字段）→ F2，零代码。

## 货币与物品（多币种钱包）

钱不止一种，是因为凡人、修行界、虚渊各自做买卖，各自认自己的账。  
凡人收通宝，宗门收法箓，虚渊只认渊尘，门派声望各派独立。  
灵石是材料，不是钱；修行者用灵石加法力铸成法箓来付账。  
通宝和法箓不靠汇率表互兑，靠灵米卖给谁来完成兑换。  
能自由互兑的币会退化成一个，所以分层必须守住。

| 币 | id | ROLE | 谁认 | 赚法 | 花法 |
|---|---|---|---|---|---|
| 通宝 | `tongbao` | `coin` | 凡俗（凡人、杂货铺） | 卖农产品给凡人 | 凡俗杂货、种子、雇工、土地 |
| 法箓 | `falu` | `cast` | 修行界（宗门、坊市） | 铸箓、宗门任务、卖灵材给宗门 | 丹药、法器、功法、洞府 |
| 渊尘 | `yuanchen` | `world（WORLD=xu_yuan）` | 只认虚渊 | 只在虚渊赚 | 符箓强化、渊窟门票 |
| 门派声望 | `rep_<门派>` | `reputation（FACTION=门派 id）` | 各派独立 | 门派任务、捐献、除煞 | 门派商店、功法、洞府 |
| 灵石 | `lingshi` | `TYPE=material` | —— | 挖矿、任务 | 铸箓原料、布阵、炼器、修炼 |

### 设计原则
- 灵石不是货币，是材料；修行者用「法箓」（灵石+法力炼制的符箓）当钱。
- 法箓可自铸：10 灵石 + 铸箓台 + 修为门槛 → 1 法箓。铸造是货币发行口，损耗是通胀阀门。
- 币种分层即「门」：凡人铺子不收法箓，宗门不收通宝，虚渊不认外界任何钱。能自由互兑的两种币会退化成一个，是禁止的设计。
- 通宝↔法箓不靠汇率表解决，而靠商品：灵米卖给凡人得通宝、卖给宗门得法箓（溢价约三倍）。玩家「卖给谁」的选择就是兑换行为。
- 门派声望必须双计数：`earned`（历史累计，只增不减，等级按它算）与 `balance`（可花费余额，购买后减少）。否则买东西会掉等级。
- 法箓只用于支付，不用于施法；战斗用的符箓是独立物品。

### 技术事实
- 表位置：`data/config/items.json`（物品与货币唯一台账）；兑换表 `data/config/exchange.json`。
- 货币字段：`TYPE="currency"`、`ROLE`、`TRADABLE`、`CAP`（0=无上限）、`WORLD`、`FACTION`、`HUD_PRIORITY`。
- 价格写法：`PRICE_BUY: {"tongbao": 10}` 多币种字典；写裸 int 会被当主币种价（兼容糖）。
- 服务 `inventory`（第 11 个装配模块）API：`count / balance / earned / add / spend / pay(原子多币支付) / exchange / cost_of / sell_gain / item_name / item_def / item_role / role_of / world_of / faction_of / is_tradable / currency_ids / primary_currency / has_exchange`。
- 元数据查询方法实际名为：`role_of(id)`、`world_of(id)`、`faction_of(id)`、`earned(id)`、`balance(id)`。
- 主币种：Config `inventory.primary_currency` 默认 `tongbao`；开局 `inventory.initial_money` 默认 50（发通宝）。
- 事件：`item_changed {id, count, delta}`；HUD 的 `CurrencyBar` 订阅它。凡俗币（coin）与修行币（cast）恒显，其余有余额才显，CAP>0 的显示为 `×余额/上限`。
- 任务奖励：`quests.json` 的 `REWARD` 写字典，如 `{"falu": 1}`。
- 当前数值：通宝→法箓 物质锚：1 灵石卖价 10 通宝，10 灵石铸 1 法箓，故 1 法箓 ≈ 100 通宝。灵稻种子 10 通宝、赤霄花种子 15 通宝、灵米卖 6 通宝、赤霄花卖 9 通宝。
- 兑换已开通（双向，严格限额）。**比率不写在配置里，由公共参数派生**：
  `GlobalParams.ECO_FALU_BASE_TONGBAO`（法箓面值 = 100 通宝）是唯一基准，
  `ECO_EXCHANGE_SELL_RATIO`（0.9，钱庄抽成）与 `ECO_EXCHANGE_BUY_RATIO`（10.0，溢价倍数）是双向价差。
  派生结果：卖 1 法箓得 90 通宝；买 1 法箓付 1000 通宝。改基准一个数，两个方向一起动，不会漂移。
- `exchange.json` 只声明结构与限额：`FROM / TO / SPREAD(SELL|BUY) / DAILY_MAX / UNLOCK`。
  `DAILY_MAX` 计的是**手数**（一手 = 按基准派生的一笔标准兑换），按 GameTime 的 `GAME_DAY` 逐日重置。
  当前：卖法箓 3 手/日；买法箓 1 手/日且需完成 `q_rice`（引荐）。
- `exchange(from,to,n)` 的 `n` 是**目标币数量**，必须是整手的倍数；`exchange_info()` 返回 `step_from/step_to/remaining`。
- 入口：老修士对话新增 `~ fangshi` 分流（用 `Wallet` Engine 单例调用）。
- 待接：商店（对话开店）、农场播种扣种子/收获入库、作物分凡俗/灵气两类并接双渠道收购、门派系统（`factions.json`）、存档。

## 行囊（快捷栏 × 背包面板）

- 三层信息密度：货币条（HUD 右下，永不占格）→ 快捷栏（底部 8 格，只放可执行物）→ 背包面板（按 B 开）。
- 数据层：背包是**自动排布**视图（`inventory.slots()` 按 type 权重 + 品阶 + id 排序，不含货币），
  **只有快捷栏 8 格是真槽位**（`inventory._hotbar`，玩家指定，将进存档）。
- 快捷栏开局自动填充：`items.json` 里 `USE` 非空的物品按 Config `initial_items` 的插入顺序填入；
  当前是 `lingdao_seed` 在 0 号格、`chixiaohua_seed` 在 1 号格，所以一进场默认手持灵稻种子。
- **手持物语义（交互验证）**：播种只认快捷栏**当前选中格**里的物品。选中格为空 → 拒绝交互并飘字提示，
  **绝不自动改用其它格子、也绝不退回默认作物**——你选了什么就是什么，用完了必须自己换格。
  实现：`farm._resolve_plant_crop()` + `inventory.consume_selected(n)`（只扣选中格，不跨格补扣）。
  唯一例外是仓库服务整个不存在（单测环境）时才回退默认作物。
- 三个公共参数（`GlobalParams`，运行时可拧、不持久化）：
  `INTERACT_REQUIRE_HELD_ITEM`（默认 true，强制手持物语义）、
  `INTERACT_AUTO_SWITCH_ON_EMPTY`（默认 false，耗尽后**不**替玩家换格）、
  `INTERACT_TOAST_ON_DENY`（默认 true，拒绝时左上角飘字说明原因）。
  注意：**「当前选中哪一格」是玩家状态**（存在 `inventory._hotbar_index`，将来进存档），不是公共参数——
  参数放的是规则开关，状态放的是玩家进度，两者不能混，否则会出现两份真相。
- 物品被扣空时，指向它的快捷栏槽位自动清空。
- 容量按「品种」计（基础 20 格，Config `inventory.capacity`），堆叠不额外占格；后续由装备扩容。
- 尺寸（640×360）：快捷栏 8 格 24×24 间距 4（总宽 220，居中 x=210，y=328）；
  面板 340×220 居中（150,70）；页签列 x=8 宽 52；格子区 (68,26) 5×4；详情栏 (212,26) 120×160。
- 品阶边框色：凡品 `#D8C9A3` / 下品 `#8FB061` / 中品 `#527E8E` / 上品 `#7A4E86` / 极品 `#E07B3E`。
- `modules/ui/bag_panel.gd` 是场景装置（`main.tscn` 的 `Bag` CanvasLayer，layer 5），与 HUD/Menu 同属 UI 豁免层，不走装配；
  注册服务 `bag`，暴露 `is_open()` / `toggle()`。
- 事件：新增 `hotbar_changed {index, id}`；面板同时订阅 `item_changed` 与 `hotbar_changed` 做增量刷新（打开时不必重查）。
- 交互（P1 已实现）：快捷栏左键选中、**按住拖到另一格交换**、右键清空；
  背包格**按住拖到快捷栏**即放入并选中，右键直接放进当前选中的快捷栏格；悬停高亮 + 固定详情栏。
- 拾取飘字：`modules/ui/toast_layer.gd`（CanvasLayer layer 8，场景装置，服务名 `toast`）
  订阅 `item_changed`，**只在 delta > 0 时**在左上角弹一行「物品名 ×N」，停 1.2s 后淡出 0.4s，最多同屏 5 条；
  外部也可直接调 `show_text()`。
- 未做：整理按钮（自动排布天然整齐，不需要）、页签红点、乾坤袋扩容/装备扩容。

## 回归测试（gdUnit4）

框架：`addons/gdUnit4`（v6.2.3，锁定发行版，勿升级到 master 的 7.0 开发线）。
测试目录：`test/`（`test_*.gd`，`extends GdUnitTestSuite`；扫描根为 res://，导出时请把 `test/` 与 `addons/gdUnit4` 排除）。

| 套件 | 覆盖 |
|---|---|
| `test_config_loader.gd` | 默认档案装载、param 兜底、`_coerce` 各类型强转、皮肤切换与信号 |
| `test_event_bus.gd` | order 升序分发、payload 透传、失效回调跳过、重复订阅语义 |
| `test_service_registry.gd` | 登记/查询/覆盖/清空/非法登记忽略 |
| `test_settings_sanitize.gd` | choice 白名单、slider 夹紧、toggle 宽松匹配、未知项拒绝 |
| `test_inventory.gd` | 开局灵石、增减守恒、价格字典兼容、多币种原子支付、兑换汇率+手续费+解锁、CAP 截断、币种排序 |
| `test_scene_smoke.gd` | 实例化 main.tscn：11 模块齐装、服务数=13、terrain/camera 契约、默认皮肤 |

运行方式（三选一）：

1. 编辑器底部 **GdUnit4** 面板 → Run All（最常用）。
2. 菜单 **Project → Tools → GdUnit4** 打开测试列表逐个跑。
3. 命令行（headless）：
   `godot --headless --path . -s addons/gdUnit4/bin/GdUnitCmdTool.gd -a test --ignoreHeadlessMode`

维护约定：`modules.json` 模块清单变化时，`test_scene_smoke.gd` 的 `MODULE_IDS` 与 `EXPECTED_SERVICE_COUNT` 要同步改——冒烟测试会故意失败提醒你。注意：run 测试时不要同时开着一个占着 MCP 6550 端口的游戏实例。

## 第三方插件台账

已接入（全部锁定发行版，不跟 master）：

| 插件 | 版本 | 位置 | 用途 | 备注 |
|---|---|---|---|---|
| gdUnit4 | v6.2.3 | `addons/gdUnit4` | 回归测试 | 见上一节 |
| Dialogue Manager | v4.2.0 | `addons/dialogue_manager` | 分支对话（`.dialogue` 编辑器 + 运行时） | 要求 Godot 4.6+；autoload `DialogueManager` 已手动登记，插件启用时会自动尝试重复添加（同名覆盖，无害） |
| Aseprite Wizard | v9.8.0 | `addons/AsepriteWizard` | Aseprite 工程导入（贴图/精灵表/动画） | 仅编辑器导入器，无运行时开销；需要本机装 Aseprite 才能从 `.aseprite` 直接导入 |
| godot_debug_draw | godot4 分支 | `addons/zylann.debug_draw` | 运行时调试绘图（线/盒/文字，球可借 draw_mesh） | 单脚本 autoload `DebugDraw`；画相机扫掠、拾取盒、交互半径用 |
| LimboAI | v1.8.1（gdextension-4.6） | `addons/limboai` | 行为树 + 层级状态机 + 可视化调试器 | 原生二进制（全平台 bin 自带）；无 plugin.cfg，GDExtension 自注册；自定义任务/状态可用 GDScript |
| Terrain3D | v1.1.0-stable | `addons/terrain_3d` | 生产级地形系统 | GDExtension，compatibility_minimum 4.5；**与自研配置地形二选一，当前未接进 modules.json** |
| ProtonScatter | 4.0（纯 GDScript） | `addons/proton_scatter` | 程序化撒点（草/石/道具摆放） | 编辑器插件已启用；与 vegetation 自研 MultiMesh 场景互补，用不用看后续地貌需求 |

待到货清单（剩下两个都是授权/账号问题，不是技术问题）：

| 插件 | 类型 | 卡点 |
|---|---|---|
| FMOD for Godot | 原生集成 + 商业授权 | 需要 fmod.com 账号与 runtime 库，商用需订阅 |
| GodotSteam | 原生库 + Steamworks SDK | 需要 Steam AppID，上架前再接 |

不接（调研结论）：GLoot（背包——数据形状必须跟 Config 走）、Dialogic 2（已被 Dialogue Manager 取代）、Phantom Camera（相机逻辑自研已达标）、任务/存档插件（属本项目核心架构，不外购）。
