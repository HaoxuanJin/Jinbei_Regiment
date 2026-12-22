# M1 开工规格书（访谈定稿）

> 上位文档：[GDD_JINBEI_REGIMENT.md](GDD_JINBEI_REGIMENT.md)。本文件是 M1 所有 swarm 成员的**唯一共同契约**。数值均为初值，可由 autobattle 调参，但**结构/接口/事件名改动必须先在 board 上 @coordinator 并获准**。

## 0. 环境与约定

- 工程根：`c:\Users\Haoxuan\Desktop\WWII\jinbei_independent_regiment`（`project.godot` 在此；git 仓库根也在此）。
- Godot：`C:\Users\Haoxuan\Downloads\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe`（下称 `$GODOT`；命令行/headless 一律用这个 console 版）。
  - 导入检查：`& $GODOT --headless --path . --import`
  - 单元测试：`& $GODOT --headless --path . -s res://tests/run_tests.gd`（退出码 0 = 全过）
  - 自动对战：`& $GODOT --headless --path . -s res://tests/autobattle/run_autobattle.gd -- --seeds 50`
  - 截图：`& $GODOT --path . res://tools/screenshot.tscn -- --out screenshots/xxx.png`（非 headless，由 view 提供）
- 语言：**静态类型 GDScript**（所有变量/参数/返回值加类型），4 空格→用 Tab（Godot 默认）缩进。UI 文案全中文。
- `core_sim/` **纯逻辑**：只允许继承 `RefCounted`/`Object`，禁止引用 `Node`、场景、`Input`、渲染 API；所有随机数只能走 `SimRng`（种子可复现）。
- 表现层只通过 `BattleSim` 公共 API + 事件队列与逻辑交互，**禁止直接改 `BattleState` 字段**。
- Git：每个成员只 `git add` 自己拥有的路径再 commit（消息前缀 `[sim]` `[ai]` `[content]` `[view]`）；遇到 `index.lock` 稍等重试。不 push。

## 1. 目录与所有权（谁写谁负责，其他人只读）

| 路径 | 所有者 | 内容 |
|---|---|---|
| `core_sim/`（除 `ai/`、`meta/`） | **sim** | 六角格、地图、寻路、ZOC、视线、2d6 骰盘、战斗结算、单位/指令、拖拽撤离、回合时钟/警戒/增援调度、目标、关卡加载、`BattleSim` API、数据契约 |
| `core_sim/ai/` | **ai** | 日军 AI（效用评分）、车队行进、增援入场行为；脚本化玩家 bot |
| `tests/run_tests.gd`、`tests/unit/` | **sim**（ai/content 可在 `tests/unit/` 加自己模块的 `test_*.gd`） | 零依赖测试运行器 |
| `tests/autobattle/` | **ai** | N 种子自动对战（可胜、可败、无死锁） |
| `data/` | **content** | 地形表、单位模板、指令骰表、关卡 JSON、姓名库/出身/词条、掉落表 |
| `core_sim/meta/` | **content** | 连长程序化生成器、掉落表抽取器（纯逻辑，用 `SimRng`） |
| `audio/` | **content** | 程序化合成音效（枪声/骰子/冲锋号/爆炸）+ `AudioBank` 播放接口 |
| `project.godot`、`scenes/`、`view/`、`ui/`、`tools/screenshot.*` | **view** | 3D 窑洞指挥桌、地形块、微缩棋子、相机、3D 骰子、火光、HUD、标题/设置、结算画面 |
| `docs/` | coordinator | 规格 |

## 2. 关卡《伏击日军公路运输队与拔除炮楼》

- 地图 **14 列 × 10 行**，**尖顶（pointy-top）六角**，1 格 ≈ 100 m。存储用 axial `Vector2i(q, r)`；JSON 中按 odd-r offset 行列书写（`HexUtil.offset_to_axial` / `axial_to_offset` 由 sim 提供）。
- 地形（`data/terrain.json`，code → 属性）：

