# Phase 1 MVP 落地路线图与工程接口规范（04_phase1_mvp_roadmap）

> 目标：以最小侵入打通**底座重构（4 态 + 4 实体槽 + LMB 核心位 + `BuildEventBus`）+ 动量磁盾 + Phase 1 装备与核心 + 5 种怪物**，在 `OpenArena` 中真实跑通至少 3–4 种截然不同的肉鸽 Build，验证“同武器换 T3 核心即换造地流派”的爽感。

---

## 一、Phase 1 最小验证清单（Scope Lock）

- **底层底座**：
  - `SculptedMagnetBody.gd` + `iron_sand.gdshader`：4 态互斥枚举（`RAW=0 / HARDENED=1 / VOLATILE=2 / REPULSOR=3`）+ `instance uniform int magnet_state`（O(1) 零分配改态）+ 3s `resonance_timer` 支持共鸣磁矛核心。
  - `EquipmentRegistry.gd` + `EquipmentLoadout.gd`：4 正交实体槽（`primary_id / transmuter_id / throwable_id / brush_id`）+ `weapon_cores: Dictionary`（`weapon_id -> core_id`，Phase 1 仅 LMB 激活）+ `equipped_modifiers`，移除 `sand_sculptor_gun`。
  - `BuildEventBus.gd` + `BuildEventContext.gd` + `ModifierDef.gd`：挂载于 `Player`，实现 6 个物理钩子 + 武器核心动作派发 + 4 个原子世界 API + `chain_depth <= 3` 熔断。
  - 无损抽离 `ArenaPushPull.gd` 中的 `explosion_boost` 至动能炮默认核心 `CoreShatterBoost`（保留 `ArenaPhysicsConfig.explosion_boost_*` 与控制台 100% 兼容）。
  - **动量磁盾**：接入 `Player.gd`（T3/反坡接坡续盾、物理击杀回盾、破盾震退跌 T1）。
- **Phase 1 装备与核心池**：
  - `LMB 主武器 (2) × 绑定 T3 核心 (4)`：
    - **动能炮**（保留蓄能条+松手释放）：**【碎磁爆破芯】**（默认） / **【后坐力滑膛芯】**（贴磁面 `vel.slide(normal)` 切线滑行加速，不毁地形）。
    - **共鸣磁矛**（命中磁体沿 `origin_local`/`_spine` 释放震荡波）：**【震荡冲浪芯】**（默认） / **【共振弹射芯】**（3s 共振磁体滑过/擦边强弹射）。
  - `Q 改态器 (2)`：钢化枪（`HARDENED`）、斥力枪（`REPULSOR`）。（Phase 1 中 `VOLATILE` 由蚀磁蠕虫产出）。
  - `E 投掷物 (2)`：磁力奇点球（保留探路者钩爪 + `0.18s` 零误触仲裁）、沉铁重砧（15m 垂直圆柱重力井 + 10m 内玩家反冲高跳）。
  - `通用模组 (4)`：【碎砂回流】【镜面永动】【惯性过载】【极性共振】。
- **Phase 1 怪物池（5 种）**：
  - 校准现有 3 怪：轻型噬铁虫、重型铁甲虫（**正面硬甲 + 撞墙破甲**）、飞行虫（水平切线俯冲）。
  - 新增 2 怪：蚀磁蠕虫（啃食非钢化磁体转 `VOLATILE`）、悬吊磁雷（空域 6–10m 链爆节点）。

---

## 二、核心 GDScript 接口约定（新脚本不加 `class_name`，一律 `preload`）

### 1. 磁体状态与共振字段（`SculptedMagnetBody.gd`）
```gdscript
enum MagnetState { RAW = 0, HARDENED = 1, VOLATILE = 2, REPULSOR = 3 }
var magnet_state: int = MagnetState.RAW
var resonance_timer: float = 0.0 # 共鸣磁矛【共振弹射芯】复用

func set_magnet_state(new_state: int) -> void:
    if magnet_state == new_state:
        return
    magnet_state = new_state
    if is_instance_valid(_visual):
        _visual.set_instance_shader_parameter(&"magnet_state", magnet_state)
```
*(保留 `is_hardened()` / `is_unstable()` 包装方法映射到 `HARDENED`/`VOLATILE`，零破坏兼容现有代码。)*

