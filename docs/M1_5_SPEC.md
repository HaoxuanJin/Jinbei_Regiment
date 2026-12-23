# M1.5 升级规格书（6 AP 统一池 + 纯 UoC2 有效兵力比结算 + 战术深度 + 提示/交互/打击感）

> 继承 [M1_SPEC.md](M1_SPEC.md) 的工程结构、目录所有权、纯逻辑隔离与测试纪律。本文档定义 M1 → M1.5 的**全部增量与变更契约**。所有成员先完整读本文件再动工；接口若须调整，先在 board 上 `@coordinator` 获准。

## 1. 6 AP 统一行动点池（合并原 AP 与 MP）

取消独立的 `mp` 概念，所有移动与战术行动统一消耗 `ap`（允许 0.5 步长 `float`，展示为 `ap / max_ap`）：

- **初始 AP 上限（`max_ap`）**：
  - 我方步兵连 / 大刀连 / 重机枪排：**6.0 AP**（拖拽重型资产时上限降为 **4.0 AP**）。
  - 敌方护卫步兵 / 摩托化步兵 / 炮楼：**6.0 AP**（炮楼不可移动）。
  - 敌方卡车 / 边三轮摩托：**8.0 AP**（车队未惊动时每敌方阶段最多沿路前进 `convoy_speed` 格）。
- **移动消耗（逐格扣 AP，走完后仍可用剩余 AP 继续移动或开火/架警戒）**：
  - `L` 黄土塬地：**1.0 AP**
  - `R` 公路：**1.0 AP**（从 `R` 走到相邻 `R`：**0.5 AP**）
  - `S` 高粱地 / `V` 土坯村院 / `H` 高地：**2.0 AP**
  - `G` 暗沟河谷：**2.0 AP**（从 `G` 走到相邻 `G`：**1.0 AP**，我方沿沟穿插）
  - `R_BROKEN` 被破坏公路 / 含车辆残骸的公路：车辆不可进入；步兵 1.5 AP（且提供 -1 临时掩护）。
  - **ZOC 规则**：进入敌方 ZOC 格时必须停下（不清空剩余 AP，只是本次移动不能继续穿行；同一回合不能从敌 ZOC 格直接移入另一个敌 ZOC 格，但仍可消费剩余 AP 开火/白刃/待命/脱离 ZOC 退到非 ZOC 格）。
- **战术指令 AP 与弹药花费**（全部写入 `data/orders.json`）：

| 指令 id | 名称 | AP | 耗弹 | 射程 | 警戒+ | 说明 |
|---|---|---|---|---|---|---|
| `move` | 移动 | 路径耗时 | 0 | — | 0 | 可分多段移动；纯移动未触发新情报/交火/拾取可**撤销（Undo）** |
| `feint` | 佯攻牵制 | **2** | 1 | 3 | +1 | 低伤害、稳加压制、**可打破目标的警戒伏击（Overwatch）** |
| `volley` | 精准齐射 | **3** | 2 | 3 | +2 | 步兵主力火力（非拖拽） |
| `mg_suppress` | 机枪火力覆盖 | **3** | 2 | 5 | +3 | 仅 `mg`，高额压制，非拖拽 |
| `ambush` | 沟壑奇袭 | **3** | 1 | 2 | +1 | 自身在隐蔽地形且未开火，高战术偏移 |
| `melee` | 手榴弹+白刃 | **3** | 0 | 1 | +1 | 近战肉搏（非拖拽、非钉死），目标反击按其**有效兵力**计算 |
| `grenadier` | 掷弹筒压制 | **3** | 2 | 4 | +2 | 敌方掷弹筒（曲射无视 S/V 视线，相邻溅射压制） |
| `overwatch` | 警戒伏击 | **2** | 0（触发时耗 1） | 武器射程 | 0 | 进入【警戒】态直到下回合开始；敌方在射程+视线内移动时立即打断并免费打一轮拦截射击 |
| `entrench` | 构筑掩体（掘壕） | **2** | 0 | 自身 | 0 | 仅步兵（非车辆/非拖拽），在 `L`/`G`/`S`/`H` 获得【散兵坑】(-1 掩护，移动后失效) |
| `sabotage_road` | 破坏公路 | **2** | 0 | 相邻或同格 `R` | +1 | 我方步兵将 `R` 变为 `R_BROKEN`（阻断车辆前进/迫停车队） |
| `drag_attach` / `drag_release` | 挂钩/放下 | **2** / **1** | 0 | 同格或相邻 | 0 | 仅 `can_drag` 步兵连 |
| `extract` | 撤离 | **2** | 0 | 撤离区 | 0 | |
| `hold` | 待命休整 | 清空剩余 | 0 | — | 0 | 若剩余 ≥2 AP 原地待命，额外回复 1 点压制 |