| code | 名称 | 移动消耗 | 掩护修正(被打方) | 阻挡视线 | 隐蔽(可伏击) | 备注 |
|---|---|---|---|---|---|---|
| `L` | 黄土塬地 | 1 | 0 | 否 | 否 | |
| `S` | 高粱地 | 2 | -1 | 是（可看进不可看穿） | 是 | |
| `G` | 暗沟河谷 | 2 | -2 | 否 | 是 | 高程 -1 |
| `V` | 土坯村院 | 2 | -2 | 是 | 是 | |
| `H` | 高地 | 2 | -1 | 否 | 否 | 高程 +1：俯射 +1，可越过 S/V 看 |
| `R` | 公路 | 1（沿路 0.5） | 0 | 否 | 否 | 车队只走公路 |
| `B` | 砖石炮楼 | 不可进入（摧毁后变 `V`） | -3 | 是 | 否 | |
| `W` | 河/陡崖 | 不可通行 | — | 否 | — | |

- 布局意图：公路自东向西横贯地图中部偏南（敌车队从**西**入、往**东**出图），公路北侧是沟壑/高粱地（伏击阵地），东段公路旁有高地上的砖石炮楼（交叉火力覆盖公路东段），西北角为山区**撤离区**（4～6 格，高亮）。玩家部署区在北侧沟壑一带。
- 我方（来自 `BaseSupportContext`，M1 用默认构造）：`一营一连`（步兵连，兵力 80）、`一营二连`（步兵连，75）、`大刀突击连`（70，白刃加成，**不可拖拽**）、`重机枪排`（30，机枪压制，**不可拖拽**、白刃弱）。每个连/排配一名程序化连长。
- 敌方：车队 = 2 辆卡车（`truck_gun` 载九二式步兵炮、`truck_supply` 载粮弹）+ 1 辆边三轮摩托机枪；护卫步兵分队 ×1（兵力 40，带掷弹筒）；炮楼守备（静态单位，兵力 40，机枪，掩护 -3）；增援 1 波（摩托化步兵分队 ×2，从东端公路入场）。
- 车队行为：未被惊动时每个敌方阶段沿公路东进；**车队任一单位从东边缘出图 = 主目标失败**。一旦警戒 ≥ 1（我方首次开火或被发现）车队停车下车应战。
- 目标：
  - **主目标**：歼灭车队并缴获九二式步兵炮——`truck_gun` 被击毁/乘员歼灭后原地生成重型资产「九二式步兵炮」，由**步兵连**拖至撤离区撤出即完成。主目标完成后撤离区开放（之前只能进入不能撤）。
  - 次要：拔除炮楼（摧毁后：警戒每回合自增停止，炮楼射界消失，掉落轻型「密码本」）；`truck_supply` 摧毁后生成 2 箱重型「粮弹箱」（步兵连拖拽撤出各算 1 箱）。
- 时间：回合上限 **14**；增援基准第 **9** 回合入场，提前 **3** 回合预警（高亮入口格 + 兵种）。警戒每过一个阈值（4 / 8 / 12），增援提前 1 回合（不早于第 5 回合，预警最少提前 2 回合）。第 14 回合结束时仍在图上的我方单位 → **被合围**：建制覆灭，连长 50/50 判定 壮烈牺牲 / 重伤被俘。

## 3. 核心规则

### 3.1 回合
IGOUGO：`玩家阶段`（我方每单位 **2 AP**，任意顺序激活、可交替）→ `敌方阶段`（AI 依次行动）→ `回合结束`（压制恢复、警戒/增援结算、回合 +1）。玩家点「结束回合」进入敌方阶段。

### 3.2 单位三维槽
- `strength` 建制兵力（0 即覆灭）；`firepower = ceili(strength / 20.0)`。
- `suppression` 压制 0～10；≥10 → **【钉死 Pinned】**：当回合不能移动/撤离/拖拽/开始拖拽，只能佯攻或原地待命；我方回合结束时压制 -3（连长词条可改），降到 <10 解除钉死（下个回合生效）。
- `ammo` 弹药点：步兵连 6、大刀连 4、机枪排 8；敌军 99。为 0 时只能白刃。**歼灭敌单位当场 +2 弹药**（上限为初始值+2）。
- 其他：`veterancy`(0～3)、`commander`、`can_drag`、`tags`（`infantry_company`/`sword`/`mg`/`vehicle`/`static`/`enemy_inf`...）。

