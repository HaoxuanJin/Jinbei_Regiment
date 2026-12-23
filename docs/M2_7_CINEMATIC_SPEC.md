# M2.7 电影级写实战场与像素级 Headquarters: WWII HUD 规格书

> 严格遵守 [ART_DIRECTION_RULE.md](ART_DIRECTION_RULE.md)。本轮在不破坏任何 M2.5/M2.6 规则逻辑与 48 项单测的前提下，将 3D 战场画质拉向电影级真实感，并将 HUD 像素级重构为《Headquarters: WWII》极简通透风格。

## 1. 真实扫描 PBR 地表 + Blender 透明 3D 缩略图 + PNG 军用切图（`content` 负责）

1. **真实 CC0 扫描 PBR 地表贴图（`assets/textures/pbr/`）**：
   - 编写 `tools/fetch_cc0_pbr.py`（自动走系统代理 `socks5h://127.0.0.1:1080`），从 AmbientCG / Poly Haven（CC0 免费可商用）下载 4 套 1K/2K 真实扫描 PBR 贴图（`albedo.jpg`, `normal.jpg`, `roughness.jpg`）：
     - `dry_loess/`（干裂黄土/泥土 `Ground037` 或同类）
     - `mud_road/`（泥泞车辙/湿泥土 `Ground048` / `Mud002` 或同类）
     - `gravel_rubble/`（碎石瓦砾 `Gravel021` / `Ground054` 或同类）
     - `autumn_grass/`（枯黄秋草地 `Grass004` / `Ground068` 或同类）
   - 若某链接不可达，提供自动备用 CC0 源或高质量多频程序化 PBR（带真实法线/粗糙度贴图）兜底，绝不阻塞；全部走 `--import` 0 错校验。
2. **Blender 4.2 渲染 10 件透明底 3D 单位缩略图（`assets/ui/unit_thumbs/`）**：
   - 编写 `tools/render_unit_thumbs.py`，调用本机 `Blender 4.2 --background` 对 `assets/models/tripo/<slug>/<slug>.glb` 渲染统一 3/4 俯视、**透明背景 256×256 PNG**（`thumb_<slug>.png`，Cycles 32 samples + 暖主光 + 冷轮廓光），供底栏部队卡使用。
3. **像素级 Headquarters PNG UI 纹理图集（`assets/ui/hq_skin/`）**：
   - 编写 `tools/gen_hq_ui_skin.py` 用 Python PIL/numpy 合成高精度拉丝金属 PNG 纹理（零锯齿、精确 9-slice 边距、真拉丝纹理 + 1px 亮银内高光 + 暗角阴影）：
     - `panel_steel_9slice.png`（暗铁细框底板）
     - `card_unit_normal.png` / `card_unit_hover.png` / `card_unit_selected.png`（底栏透明部队卡三态）
     - `btn_endturn_normal.png` / `btn_endturn_hover.png` / `btn_endturn_pressed.png`（右上斜角拉丝暗红 `结束回合` 三态按钮）
     - `btn_circle_normal.png` / `btn_circle_hover.png` / `btn_circle_active.png`（右侧圆形双环暗铁技能按钮三态）
     - `top_strip.png`（顶部正中极细半透明单行条）

## 2. 电影级写实 3D 战场重制（`view` 负责，对标参考图 1）

1. **4 层扫描 PBR 地表混合 Shader（`view/board/terrain_pbr.gdshader`）**：
   - 在 `HexBoard` 连续高度场网格上使用顶点色 RGBA 作为 4 通道 Splatmap 权重（R=干裂黄土、G=泥泞车辙公路、B=碎石瓦砾/炮击区、A=秋草/农田），采样 `assets/textures/pbr/*/{albedo,normal,roughness}.jpg`（三平面/世界 UV 防拉伸）；
   - **湿泥水洼镜面反射**：公路与低洼暗沟区域按低频噪声生成湿泥水洼遮罩，水洼处 `ROUGHNESS = 0.06`、`SPECULAR = 0.85`、漫反射压暗，真实反射天空与周边载具！
   - 高粱地/河谷/村院/炮楼周围加入微地形起伏与炮击凹陷弹坑细节。
