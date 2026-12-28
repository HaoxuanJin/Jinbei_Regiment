class_name TerrainStyle
extends RefCounted
## M2.5 冷峻真实 3D 战场地形视觉表（低饱和华北秋冬色调：干裂黄土、灰褐高地、暗绿枯高粱、泥泞土路、焦土与废墟）。

const BASE: float = 0.0

const STYLES: Dictionary = {
	"L": {"name": "黄土塬地", "h": 0.46, "top": Color(0.56, 0.46, 0.33), "side": Color(0.46, 0.37, 0.26), "bump": 0.04},
	"S": {"name": "高粱地", "h": 0.48, "top": Color(0.46, 0.39, 0.25), "side": Color(0.40, 0.33, 0.22), "bump": 0.03},
	"S_BURNT": {"name": "焦土", "h": 0.44, "top": Color(0.19, 0.17, 0.14), "side": Color(0.26, 0.22, 0.18), "bump": 0.02},
	"G": {"name": "暗沟河谷", "h": -0.14, "top": Color(0.36, 0.31, 0.23), "side": Color(0.40, 0.33, 0.24), "bump": 0.05},
	"V": {"name": "土坯村院", "h": 0.48, "top": Color(0.52, 0.43, 0.32), "side": Color(0.44, 0.36, 0.26), "bump": 0.015},
	"V_RUIN": {"name": "村院废墟", "h": 0.46, "top": Color(0.38, 0.33, 0.27), "side": Color(0.34, 0.29, 0.24), "bump": 0.03},
	"H": {"name": "高地", "h": 1.18, "top": Color(0.54, 0.44, 0.32), "side": Color(0.44, 0.36, 0.26), "bump": 0.06},
	"R": {"name": "公路", "h": 0.36, "top": Color(0.55, 0.47, 0.36), "side": Color(0.45, 0.38, 0.29), "bump": 0.01},
	"R_BROKEN": {"name": "被破坏公路", "h": 0.30, "top": Color(0.38, 0.32, 0.25), "side": Color(0.36, 0.30, 0.24), "bump": 0.03},
	"B": {"name": "砖石炮楼", "h": 1.18, "top": Color(0.46, 0.41, 0.34), "side": Color(0.38, 0.34, 0.28), "bump": 0.01},
	"W": {"name": "河/陡崖", "h": -0.44, "top": Color(0.24, 0.26, 0.25), "side": Color(0.34, 0.28, 0.21), "bump": 0.0},
}


static func style(code: String) -> Dictionary:
	if STYLES.has(code):
		return STYLES[code]
	return STYLES["L"]


static func height(code: String) -> float:
	return float(style(code)["h"])


static func display_name(code: String) -> String:
	return str(style(code)["name"])