### 3.3 移动 / ZOC / 拖拽
- **移动** 1 AP：移动力 MP 内按地形消耗走（步兵连 4、大刀连 4、机枪排 3；摩托 6、卡车沿路 4）。
- **ZOC**：进入敌方单位相邻格必须停下；同回合不能从一个敌 ZOC 格直接移入另一个敌 ZOC 格（可离开 ZOC 退到非 ZOC 格）。车辆/炮楼也有 ZOC。
- **拖拽**：步兵连（`can_drag`）在资产同格或相邻格花 1 AP「挂钩拖拽」→ 进入【拖拽护送】：资产随单位移动；MP 减半（向下取整，最少 1），不能发动白刃、机枪压制、精准齐射，只能佯攻；1 AP「放下」。被钉死不能移动（资产原地不动）。单位覆灭时资产掉在原地。
- **轻型战利品**（密码本、药品、轻武器）：任意我方单位进入该格自动拾取（0 AP）。
- **撤离** 1 AP：单位在撤离区且撤离区已开放 → 离开地图记为「已撤出」（携带的资产/战利品随之结算）。全部我方单位撤出/覆灭 → 战斗结束；玩家也可在主目标完成后选择「全军撤离」，此时撤离区内单位撤出、区外单位按被合围处理（需二次确认）。

### 3.4 指令与 2d6 骰盘
所有攻击：`total = 2d6 + Σ修正`，查该指令的**区间表**得出结果档；**自然 12 必为大成功，自然 2 必为未命中**。预览显示每条修正明细及各档概率（精确枚举 36 种组合）。

| 指令 id | 名称 | AP | 耗弹 | 射程 | 限制 | 警戒+ |
|---|---|---|---|---|---|---|
| `feint` | 佯攻牵制 | 1 | 1 | 3 | — | +1 |
| `volley` | 精准齐射 | 2 | 2 | 3 | 非拖拽 | +2 |
| `mg_suppress` | 机枪压制 | 2 | 2 | 5 | 仅 `mg`，非拖拽 | +3 |
| `ambush` | 沟壑奇袭 | 2 | 1 | 2 | 自身在隐蔽地形 且 本单位本局尚未开火（伏击隐蔽状态） | +1 |
| `melee` | 手榴弹突袭+白刃 | 2 | 0 | 1（相邻） | 非拖拽、非钉死 | +1 |
| `move` / `drag_attach` / `drag_release` / `extract` / `hold` | 移动/挂钩/放下/撤离/待命 | 1/1/1/1/全部 | 0 | — | — | 0 |

默认区间表（`data/orders.json`，可调）：`≤4 未命中` / `5–6 压制` / `7–9 命中` / `10–11 重创` / `≥12 大成功`。每档效果 = `damage_mult × firepower` 兵力损失 + `supp` 压制（示例：压制档 0×/+3；命中 2×/+2；重创 4×/+4；大成功 6×/+6，且**冲锋号震慑**：目标相邻的所有其他敌单位 +3 压制）。佯攻：伤害系数减半、压制 +2；机枪压制：伤害系数减半、压制 ×1.5；白刃：伤害系数 ×1.5、对方也承受反击（目标 firepower 的命中档伤害）。

修正（`AttackPreview.modifiers` 每条 `{label, value}`）：目标地形掩护（表中）；高地俯射 +1；多面夹击（目标相邻的其他我方单位数，每个 +1，最多 +2）；伏击隐蔽首击 +2（`ambush` 或隐蔽状态下首次任何攻击）；攻击方被压制 ≥5 −1；拖拽中 −1；连长词条（如「白刃」melee +1、「神枪手」volley +1、「夜老虎」ambush +1）；老兵度 veterancy ≥2 +1；**日军精度 +1**（敌方攻击固定加）；大刀连 melee +2；射程超过一半 −1。白刃不吃掩护修正但对炮楼 −1。

### 3.5 视线
六角直线（`HexUtil.line`，取中心线、边上平局取两侧都不阻挡才算通）；中间格（不含首尾）为阻挡地形则不通；攻击方或目标在高地时忽略中间的 `S`/`V`（`B` 仍阻挡）。M1 **无战争迷雾**（全图可见），视线只决定能否射击。

### 3.6 警戒与增援
`alert` 从 0 起：指令附带警戒值；炮楼存活且警戒 ≥1 时每回合结束 +1。阈值 4/8/12 按 §2 提前增援。增援预警事件包含 `arrive_round`、`entry_hexes`、`composition`。