2. **高密度生态植被与碎石（`view/board/foliage_layer.gd`）**：
   - 用 `MultiMeshInstance3D` 批量渲染数千真实感实例（全部开启投影与风吹微晃）：
     - **茂密秋日高粱/野花丛**（高粱地 `S` 与田边密集铺设，多色干枯黄/棕/暗绿叶簇 + 穗头，告别稀疏火柴棍！）；
     - **高耸柏树/杨树与路边灌木**（村院 `V` 旁、高地边缘、路旁点缀，投射修长硬朗的树影！）；
     - **满地碎石砾块与木栅栏**（黄土塬、坡地、村院边缘与公路两侧散布数百碎石与做旧木篱笆，复刻图 1 的地面丰富度！）；
     - 战毁残骸与炮楼废墟配持续飘升的黑烟柱与碎砖瓦砾堆。
3. **电影级低角度暖秋阳光照（`view/table_environment.gd`）**：
   - 切换为**低角度高对比暖金秋阳**（`DirectionalLight3D` 俯角 ~32°、暖金色 `#ffe4bc`、能量 2.6、4096 阴影贴图、清晰硬朗长投影）+ 柔和冷蓝天光补光；
   - 开启 **SSAO + SSIL** 增强建筑/植被/履带接触阴影，ACES Filmic 电影色调映射（适度对比度与饱和度），把雾气退到极远处山脊（绝不让近景发灰发蒙！）。
4. **平时 100% 隐藏六角网格线**：
   - 默认不画常驻网格线，地面保持纯净写实画面；仅在选中单位移动/瞄准或悬停时，以极淡克制的贴地光框高亮合法格与路径。

## 3. 像素级 Headquarters: WWII HUD 重构（`view` 负责，对标参考图 2）

1. **彻底移除右下角小地图（`TacticalMinimap`）与通栏顶栏**，保证战场视野占比 ≥86%。
2. **极简四周悬浮排布**：
   - **左上角**：无厚框淡底任务目标清单（清晰白/黄字 + `□`/`☑` 勾选框）+ 下方 2 条自动淡出实时战报飘条；
   - **顶部正中**：极细单行暗铁半透明坐标与警戒状态条（使用 `top_strip.png`）；
   - **右上角**：暗铁梯形 `剩余回合` 盒 + 紧贴下方的**斜角拉丝暗红 `结束回合` 纹理按钮**（`btn_endturn_*.png`）+ 旁侧 3 枚微型圆形功能钮（火力网 `[V]` / 战报 `[L]` / 设置）；
   - **右侧边缘**：竖排 5–6 枚 **圆形双环暗铁纹理按钮（`btn_circle_*.png`）+ 纯白军事矢量剪影**（当前单位可用核心技能，带铜色快捷键与 AP/弹药角标、0.93 弹性缩放、金色发光选中框与机械音效）；
   - **底部**：极薄拉丝深铁细框底栏（`panel_steel_9slice.png`）——左侧紧凑当前单位详情（写实肖像 + 6 格 AP 能量格 + 弹药 + 连长词条悬停），右侧横排 **4 张 Blender 透明底 3D 部队缩略图卡**（`card_unit_*.png` + `thumb_*.png` + 番号 + 绿点活跃步数与 AP 状态灯，点击切单位）。
3. **地图头顶兵牌极致克制**：缩小为图 2 风格紧凑暗铁小方牌 + 纯白兵种剪影 + 顶部极细圆点/立体圆角方牌，绝不遮挡写实 3D 士兵与载具。

## 4. 验收标准
1. `--import` 退出码 0 零报错；`tests/run_tests.gd` 48/48 全过。
2. 4 套 PBR 地表贴图、10 张 Blender 透明底 3D 缩略图、全套 HQ PNG 皮肤贴图全部归档有效。
3. 1600×900 实机截图（无小地图、无通栏顶栏、默认隐藏网格线的电影级写实战场全图、近景高粱/树木阴影/水洼反光/多兵人、右侧圆形技能钮+底栏 3D 缩略图卡+右上斜角暗红结束回合、攻守对决预览卡）经 `verifier` 逐张验收通过。
