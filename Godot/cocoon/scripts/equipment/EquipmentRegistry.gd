extends RefCounted

enum Category { WEAPON, BRUSH, MODIFIER, WEAPON_CORE }

const PLACEHOLDER_MODIFIER_SLOTS := 3
const CATALOG := {
	&"resonance_pike": {"category": Category.WEAPON, "slot": &"primary", "default_core": &"core_wave_surf",
		"name": "共鸣磁矛", "role": "主武器 · 左键", "short_desc": "以地打怪 · 磁体化作振膜释放震荡波", "color": Color(0.26, 0.86, 1.0)},
	&"repulsor_gun": {"category": Category.WEAPON, "slot": &"transmuter", "shortcut": "Q",
		"name": "斥力枪", "role": "改态 · Q", "short_desc": "刷写斥力跳板 · 人触法线弹射 · 怪撞暴力高抛", "color": Color(0.95, 0.24, 0.88)},
	&"iron_anvil": {"category": Category.WEAPON, "slot": &"throwable", "shortcut": "E",
		"name": "沉铁重砧", "role": "投掷 · E", "short_desc": "15m 垂直重力井拍落浮空怪 · 近距触发反冲高跳", "color": Color(1.0, 0.45, 0.22)},
	&"core_recoil_slide": {"category": Category.WEAPON_CORE, "weapon_id": &"kinetic_cannon", "name": "后坐力滑膛芯",
		"color": Color(0.32, 0.90, 1.0), "short_desc": "贴磁面切线反冲并保留轨道", "script": preload("res://scripts/equipment/cores/CoreRecoilSlide.gd")},
	&"core_wave_surf": {"category": Category.WEAPON_CORE, "weapon_id": &"resonance_pike", "name": "震荡冲浪芯",
		"color": Color(0.26, 0.86, 1.0), "short_desc": "乘震荡波向前加速", "script": preload("res://scripts/equipment/cores/CoreWaveSurf.gd")},
	&"core_resonant_vault": {"category": Category.WEAPON_CORE, "weapon_id": &"resonance_pike", "name": "共振弹射芯",
		"color": Color(0.95, 0.40, 0.92), "short_desc": "触碰共振磁体时弹射", "script": preload("res://scripts/equipment/cores/CoreResonantVault.gd")},
	&"mod_sand_reflow": {"category": Category.MODIFIER, "name": "碎砂回流",
		"color": Color(1.0, 0.68, 0.24), "short_desc": "碎磁后自动改态新磁体", "script": preload("res://scripts/equipment/modifiers/ModSandReflow.gd")},
	&"mod_mirror_perpetual": {"category": Category.MODIFIER, "name": "镜面永动",
		"color": Color(0.42, 0.92, 1.0), "short_desc": "强化弹片反弹与重新锁定", "script": preload("res://scripts/equipment/modifiers/ModMirrorPerpetual.gd")},
	&"mod_inertia_overload": {"category": Category.MODIFIER, "name": "惯性过载",
		"color": Color(0.38, 0.84, 1.0), "short_desc": "高速滑过磁体时释放震荡", "script": preload("res://scripts/equipment/modifiers/ModInertiaOverload.gd")},
	&"mod_polarity_resonance": {"category": Category.MODIFIER, "name": "极性共振",
		"color": Color(0.92, 0.34, 0.96), "short_desc": "敌人撞上异态磁体时引发爆炸", "script": preload("res://scripts/equipment/modifiers/ModPolarityResonance.gd")},
	&"kinetic_cannon": {
		"slot": &"primary", "default_core": &"core_shatter_boost",
		"category": Category.WEAPON, "name": "动能炮", "color": Color(0.30, 0.92, 1.0),
		"role": "主武器 · 左键", "short_desc": "高速快蓄霰弹 · 碎磁推进与击飞",
	},
	&"hardening_gun": {
		"slot": &"transmuter",
		"category": Category.WEAPON, "name": "钢化枪", "color": Color(1.0, 0.62, 0.16), "shortcut": "Q",
		"role": "改态 · Q", "short_desc": "永久零摩擦赛道 · 唯一弹片镜面反射与撞墙处决",
	},
	&"magnetic_gun": {
		"slot": &"throwable",
		"category": Category.WEAPON, "name": "磁力奇点球", "color": Color(0.68, 0.44, 1.0), "shortcut": "E",
		"role": "投掷/钩爪 · E", "short_desc": "E 发射磁力球 · 命中后聚怪\n按住 E 钩爪牵引",
	},
	&"core_shatter_boost": {
		"category": Category.WEAPON_CORE, "name": "碎磁爆破芯",
		"weapon_id": &"kinetic_cannon", "color": Color(1.0, 0.62, 0.16),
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