---

## 2. 纯 UoC2 有效兵力比战斗结算（彻底取消 3D 骰子）

彻底移除 2d6 骰盘与 3D 骰子动画，改为**低随机、高透明的 UoC2 有效兵力比 + 绿/红战术偏移（Shifts）+ 极窄高斯波动**：

1. **有效兵力（Effective Strength）**：
   - 压制直接削弱有效战力：`eff_factor = clampf(1.0 - float(suppression) * 0.06, 0.35, 1.0)`（压制 0 → 100%，压制 5 → 70%，压制 10 钉死 → 40%）。
   - `eff_strength = maxf(1.0, float(strength) * eff_factor)`。
   - `atk_power = eff_strength * order.attack_mult`（含兵种/指令火力系数，如机枪压制侧重压制、白刃侧重伤亡）。
   - `def_power = target_eff_strength * target_def_mult`（静态炮楼防御基数高，未警戒卡车防御基数低）。
2. **基础战力档位（Base Odds）**：
   - `raw_ratio = atk_power / maxf(1.0, def_power)`
   - 转为连续档位 `base_odds = log(raw_ratio) / log(1.5)`（1:1 = 0，1.5:1 = +1，2.25:1 = +2，1:1.5 = -1；钳位 `[-4.0, +4.0]`）。
3. **绿/红战术偏移（Shifts，整数累加，预览逐条列明）**：
   - 地形掩护（`L:0, S:-1, G:-2, V:-2, H:-1, B:-3`；白刃不吃普通掩护但对炮楼 `-1`；散兵坑额外 `-1`；废墟 `-1`；车辆残骸格 `-1`）。
   - 高地俯射 `+1`；多面夹击（相邻其他友军，每队 `+1`，最多 `+2`）；伏击隐蔽首击 `+2`。
   - **朝向/侧后弱点**：炮楼 / 机枪 / 车辆有 6 向 `facing: int`（0..5 对应 `HexUtil.DIRS`）。攻击方向在目标正面 3 格扇形外（侧翼 `+1`、正背面 `+2`；对炮楼侧背破防极具价值）。
   - 拖拽中 `-1`；远距离（超过射程一半）`-1`；老兵度 ≥2 `+1`；日军射击精度 `+1`；连长词条对应偏移；大刀连白刃 `+2`。
   - `net_odds = clampf(base_odds + float(total_shifts) * 0.55, -5.0, +6.0)`（每个 Shift 相当于 0.55 档战力优势，透明可算）。
4. **极窄高斯波动（Variance，确定性 SimRng）**：
   - 仅做极小幅钟形扰动：`noise = (rng.randf() + rng.randf() + rng.randf() - 1.5) * 0.55`（三角/类高斯分布，均值 0，约 90% 落在 `[-0.45, +0.45]`，绝不会让大优局空枪）。
   - `final_odds = net_odds + noise`。
5. **战果映射（无空枪；强优触发重创/击退/冲锋号）**：
   - 预期基础伤害率：`dmg_ratio = clampf(0.16 + 0.085 * final_odds, 0.04, 0.72)` × `order.damage_scale`；`damage = maxi(1, roundi(target.strength * dmg_ratio))`（若 `final_odds <= -3.5` 才可能为 0 伤但仍有压制）。
   - 预期压制：`supp = maxi(1, roundi((2.2 + 0.65 * final_odds) * order.supp_scale + order.supp_add))`。
   - **冲锋号震慑（Bugle Shock）**：当 `final_odds >= 3.5`（或白刃 `final_odds >= 2.8`）时触发——额外 `+20%` 伤害并对目标相邻其他敌军造成 `+3` 压制溅射！
   - **击退（Retreat）与断路围歼（Shatter）**：
     - 当非静态目标（非 `immobile`）满足 `final_odds >= 2.2` 或本次攻击使其进入【钉死】或损失 ≥35% 当前兵力时，触发强制后撤 1 格（优先远离攻击方、非敌 ZOC、可通行空位）；
     - 若**所有合法退路均被我方 ZOC / 不可通行地形 / 其余单位堵死** → 触发 **【围歼 Shatter】**：目标额外损失 `roundi(remaining_strength * 0.4)` 兵力并直接钉死！
   - **反击**：仅 `melee` 触发反击，伤害按目标**受创后剩余有效兵力**计算（先打残/压制再白刃几乎无损）。
