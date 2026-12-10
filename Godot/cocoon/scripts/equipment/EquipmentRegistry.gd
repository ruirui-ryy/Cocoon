extends RefCounted

enum Category { WEAPON, BRUSH, MODIFIER, WEAPON_CORE }

const PLACEHOLDER_MODIFIER_SLOTS := 3
const CATALOG := {
	&"kinetic_cannon": {
		"slot": &"primary", "default_core": &"core_shatter_boost",
		"category": Category.WEAPON, "name": "动能炮", "color": Color(0.30, 0.92, 1.0),
		"role": "主武器 · 左键", "short_desc": "高速快蓄霰弹 · 碎磁推进与击飞",
	},
	&"hardening_gun": {
		"slot": &"transmuter",
		"category": Category.WEAPON, "name": "钢化枪", "color": Color(1.0, 0.62, 0.16), "shortcut": "Q",
		"role": "战术 · Q", "short_desc": "锻造持久钢化磁体 · 弹片反射不毁",
	},
	&"magnetic_gun": {
		"slot": &"throwable",
		"category": Category.WEAPON, "name": "磁力投射器", "color": Color(0.68, 0.44, 1.0), "shortcut": "E",
		"role": "投掷/钩爪 · E", "short_desc": "E 发射磁力球 · 命中后聚怪\n按住 E 钩爪牵引",
	},
	&"core_shatter_boost": {
		"category": Category.WEAPON_CORE, "name": "碎磁爆破芯",
		"weapon_id": &"kinetic_cannon",
		"short_desc": "轰碎非钢化磁体获爆裂反冲推进",
		"script": preload("res://scripts/equipment/cores/CoreShatterBoost.gd"),
	},
	&"brush_smart": {
		"category": Category.BRUSH, "name": "智能笔刷", "color": Color(0.32, 0.94, 1.0), "shapes": [4],
		"role": "意图自适应 · 右键", "short_desc": "点按放垂直磁墙\n按住十字拖拽调坡与 135° 弧墙",
	},
	&"brush_manual": {
		"category": Category.BRUSH, "name": "手动笔刷组", "color": Color(1.0, 0.76, 0.28), "shapes": [0, 1, 3],
		"role": "手动切换 · 1 / 2 / 3", "short_desc": "1 磁弧墙 · 2 正反坡 · 3 垂直墙\n完全手动精准控制",
	},
}


static func get_item(id: StringName) -> Dictionary:
	return CATALOG.get(id, {})


static func get_ids(category: Category) -> Array[StringName]:
	var ids: Array[StringName] = []
	for id: StringName in CATALOG:
		if CATALOG[id].category == category:
			ids.append(id)
	return ids
