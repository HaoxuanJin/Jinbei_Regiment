# M2.5 全面升级规格书（UoC2 圆点步数与特种兵牌 × 溃军俘虏情报 × 战前部署 × 开篇过渡 × 冷峻真实 3D 战场 × 全套多视图+Blender 精修资产）

> 上位文档：[M1_5_SPEC.md](M1_5_SPEC.md)、[M2_SPEC.md](M2_SPEC.md)。本文件定义 M2.5 的全部契约与变更；**核心逻辑必须仍保持纯逻辑零 Node/Input、6 AP 统一池、纯 UoC2 有效兵力比结算（无 3D 骰子）**。

---

## 1. UoC2 圆点步数制（Pips）+ 立体圆角方形特种兵牌 + 穿插消耗

彻底替代旧的“0–100 连续兵力 + 0–10 独立压制条”，改为 **UoC2 离散步数队列（`steps: Array[Dictionary]`）**：

- 每个步数槽位结构：`{kind: &"inf"|&"mg"|&"sword"|&"eng"|&"mortar"|&"armor"|&"vehicle", state: &"active"|&"suppressed"}`（被消灭的槽位直接从 `steps` 中移除！）。
- **1 个基础圆点 ≈ 半个排（2 个班 / ~20 人）**。
- **状态与视觉**：
  - `active`：基础兵为**实心圆点 ●**；特种兵为**亮色立体高光圆角方形兵牌 ▣**（符号：机枪 `M`、炮兵/迫击炮 `●`、大刀 `⚔`、工兵 `E`、装甲/车队 `^`）。
  - `suppressed`：基础兵为**空心圆点 ○**；特种兵为**灰暗空框圆角方牌 □**。
  - 消灭：槽位移除（永久减员）。
  - **钉死（Pinned）**：`active_steps() == 0`（全部存活槽位都被压制，且 `steps.size() > 0`）。
  - **建制覆灭（Destroyed）**：`steps.size() == 0`。
- **UoC2 穿插排布与消耗顺序**（所有压制与消灭统一**从队列右端向左端**优先作用：压制优先打最右侧活跃槽位，消灭优先打最右侧槽位，恢复优先恢复最左侧被压制槽位）：
  - **第一关我方 4 支初始部队（`data/roster_default.json` & `data/units.json`）**：
    1. `一营一连`（步兵连，`can_drag: true`）：`[inf, inf, mg, inf, inf]`（5 点：4 步兵 + 1 居中 `[M]` 机枪班，解锁 `mg_suppress`）
    2. `一营二连`（步兵连，`can_drag: true`）：`[inf, inf, eng, inf, inf]`（5 点：4 步兵 + 1 居中 `[E]` 工兵班，解锁 `sabotage_road` 与对炮楼爆破 `+3` 偏移）
    3. `大刀突击连`（突击连，`can_drag: false`）：`[inf, inf, sword, inf, sword]`（5 点：3 步兵 + 2 靠前穿插 `[⚔]` 大刀突击班，解锁强力 `melee` 白刃亮剑）
    4. `团属重火力排`（支援排，`can_drag: false`）：`[mg, inf, mortar, inf]`（4 点：2 步兵 + `[M]` 重机枪 + `[●]` 迫击炮/掷弹筒，解锁 `mg_suppress` 与曲射 `grenadier`）
  - **敌方步数配置**：
    - `jp_truck_gun` / `jp_truck_supply`：`[vehicle, vehicle, vehicle]`（3 点）
    - `jp_sidecar`：`[armor, vehicle]`（2 点）
    - `jp_escort_squad` / `jp_motor_squad`：`[inf, inf, mortar, inf]`（4 点，含 1 掷弹筒 `[●]`）
    - `jp_blockhouse`：`[mg, inf, mg, inf]`（4 点，双机枪 `[M]`，高防御）
- **特种技能解锁规则**：单位仅当队列中至少存在 **1 个 `active` 的对应特种兵牌**时，才可使用对应专属技能（`mg` → `mg_suppress`、`sword` → 强力白刃加成、`eng` → `sabotage_road` & 爆破炮楼 `+3` 偏移、`mortar` → 曲射 `grenadier`）。若特种兵牌被打成空心（压制），当回合该专属技能临时锁定！
- **与纯 UoC2 有效兵力比结算的衔接**：
  - `effective_strength() = Σ(每个 active 槽位的战力值)`（如 `inf=1.0, mg=1.35, sword=1.25, eng=1.1, mortar=1.3, armor=1.2, vehicle=0.8`）；
  - 战斗结果直接输出 **`steps_killed: int`**（消灭几个圆点）与 **`steps_suppressed: int`**（把几个活跃圆点打成空心）：
    - 低/中等优势优先打出压制（1–2 个空心）与少量消灭（0–1）；
    - 高优势/白刃/侧背/重创打出 1–2 个消灭 + 1–2 个压制；
    - 围歼（Shatter）额外消灭 1 个圆点并压制全部剩余槽位！
  - 回合末恢复：每单位自然恢复 `1` 个空心→实心（若上回合待命休整 ≥2 AP 额外恢复 `1` 个，连长 `steady` 词条额外恢复 `1` 个）。
  - 兼容字段：`UnitState.strength` / `start_strength` 可映射为 `steps.size() * 20`（展示约略人数），`suppression` 映射为被压制步数，确保结算报告与旧接口清晰兼容。