6. **`AttackPreview` 新结构**（供 HUD 悬停与确认面板直接展示 UoC2 风格数字）：
   - `valid: bool`, `reason: String`, `ap_cost: float`, `ammo_cost: int`
   - `atk_effective: float`, `def_effective: float`, `base_odds: float`
   - `shifts: Array[Dictionary]`（每条 `{label: String, value: int}`，正绿负红）
   - `total_shifts: int`, `net_odds: float`
   - `expected_damage_min: int`, `expected_damage_max: int`, `expected_damage: int`
   - `expected_suppression: int`
   - `expected_counter_damage: int`（仅白刃）
   - `retreat_likely: bool`, `shatter_risk: bool`（目标无退路时标红「围歼！」）
   - `bugle_likely: bool`（高优势预计触发冲锋号震慑）
   - `will_break_overwatch: bool`

---

## 3. 警戒伏击（Overwatch）、地形动态交互与倒计时反制

1. **警戒伏击（Overwatch）**：
   - 单位执行 `overwatch`（2 AP）后设 `u.overwatch = true`（若为炮楼/机枪/车辆，同时以当前 `facing` 监控正面 3 格扇形或全向射界；步兵全向射程 3）。
   - 敌方回合某单位移动**每进入一个新格**时，检查对方处于 `overwatch` 且有弹药、未钉死、射程+视线覆盖该格的单位 → 立即触发一次拦截射击（使用 `feint`/`volley` 或专属拦截系数，耗 1 弹药，解除该单位本次 `overwatch`）。若拦截使移动者被钉死或击退，**移动立即中断停在该格**！
   - 受到 `feint`（佯攻）、`mg_suppress`、或进入【钉死】会**立刻打断目标的 `overwatch`**。
2. **地形破坏与动态交互**：
   - **车辆残骸堵路与掩体**：卡车/边三轮被毁时，该格附加 `wreck = true`（`state.wrecks: Dictionary`）——后续车辆不可进入该格（逼车队停下或绕行），步兵进入 +0.5 AP 且获 **-1 掩护**。
   - **高粱地 `S` 烧毁**：受到 `melee`（手榴弹）/`grenadier` 攻击或相邻爆炸后，变为焦土 `S_BURNT`（掩护 0、不阻挡视线、失去隐蔽）。
   - **土坯村院 `V` 降级**：承受 `final_odds >= 2.5` 重创或爆炸后，变为废墟 `V_RUIN`（掩护 -1、不再阻挡视线、失去隐蔽）。
   - **构筑散兵坑（Entrench）**：步兵执行 `entrench`（2 AP）→ `u.entrenched = true`（掩护额外 -1，移动后清除）。
   - **破坏公路（Sabotage Road）**：我方步兵执行 `sabotage_road`（2 AP）将公路 `R` 变为 `R_BROKEN`（车辆不可通行，步兵通行 1.5 AP）。
   - **战术反制倒计时**：摧毁边三轮侦察车（`jp_sidecar`）或炮楼时，若增援尚未抵达，**增援到达回合推迟 +1 回合**（发 `reinforcement_delayed{delta, arrive_round}` 事件）。
3. **撤销纯移动（Undo Move）**：
   - `BattleSim.undo_last_move() -> Array[Dictionary]`（以及 `can_undo_move() -> bool`）：仅当本阶段上一个操作是我方纯 `move` 且未触发警戒拦截、未拾取战利品、未触发警戒/发现事件时，可回退到移动前坐标与 AP。

---

## 4. 信息提示、交互与打击感升级（view 重点）

### 4.1 敌我射程、视线与威胁覆盖层
- **我方射程与视线**：选中我方单位时，自动在沙盘显示：
  - 蓝色：当前剩余 AP 可达移动格；
  - 淡青外框：当前默认攻击武器的最大射程边界；
  - 切到具体攻击指令时：射程内**有视线**格淡红框、**被视线阻挡**格灰虚线（悬停提示“视线被高粱地/村院阻挡”）、可攻击敌军脉冲亮红。
