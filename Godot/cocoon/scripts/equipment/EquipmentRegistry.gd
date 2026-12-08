extends RefCounted

enum Category { WEAPON, BRUSH, MODIFIER }

const CATALOG := {
	&"kinetic_cannon": {"category": Category.WEAPON, "name": "动能炮", "color": Color(0.32, 0.92, 1.0), "short_desc": "蓄力霰弹爆破 · 碎磁推进与破甲"},
	&"hardening_gun": {"category": Category.WEAPON, "name": "钢化枪", "color": Color(1.0, 0.62, 0.16), "short_desc": "钢化磁体防摧毁 · 再击解除钢化"},
	&"magnetic_gun": {"category": Category.WEAPON, "name": "磁力枪", "color": Color(0.28, 0.85, 1.0), "short_desc": "牵引磁体高速机动 · 保留切向动量"},
	&"brush_wall": {"category": Category.BRUSH, "shape": 0, "name": "磁弧墙", "short_desc": "左键拖拽生成可贴壁磁弧墙"},
	&"brush_ramp": {"category": Category.BRUSH, "shape": 1, "name": "磁坡", "short_desc": "左键拖拽生成起跳磁坡"},
	&"brush_fine": {"category": Category.BRUSH, "shape": 2, "name": "细笔刷", "short_desc": "左键精细堆沙塑形"},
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
