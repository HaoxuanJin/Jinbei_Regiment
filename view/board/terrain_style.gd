class_name TerrainStyle
extends RefCounted
## 地形视觉表（表现层自有）：高度、顶面/侧面颜色、起伏。含 M1.5 新增焦土/废墟/被破坏公路。

const BASE: float = 0.22

const STYLES: Dictionary = {
	"L": {"name": "黄土塬地", "h": 0.34, "top": Color(0.74, 0.60, 0.38), "side": Color(0.62, 0.47, 0.28), "bump": 0.025},
	"S": {"name": "高粱地", "h": 0.36, "top": Color(0.52, 0.48, 0.24), "side": Color(0.58, 0.44, 0.26), "bump": 0.02},
	"S_BURNT": {"name": "焦土", "h": 0.34, "top": Color(0.24, 0.20, 0.17), "side": Color(0.45, 0.36, 0.24), "bump": 0.02},
	"G": {"name": "暗沟河谷", "h": 0.16, "top": Color(0.40, 0.42, 0.25), "side": Color(0.50, 0.38, 0.24), "bump": 0.03},
	"V": {"name": "土坯村院", "h": 0.36, "top": Color(0.66, 0.55, 0.38), "side": Color(0.58, 0.45, 0.29), "bump": 0.01},
	"V_RUIN": {"name": "村院废墟", "h": 0.35, "top": Color(0.46, 0.40, 0.32), "side": Color(0.50, 0.40, 0.28), "bump": 0.025},
	"H": {"name": "高地", "h": 0.66, "top": Color(0.62, 0.52, 0.34), "side": Color(0.55, 0.42, 0.27), "bump": 0.05},
	"R": {"name": "公路", "h": 0.33, "top": Color(0.70, 0.62, 0.47), "side": Color(0.60, 0.47, 0.30), "bump": 0.008},
	"R_BROKEN": {"name": "被破坏公路", "h": 0.30, "top": Color(0.48, 0.40, 0.30), "side": Color(0.54, 0.42, 0.28), "bump": 0.03},
	"B": {"name": "砖石炮楼", "h": 0.66, "top": Color(0.50, 0.48, 0.44), "side": Color(0.45, 0.40, 0.34), "bump": 0.01},
	"W": {"name": "河/陡崖", "h": 0.08, "top": Color(0.22, 0.33, 0.38), "side": Color(0.40, 0.33, 0.24), "bump": 0.0},
}


static func style(code: String) -> Dictionary:
	if STYLES.has(code):
		return STYLES[code]
	return STYLES["L"]


static func height(code: String) -> float:
	return float(style(code)["h"])


static func display_name(code: String) -> String:
	return String(style(code)["name"])