- **敌方威胁区 / 射界查看**：
  - 点击或悬停任意敌方单位 → 沙盘立刻高亮该敌人的**真实有效射界**（射程+视线+朝向扇形）；警戒态敌人额外高亮橙红警戒监控区；
  - HUD 顶部/右侧新增「敌方火力网 (`V`)」开关：一键叠加全体敌方有效射界热力（1 层淡红、2+ 层深红交叉火力）。
- **移动路径与落点预判（Ghost Preview）**：
  - 悬停蓝色可达格时，绘制**真实折线路径 + 消耗 AP / 剩余 AP**；
  - 在悬停格旁浮现简明战术气泡：地形掩护、是否隐蔽、是否进入敌 ZOC/敌射界、以及“到达后可射界内敌军数 / 夹击数”。
- **敌方/我方朝向指示**：炮楼、重机枪、车辆底座增加清晰的正面箭头标识。

### 4.2 交互提速
- **选人直点敌人**：选中我方单位后，直接左键点击射程内敌人 → 自动选择最优默认攻击指令弹出 UoC2 战果预览面板；预览面板顶部提供**指令切换标签栏**（佯攻/齐射/奇袭/白刃等），一键切换比较预期战损，无需退出重选。
- **悬停轻量预判**：鼠标悬停在射程内敌人身上时，指针/目标上方立即显示轻量预判条（如 `齐射 预计-24 兵力 | +4 压制 | 击退` 或红字 `围歼！`）。
- **快捷键与右键**：短按右键取消当前指令/预览（拖动 ≥6px 才算平移相机）；`Tab` 切下一个有剩余 AP 的我方单位；`1–6` 选指令；`Z` 撤销上次纯移动；`V` 切换敌方火力网。

### 4.3 打击感与视觉演出（彻底移除 3D 骰子）
- **删除/停用 `DiceTray` 3D 骰子**：确认攻击后直接进入干脆利落的交火演出（零拖沓）。
- **相机震动 + 自动跟焦**：`CameraRig` 新增 `add_shake(amount: float)`（trauma 衰减震动），步枪轻震、机枪连震、爆炸/炮楼崩塌/冲锋号强震；敌方阶段每次行动前平滑跟焦到交火中点。
- **棋子物理动作与顿帧**：
  - 移动提子抬高 + 落子压回 + 黄土尘圈；
  - 开火轻微后坐；白刃冲锋棋子前扑撞击敌格再弹回；
  - 命中瞬间 50ms 顿帧（Hitstop）+ 受击棋子闪红剧烈抖动 + 弹着点火花/土屑 + 击退滑移/围歼碎裂特效；
  - 冲锋号震慑保留金色冲击波 + 号角音 + 醒目飘字。

---

## 5. 新增/变更接口与事件（`BattleSim`）

- 新增查询：`sim.get_attack_range_info(unit_id, order) -> Dictionary`（返回 `{in_range_los: Array[Vector2i], in_range_blocked: Array[Vector2i], range: int}`）、`sim.get_enemy_threat_map() -> Dictionary`（`Vector2i -> int` 敌方火力重叠数）、`sim.get_move_path(unit_id, to: Vector2i) -> Array[Vector2i]`、`sim.can_undo_move() -> bool`、`sim.undo_last_move() -> Array[Dictionary]`。
- 新增命令：`{type:"overwatch", unit}`、`{type:"entrench", unit}`、`{type:"sabotage_road", unit, hex:Vector2i}`。
- 变更/新增事件：
  - `attack_resolved{attacker, target, order, base_odds, shifts, total_shifts, net_odds, final_odds, damage, suppression, bugle_shock:bool, splash:[...], counter_damage, overwatch_triggered:bool}`
  - `unit_retreated{unit, from:Vector2i, to:Vector2i}`、`unit_shattered{unit, extra_damage:int}`
  - `overwatch_set{unit}`、`overwatch_broken{unit, reason}`、`overwatch_fired{shooter, target, interrupted:bool}`
  - `unit_entrenched{unit, active:bool}`、`wreck_spawned{hex:Vector2i}`、`reinforcement_delayed{delta:int, arrive_round:int}`
  - `move_undone{unit, to:Vector2i, ap:float}`
- 现有 `tests/run_tests.gd` 与 `tests/autobattle/run_autobattle.gd` 同步升级适配 6 AP 与 UoC2 结算，验收标准同 M1 §6（`--import` 0 错、单测全过、50 种子 autobattle 有胜有败 0 死锁 0 错确定性复现、1600×900 实机截图覆盖新提示与 UoC2 预览）。