---

## 2. 溃军与俘虏系统（Stragglers & POWs · 预留战争迷雾情报接口）

- **数据结构**：`BattleState.stragglers: Dictionary`（`id -> {id, faction: &"enemy"|&"player", hex: Vector2i, steps: int, source_unit: StringName}`）；`BattleState.pows_captured: int`、`BattleState.stragglers_rallied: int`、`BattleState.intel_reveals: Array[Dictionary]`（预留给未来战争迷雾：`{source, round, kind, target_units, hexes, summary}`）。
- **生成规则**：
  - 当单位损失 ≥1 个圆点（`steps_killed > 0`）时，按概率（默认敌 35%、我 25%；围歼/冲锋号时敌 70%）在相邻可通行空格生成 1 个对应阵营的溃兵标记（`steps: 1`）。若无合法相邻空格（敌被 ZOC 彻底围死），敌方溃兵**直接就地生擒为俘虏**！
- **移动与生擒/收拢规则**：
  - 每回合结束时，敌方溃兵自动向地图东缘（安全区）移动 1 格；我方失散兵自动向西北撤离区移动 1 格（出东缘 = 敌溃兵逃脱；踏入撤离区 = 我方失散兵安全归建）。
  - 任意我方单位**踩上或相邻（距离 ≤1）**敌方溃兵（移动结束时自动判定，0 AP），立即**生擒俘虏**：
    - `pows_captured += 1`，该单位弹药 `+1`；
    - 触发**战地审讯情报**（写入 `intel_reveals` 并派发 `pow_captured{unit, hex, pows_total, intel}` 事件）：当前无迷雾阶段立刻生效 **警戒 -1 + 揭示增援精确到达回合与编成 + 标记最近敌军弱点（对其下一次攻击 +1 偏移）**！
  - 我方单位踩上或相邻我方失散兵 → 自动**收拢归建**（`stragglers_rallied += 1`，发 `straggler_rallied{unit, hex}`，战后结算减少永死损失）。
- 结算报告 `BattleSettlementReport` 新增字段：`pows_captured: int`、`stragglers_rallied: int`、`intel_reveals: Array[Dictionary]`。

---

## 3. 战前部署阶段（Pre-Battle Deployment Phase）

- `BattleSim.create(...)` 新增可选参数 `start_in_deployment: bool = true`（测试/autobattle 可传 `false` 保持直接开打，正式游戏传 `true` 进入 `phase = &"deployment"`）。
- 部署阶段专用命令（仅 `phase == &"deployment"` 合法）：
  - `{type: "deploy_move", unit: StringName, to: Vector2i}`：将我方单位移至 `player_deploy` 内任一空格，或与目标格友军**一键互换位置**；
  - `{type: "deploy_face", unit: StringName, facing: int}`：旋转我方单位初始朝向；
  - `{type: "start_battle"}`：结束部署，派发 `battle_started{}` 与 `round_started{round: 1}`，切入 `phase = &"player"`。
- 关卡 `l01_convoy_ambush.json` 的 `player_deploy` 扩充至 **7–8 个**北侧暗沟/高粱伏击格，让玩家有真正的排兵布阵选择。
- `view` 部署期 UI：高亮绿色伏击部署区、绘制车队预计路线虚线箭头、显示炮楼正面射界扇形、悬停部署格实时预览视线与隐蔽性、右侧敌情简报卡 + 底部醒目「伏击就绪 · 开始行动」按钮。

---

## 4. 游戏启动开篇过渡（Intro Sequence）与关卡选择流

- `project.godot` 主场景改为 `res://scenes/intro.tscn`（纯黑底 + 胶片微噪点 + 4 段 1939 晋西北历史氛围宋体字幕缓入缓出 + 低沉风声/电报滴答程序化音效 + 任意键/点击跳过当前段、右下角「跳过」直达主标题）。
- 主标题（`res://scenes/title.tscn`）：冷峻真实 3D 战场背景缓镜 + 「开始战役 / 设置 / 退出」。
- 关卡选择/作战简报弹窗（在标题页点「开始战役」打开，不直接跳过简报）：展示第一关《伏击日军公路运输队与拔除炮楼》任务简报、主次目标、敌我编成与特种兵牌预览、随机种子输入框 → 点「率部出击」进入战前部署阶段！

