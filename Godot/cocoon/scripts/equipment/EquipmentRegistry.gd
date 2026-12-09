extends RefCounted

enum Category { WEAPON, BRUSH, MODIFIER }

const CATALOG := {
	&"kinetic_cannon": {"category": Category.WEAPON, "name": "动能炮", "color": Color(0.32, 0.92, 1.0), "short_desc": "蓄力霰弹爆破 · 碎磁推进与破甲"},
	&"hardening_gun": {"category": Category.WEAPON, "name": "钢化枪", "color": Color(1.0, 0.62, 0.16), "shortcut": "Q", "short_desc": "Q 键钢化磁体 · 再按解除钢化"},
	&"magnetic_gun": {"category": Category.WEAPON, "name": "磁力枪", "color": Color(0.28, 0.85, 1.0), "shortcut": "E", "short_desc": "按住 E 磁力牵引 · 松开保留切向动量"},
	&"sand_sculptor_gun": {"category": Category.WEAPON, "name": "磁砂枪", "color": Color(0.95, 0.72, 0.28), "short_desc": "持续喷射并塑形磁化铁砂 · 精细造地形"},
	&"brush_smart": {"category": Category.BRUSH, "shape": 4, "name": "智能笔刷", "short_desc": "右键点按自动适配接坡/起跳 · 按住十字拖拽调坡与弯墙"},
	&"brush_wall": {"category": Category.BRUSH, "shape": 0, "name": "磁弧墙", "short_desc": "右键拖拽生成可贴壁磁弧墙"},
	&"brush_ramp": {"category": Category.BRUSH, "shape": 1, "name": "磁坡", "short_desc": "按住右键上调正坡 · 下调反坡接住下落"},
	&"brush_vertical_wall": {"category": Category.BRUSH, "shape": 3, "name": "垂直磁墙", "short_desc": "6×1×6 米 · 右键放墙 · 高速时接左键反向跳 · 存 2 次，每 10 秒恢复 1 次"},
	&"mod_overclock_core": {"category": Category.MODIFIER, "name": "过载电容", "short_desc": "蓄力加速 +20% · 磁力牵引 +15%", "stats": {"charge_speed_mult": 1.20, "mag_pull_mult": 1.15}},
	&"mod_field_amp": {"category": Category.MODIFIER, "name": "磁场增幅", "short_desc": "爆破推进范围 +25% · 磁力射程 +25%", "stats": {"boost_radius_mult": 1.25, "mag_range_mult": 1.25}},
	&"mod_momentum_cap": {"category": Category.MODIFIER, "name": "动量回收", "short_desc": "爆后机动窗口 +25% · 牵引上限 +12%", "stats": {"control_duration_mult": 1.25, "mag_max_speed_mult": 1.12}},
}


static func get_item(id: StringName) -> Dictionary:
	return CATALOG.get(id, {})


static func get_ids(category: Category) -> Array[StringName]:
	var ids: Array[StringName] = []
	for id: StringName in CATALOG:
		if CATALOG[id].category == category:
			ids.append(id)
	return ids