### 2. 正交 4 槽 + 武器绑定核心（`EquipmentRegistry.gd` & `EquipmentLoadout.gd`）
```gdscript
# EquipmentRegistry.gd
enum Category { WEAPON, BRUSH, MODIFIER, WEAPON_CORE }
# LMB 武器条目声明 "slot": &"primary", "default_core": &"core_shatter_boost"
# WEAPON_CORE 条目声明 "weapon_id": &"kinetic_cannon", "script": preload(...)

# EquipmentLoadout.gd
var primary_id: StringName = &"kinetic_cannon"
var transmuter_id: StringName = &"hardening_gun"
var throwable_id: StringName = &"magnetic_gun"
var brush_id: StringName = &"brush_smart"
var weapon_cores: Dictionary = { &"kinetic_cannon": &"core_shatter_boost" }
var equipped_modifiers: Array[StringName] = []

func get_active_core_id(weapon_id: StringName = primary_id) -> StringName: ...
func set_weapon_core(weapon_id: StringName, core_id: StringName) -> bool: ...
```

### 3. 统一事件总线与埋点（`scripts/equipment/BuildEventBus.gd`）
- 武器 T3 核心与通用模组实现**同一套监听契约**（`get_hooks() -> Array[StringName]` + `on_event(hook, ctx)`），由 `BuildEventBus.rebuild_listeners(loadout)` 统一挂载当前 `primary_id` 的唯一激活核心 + `equipped_modifiers`。
- **6 个标准物理钩子 + 1 个核心动作入口**：
  1. `on_sculpt`（`SandTerrain.gd` 建体完成）
  2. `on_magnet_transmute`（`SculptedMagnetBody.set_magnet_state`）
  3. `on_magnet_shatter`（`ArenaPushPull.fire_blast` 原 L128 `apply_explosion_boost` 处，由 `CoreShatterBoost` 接管）
  4. `on_speed_tier_change`（`Player.gd` 档位跳变 / 反坡丝滑落地 / 共振磁体滑过）
  5. `on_enemy_wall_impact`（`ArenaFodder.gd` 撞墙结算，携带最近两次撞击的 `magnet_state`）
  6. `on_throwable_trigger`（`EquipmentController.gd` 投掷触发）
  7. `dispatch_core_action(action_tag, ctx)`（武器开火/满蓄释放/震荡波扩散处，如 `CoreRecoilSlide` 监听 `&"cannon_full_fire"` 并执行 `vel.slide(normal)` 切线投影）

---

## 三、Phase 1 实施顺序（建议 4 个独立 Milestone）

1. **M1 — 底座与 4 态重构**：`MagnetState` 枚举 + `iron_sand.gdshader` `instance uniform` + `EquipmentLoadout` 4 实体槽 & `weapon_cores` + `BuildEventBus` + 抽离 `CoreShatterBoost` + 奇点球 `0.18s` 输入仲裁（验收：现有动能炮/钢化枪/爆破推进/奇点球/控制台 100% 回归通过）。
2. **M2 — 武器绑定 T3 核心与新装备**：动能炮【后坐力滑膛芯】+ 共鸣磁矛（含【震荡冲浪芯】/【共振弹射芯】）+ 斥力枪 + 沉铁重砧（含 10m 反冲高跳）+ 4 个通用模组 + 控制台装备页接入（验收：仅切换动能炮两个核心就能明显改变“拆地 vs 保地长轨”手感，且 4 组 Build 均能顺畅冷启动破 T3）。
3. **M3 — 怪物生态与动量磁盾**：铁甲虫正面硬甲/破甲 + 飞行虫切线俯冲 + 蚀磁蠕虫 + 悬吊磁雷 + 动量磁盾（验收：站桩左键打不动重甲与怪潮，造地+物理击杀可稳定续盾清场）。
4. **M4 — Phase 2 扩展（待 Phase 1 实测后立项）**：统一 `SpeedSlipstream` 尾流带组件（同时服务动能炮【磁暴虹吸芯】与轨道锯轮【轨线尾流芯】）+ 轨道锯轮（`_spine` 1D 轨道 +【回旋折跃芯】）+ 裂变枪 + 磁感龙门（12m×8m）+ 铁沙潜行者 + 斥力砧虫 + 10 分钟 4 区域肉鸽 `RunDirector`。
