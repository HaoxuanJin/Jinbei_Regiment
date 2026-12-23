# M2 美术升级与过程动画规格书

> 上位文档：[GDD_JINBEI_REGIMENT.md](GDD_JINBEI_REGIMENT.md)、[M1_5_SPEC.md](M1_5_SPEC.md)。本里程碑解决两大痛点：① 用 Tripo v3 批量生成核心微缩 3D 模型并整体升级窑洞沙盘光影与材质；② 增加全方位过程动画，大幅提升玩家操作时的视觉观感与打击反馈。

## 1. Tripo v3 3D 资产管线与首批资产清单（`content` 负责）

- 脚本路径：`tools/tripo_pipeline.py`（参考上级目录 `../tools/tripo_prop_archiver.py` 的 Tripo v3 OpenAPI、Windows 代理自动识别、GLB 头部/chunk 校验与原子落盘逻辑；自动读取 `../.env` 或本地 `.env` 的 `TRIPO_API_KEY`，**严禁硬编码或打印密钥**）。
- 目录配置：`tools/jinbei_asset_catalog.json`；归档输出：`assets/models/tripo/<slug>/<slug>.glb`、`preview.png`、`metadata.json` 及汇总索引 `assets/models/tripo/manifest.json`（含 `slug`、`category`、`target_height_m`、`facing_yaw_deg`、`glb_res_path`、`sha256`、`face_limit`）。
- 支持 `--parallel N`（默认 4 并发提交与轮询）和 `--skip-existing`（幂等断点续跑），以及 `--dry-run` 供单元测试。
- **统一美术风格约束**（写入每条 prompt）：
  `hand-painted tabletop wargame miniature, 1939 WWII North China front, muted earthy historical colors, weathered matte PBR texture, crisp readable silhouette at top-down 45-degree angle, single isolated model, flat bottom, no base pedestal, no text`
- **首批 10 件核心微缩 3D 资产**（覆盖棋盘上所有主要棋子与地标）：

| slug | 替换目标 | 目标高度(m) | 说明 |
|---|---|---|---|
| `eighth_route_infantry` | `inf_company` | 0.62 | 八路军步兵连（灰蓝军装、八角帽、持步枪前进姿态） |
| `dadao_assault` | `sword_company` | 0.65 | 大刀突击连（灰蓝军装、双手/单手挥举抗战大刀冲锋姿态） |
| `hmg_team` | `mg_platoon` | 0.50 | 重机枪排（二四式/马克沁水冷重机枪架设于三脚架+弹药箱） |
| `jp_infantry_squad` | `jp_escort_squad` / `jp_motor_squad` | 0.62 | 日军步兵分队（土黄色军装、九〇式钢盔、三八式步枪射击姿态） |
| `jp_supply_truck` | `jp_truck_gun` / `jp_truck_supply` | 0.65 | 日军九四式军用卡车（军绿帆布车厢、六轮卡车） |
| `jp_sidecar_moto` | `jp_sidecar` | 0.48 | 日军九七式边三轮摩托机枪车（含边斗与轻机枪） |
| `type92_infantry_gun` | 缴获资产 `type92_gun` | 0.42 | 九二式 70mm 步兵炮（双辐条轮、防盾、短管火炮） |
| `jp_brick_blockhouse` | 地形 `B` 砖石炮楼 | 1.35 | 华北日军二层砖石炮楼（灰砖、射击孔、顶层瞭望亭） |
| `supply_ammo_crate` | 资产 `supply_crate` | 0.34 | 军用木制粮秣弹药箱垛（捆绳、铁扣、做旧木纹） |
| `loess_village_house` | 地形 `V` 土坯村院 | 0.72 | 晋北黄土坯农舍院落（矮围墙、黄土墙、灰瓦/平顶） |

## 2. 场景美术与光影升级（`view` 负责）

- **`view/assets/model_library.gd`**：
  - 读取 `res://assets/models/tripo/manifest.json`，通过 `ResourceLoader.load(glb_res_path)` 实例化 `.glb` 场景；
  - 自动计算 `AABB` 边界框：按 `target_height_m` 等比归一化缩放、XZ 水平居中、**底面精准对齐 `Y = 0`**（稳稳落在圆底座或地形顶面，不浮空不穿模），按 `facing_yaw_deg` 校正正面朝向与 `HexUtil.DIRS[facing]` 一致；
  - 若某资产缺失或加载失败，无缝回退到原有程序化图元，绝不崩溃。