---

## 5. 冷峻真实 3D 战场转型 + 多兵人战术班组（`view` 重点）

彻底告别“暖黄窑洞木桌 + 六角积木柱 + 单人雕塑”：
1. **去掉木桌、窑洞壳与棋子厚底座**：
   - 战场改为**连续起伏的真实 3D 地形网格**（由 `HexBoard` 生成平滑连续的高度图地表网格，融合干裂黄土/碎石路/泥泞车辙/枯草/焦土/暗沟河谷，周边延伸太行山荒凉远山剪影天际线，不再是分离的六角积木柱！）；
   - 六角战术网格改为**极淡贴地网格投影线**（平时若隐若现，选中/移动/瞄准时高亮对应战术格）；
   - 棋子彻底**去掉厚木铜圆底座**，改为**极细贴地战术光环 + 朝向微标**。
2. **华北秋冬冷峻战地光影**：
   - 阴冷秋暮低角度侧逆日光（微冷白/淡灰金）+ 冷灰蓝阴影 + 体积雾/低空尘霾（`Fog` / `VolumetricFog`）+ ACES Filmic 低饱和高对比电影感；
   - 高饱和色留给枪口焰、爆炸火光、燃烧残骸的持久黑烟柱与战术预警线。
3. **步兵多兵人战术班组（与圆点步数 1:1 联动）**：
   - 每个步兵连/突击连/敌军步兵分队按其当前 `steps` 槽位，在六角格内真实分散摆放 **3–5 名写实比例士兵**（特种 `[M]`/`[●]` 槽位对应重机枪手/掷弹筒手模型！）；
   - **活跃步数** = 站立/持枪冲锋姿态；**被压制（空心圆点）** = 压低身姿蹲伏/伏地躲掩体；**阵亡（圆点消失）** = 士兵倒地留痕 + 烟尘！
   - 车辆、火炮、炮楼为真实比例单模型（无底座，轮子/地基直接扎实踩在地面上）。
4. **UoC2 圆点 + 立体圆角方形兵牌悬浮铭牌**：
   - 每个单位上方绘制清晰的 **UoC2 风格圆点 + 带高光斜面的圆角方形特种兵牌**（`M`/`●`/`⚔`/`E`/`^`），实心/空心一目了然。

---

## 6. 全套 10 件 3D 资产升级（四视图概念图 → Tripo v3 多视图 → Blender 4.2 精修，`content` 负责）

- 升级 `tools/tripo_pipeline.py`（或新增 `tools/tripo_multiview_pipeline.py` + `tools/blender_refine.py`）支持：
  1. 2×2 正交四视图白缝自动切片 → 上传 `POST /v3/files` → `POST /v3/generation/multiview-to-model`（`pbr: true`, `texture_quality: "detailed"`）；
  2. 调用本机 `C:\Program Files\Blender Foundation\Blender 4.2\blender.exe --background --python tools/blender_refine.py` 自动合点去缝、法线校正、10k–14k 减面、哑光做旧粗糙度重映射、**将贴图压至 1024px JPEG/WebP（单文件目标 2.5–5 MB）**、导出无量化/无 Draco 标准 `.glb`；
  3. 首批 10 件全部用新管线重做并归档至 `assets/models/tripo/<slug>/<slug>.glb` 与 `manifest.json`（其中 `jp_supply_truck` 可直接复用已生成的 `C:\Users\Haoxuan\.gemini\antigravity\brain\c8f3160a-3556-40b6-843d-f0807edf08da\poc_tripo\raw_multiview.glb` 经 Blender 压缩贴图后入库！其余 9 件生成 2×2 四视图概念图后并发跑 Tripo 多视图 + Blender 精修）。

---

## 7. M2.5 验收标准
1. 全部 10 件多视图+Blender 精修 `.glb` 归档有效，单文件 ≤8 MB，`Godot --headless --import` 退出码 0 零报错。
2. `tests/run_tests.gd` 全过（新增圆点步数/特种穿插消耗/特种压制锁技/溃军移动与生擒情报/战前部署阶段全部单测）。
3. `tests/autobattle/run_autobattle.gd -- --seeds 50`：有胜有败、0 死锁、0 脚本错误、确定性复现。
4. 1600×900 实机截图覆盖：黑屏开篇字幕、主标题与作战简报选关、战前部署（伏击区+车队路线+视线预览）、冷峻连续真实 3D 战场全图、近景多兵人班组与圆点/圆角方牌铭牌、溃军生擒情报与 UoC2 预览、结算画面，由 `verifier` 逐张验收通过。