## 4. 代码契约（sim 实现，其他人据此并行开发）

```gdscript
# core_sim/battle_sim.gd
class_name BattleSim extends RefCounted
static func create(level: Dictionary, ctx: BaseSupportContext, seed: int) -> BattleSim
func get_state() -> BattleState                 # 只读使用
func get_unit_ids(faction: StringName) -> Array[StringName]   # &"player" / &"enemy"
func get_reachable(unit_id: StringName) -> Dictionary          # Vector2i -> float 消耗
func get_legal_orders(unit_id: StringName) -> Array[Dictionary] # [{order, ap, valid_targets:[Vector2i]...}]
func preview_attack(unit_id: StringName, order: StringName, target_id: StringName) -> AttackPreview
func execute(cmd: Dictionary) -> Array[Dictionary]  # 返回本次产生的事件；非法命令返回 [{type:"command_rejected", reason}]
func end_player_phase() -> Array[Dictionary]        # 跑敌方阶段(调用 EnemyAI)+回合结束，返回全部事件
func is_over() -> bool
func build_settlement_report() -> BattleSettlementReport
```

- 命令：`{type:"move", unit, to:Vector2i}`、`{type:"attack", unit, order, target}`、`{type:"drag_attach", unit, asset}`、`{type:"drag_release", unit}`、`{type:"extract", unit}`、`{type:"hold", unit}`、`{type:"withdraw_all"}`（全军撤离）。敌方阶段 AI 使用同一 `execute`。
- `EnemyAI`（ai 实现）：`core_sim/ai/enemy_ai.gd`：`class_name EnemyAI`，`static func take_turn(sim: BattleSim) -> void`（内部调用 `sim.execute`）。sim 在 ai 未就绪前用一个"原地待命"桩。
- `PlayerBot`（ai 实现，仅测试用）：`static func play_phase(sim: BattleSim, style: StringName) -> void`（`&"careful"`/`&"greedy"`/`&"reckless"`）。
- **事件**（全部为 Dictionary，`type` 必填；view 顺序播放）：
  `round_started{round}`、`phase_changed{phase}`、`unit_moved{unit, path:Array[Vector2i]}`、`attack_resolved{attacker, target, order, dice:[d1,d2], modifier, total, band, damage, suppression, splash:[{unit, suppression}], counter_damage}`、`unit_damaged{unit, strength}`、`unit_suppressed{unit, suppression, pinned}`、`unit_destroyed{unit, cause}`、`ammo_changed{unit, ammo}`、`asset_spawned{asset, kind, hex}`、`loot_picked{unit, item}`、`drag_started{unit, asset}`、`drag_stopped{unit, asset}`、`unit_extracted{unit, carried:[...]}`、`alert_changed{alert}`、`reinforcement_warning{arrive_round, entry_hexes, composition}`、`reinforcement_arrived{units}`、`convoy_alerted{}`、`objective_updated{id, state}`、`extraction_opened{}`、`unit_encircled{unit, fate}`、`battle_ended{result}`（`victory`/`partial`/`defeat`）、`command_rejected{reason}`、`unit_exited{unit}`（车队出东缘）、`terrain_changed{hex, code}`（炮楼 B→V）。
- 胜负（board #11 批准）：victory = 主目标完成；partial = 主目标未完成但有次要进展（炮楼被拔或 ≥1 粮弹箱撤出）；defeat = 其余。车队出图导致主目标失败时同样开放撤离区。
- `AttackPreview`：`dice_needed`、`modifiers:Array[{label,value}]`、`total_modifier`、`bands:Array[{band, label, min_total, probability, damage, suppression}]`、`ammo_cost`、`ap_cost`、`valid:bool`、`reason`。
- `HexUtil`（静态）：`neighbors`、`distance`、`line`、`axial_to_offset`、`offset_to_axial`、`to_world(hex, size:=1.0) -> Vector3`（pointy-top，XZ 平面）、`from_world(pos, size) -> Vector2i`。
- `SimRng`：包装 `RandomNumberGenerator`，`roll_2d6() -> Array[int]`、`randi_range`、`randf`，状态可序列化。