- **窑洞指挥桌光影与材质重制**：
  - 配置 `WorldEnvironment`（ACES Filmic 色调映射、微弱暖色 Glow、SSAO 柔和接触阴影、温暖暗角氛围）；
  - 主光源（窑洞马灯暖金光 + 柔和阴影）+ 冷灰天光补光（让棋子轮廓与地形高低差立体分明，不再发闷发灰）；
  - 升级六角地形块（带顶部倒角边框、丰富黄土/高粱/暗沟/公路路基与车辙/河水反光细节）；`B` 炮楼与 `V` 村院接入 Tripo `.glb` 模型（被毁/降级时切换废墟表现）；
  - 升级棋子实体兵棋底座（双层金属/木质倒角圆盘、阵营色微光环、清晰朝向铜箭头、更精致的头顶兵力/压制/AP 状态铭牌）。

## 3. 全方位过程动画（`view` 负责，重点改善操作观感）

所有动画遵守 `ViewSettings.anim_speed` 倍速，且不破坏逻辑确定性（仍只由 `BattleSim` 事件队列驱动）：

1. **选择与操作反馈**：
   - 选中我方棋子：棋子平滑弹性抬升 + 底座选中光环由内向外扩散并呼吸脉动；
   - 悬停可达格：折线路径带**流动光点**动画；悬停可攻击敌人时，目标脚下出现**旋转锁定准星环**；
   - 点击移动确认：目标格立刻弹出**落点确认涟漪圈**；
   - HUD 动效：UoC2 战果预览面板、单位卡、回合横幅加入 0.14s 柔和淡入/滑入缓动。
2. **移动与拖拽过程动画**：
   - 步兵逐格移动：平滑转向行进方向 + **自然颠簸步态（上下起伏 + 轻微左右摇摆）** + 脚步黄土扬尘；到达终点轻压回弹落位；
   - 车辆/摩托移动：平滑转向 + 车身微微抬头加速/刹车点头 + 车尾尘烟；
   - 拖拽护送：挂钩时绳索从步兵连拉出并卡扣闪烁；移动时被拖九二式步兵炮/粮弹箱**带轻微弹簧延迟平滑尾随**，绳索实时联动。
3. **交火、白刃、击退与围歼过程动画**：
   - **前摇**：攻击方平滑转向目标（0.12s）；射击类有枪口连发火光 + **曳光弹实际飞抵目标后再触发受击** + 攻击方后坐力微挫；
   - **手榴弹 / 掷弹筒**：生成真实 **3D 抛物线弹体轨迹**，飞到目标格落地爆炸；
   - **白刃冲锋（`melee`）**：我方棋子先微向后蓄力，再高速前扑撞向敌格 + **弧形刀光特效** + 命中顿帧 + 弹回原格；
   - **受击与结果**：命中瞬间 50ms 顿帧 + 相机震动 + 目标棋子闪白/左右剧烈抖动 + 弹着点火花/土屑 + 兵力条白色残影缓降；
   - **击退 / 围歼**：击退时敌棋子倾斜踉跄滑向后撤格并拖出尘痕；围歼（Shatter）爆发深红崩裂冲击波 + 碎屑飞溅 + 醒目「围歼！」立体字；
   - **冲锋号震慑**：金色光环向外扩散 + 溅射敌军同步震颤。
4. **战术技能与地形演变过程动画**：
   - **警戒伏击（Overwatch）**：架设时棋子旋转扫视 + 金色扇形监控波纹扫出；触发拦截时镜头平滑切至交火点 + 弹出「警戒拦截！」横幅 + 拦截射击，若钉死则移动者急刹抖动停步；
   - **掘壕 / 破路 / 地形破坏**：散兵坑沙袋从地面弹升 + 扬土；破路拒马砸落 + 尘圈；高粱着火冒烟转焦土、村院/炮楼崩塌烟尘过渡。

## 4. M2 验收标准
1. `assets/models/tripo/manifest.json` 归档全部 10 件（至少首批 8 件核心）有效 `.glb`，`--import` 退出码 0、零脚本/导入错误。
2. `tests/run_tests.gd`（含 `tripo_pipeline` 干跑/校验单测与全部 M1.5 核心测试）全部通过；`autobattle` 冒烟无回退。
3. 1600×900 实机截图覆盖：标题沙盘、棋子近景（清晰看到 Tripo 微缩模型落地对齐底座）、火力网/路径/UoC2 预览、交火/白刃/警戒过程动画定格帧、拖拽九二式步兵炮与炮楼/村院场景，由 `verifier` 逐张目检通过。