### 4.1 数据契约（`core_sim/contracts/`，typed + `to_dict()/from_dict()` + JSON 往返测试）
- `BaseSupportContext`：`units:Array[UnitLoadout]`（`id, name, template, strength, veterancy, ammo, commander:Dictionary`）、`supplies:Dictionary`、`alert_modifier:int`、`static func make_default(rng) -> BaseSupportContext`（M1 默认四个单位 + 调 `CommanderGenerator`）。
- `BattleSettlementReport`：`result`、`rounds_used`、`units:Array[{id, name, start_strength, end_strength, status(extracted/destroyed/encircled), commander_fate(alive/kia/captured)}]`、`assets_extracted`、`loot`（轻型战利品 + 掉落装备）、`objectives:Dictionary`、`alert_peak`、`events:Array`（精简战斗日志）。结束时写入 `user://reports/battle_<timestamp>.json`。

### 4.2 关卡 JSON（content 写，sim 的 `LevelLoader` 读）
`data/levels/l01_convoy_ambush.json`：`{id, name, width:14, height:10, terrain:[10 个长度 14 的字符串], elevation_overrides?, player_deploy:[[col,row]...], extraction:[[col,row]...], turn_limit, reinforcement:{base_round, warn_ahead, thresholds, entry:[[col,row]], composition:[template ids]}, enemies:[{id, template, at:[col,row], role:"convoy"|"escort"|"static"}], convoy_route:[[col,row]...], loot:[{item, at:[col,row]}], objectives:[...]}`。单位模板在 `data/units.json`（`template id → name, tags, strength, mp, ammo, can_drag, orders:[...]`）。

### 4.3 连长与掉落（content，`core_sim/meta/`）
- `CommanderGenerator.generate(rng: SimRng, unit_tags) -> Dictionary`：`{name, origin(出身履历一句话), traits:[{id, label, desc, modifiers:{order_id:+n}|special}]}`。姓名库原创，禁止使用任何影视/小说专有人名（如《亮剑》角色）。
- `LootTable.roll(rng, enemy_template) -> Array`：三八式步枪、歪把子轻机枪、掷弹筒、电台、佐官刀、药品等，M1 只进结算。

## 5. 表现层要求（view）
- 3D 窑洞指挥桌：木桌、马灯暖光、窑洞拱壁暗背景；地形为**带厚度的程序化低多边形六角块**（不同地形不同高度/颜色/装饰：高粱秆、土坯房盒子、砖石炮楼、公路车辙）。
- 微缩棋子：圆形底座 + 程序化图元拼装（士兵小人/卡车/摩托/炮），底座颜色区分阵营，小旗显示番号；拖拽时资产跟随连线。
- 相机：右键/中键拖动平移、滚轮缩放、Q/E 或拖动旋转；点击选择单位 → 高亮可达格（蓝）、可攻击目标（红）、ZOC（虚线/橙）。
- **3D 掷骰**：两颗骰子落桌弹跳后停在 sim 预掷结果对应的面（确定性动画，可加速/跳过）。
- 火光/曳光、爆炸粒子；大成功「冲锋号震慑」专属特效 + 音效。
- 中文 HUD：单位卡（兵力/压制/弹药/AP/连长与词条）、指令栏、**骰盘预览面板**（修正明细 + 各档概率条）、回合/警戒时钟与增援预警、目标面板、战报日志。
- 标题界面（开始战斗/设置/退出）、设置（音量、动画速度、窗口模式）、结算界面（读 `BattleSettlementReport`）。
- `tools/screenshot.tscn`：加载战斗场景、可选执行若干脚本化步骤后截图保存，供 verifier 视觉检查。

## 6. 完成标准（Definition of Done）
1. `--import` 无错误/无脚本解析错误。
2. `run_tests.gd` 全过：六角数学、寻路、ZOC、视线、2d6 概率枚举、修正、拖拽、撤离、增援时钟、警戒阈值、数据契约 JSON 往返、连长生成、掉落。
3. autobattle 50 种子：存在胜利、存在失败、0 死锁/0 脚本错误、每局 ≤14 回合结束。
4. 鼠标完整打通一局：伏击 → 歼灭车队 → 缴获步兵炮 → 步兵连拖拽 → 撤离 → 结算画面，有截图证据。
