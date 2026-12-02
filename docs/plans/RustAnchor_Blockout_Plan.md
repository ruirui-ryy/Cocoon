# The Rust Anchor：白盒实施步骤 & 资产命名/目录规范

> 参考图：`SettingBook/image/the-rust-anchor.png`
> 工程：`UE5/Cocoon/Cocoon.uproject`（当前 Content 为空，已启用 ModelingToolsEditorMode）
> 比例尺：**1 UU = 1 cm**；UE 坐标：**+X 前（镜头朝向） / +Y 右 / +Z 上**

---

## 0. 全局坐标约定（所有脚本与手工摆放共用）

把**相机放在世界原点附近、朝 +X 看**，所有层级用“距相机距离 + 左右偏移”直接换算为世界坐标，脚本与人工摆放才能对得上。以下为**初始建议值**，以 CineCamera 实际构图为准微调，脚本中统一放进 `config` 里。

| 对象 | 建议世界坐标 / 参数（单位 m，脚本内 ×100 转 cm） | 说明 |
| :--- | :--- | :--- |
| CineCamera | 位置 `(0, 0, 4)`，Rotation `Pitch +3° / Yaw 0°`，焦距 `26mm`，Filmback `36×24` | 水平 FOV ≈ 69°，垂直 FOV ≈ 50° |
| 地面基准 | `Z = 0`，10 km × 10 km 平面 | Landscape 后续替换 |
| 骑手+摩托 | `(14, -6, 岩脊顶高)`，Yaw 朝向聚落入口 | 画面左下视觉重心 |
| 前景岩脊 | X `5~25`，Y `-14~+2`，左下→中下斜坡 | 压暗左下角 |
| 车辙道路 | 二次贝塞尔：起点 `(12, 7)` → 控制点 `(50, 25)` → 终点 `(130, -30)`，宽 `5 m` | 右下角引向聚落 |
| 巨舰轴线 | 船尾中心 `(160, -95, 20)` → 船头中心 `(620, 170, -5)` | 长 ≈ 530 m，船头下沉入沙 = 左高右低 |
| 船体半径 | `26~29 m` 交替（阶梯装甲） | 露出高度 ≈ 45~50 m |
| 引擎喷口 ×4 | 船尾端面 2×2 排布，直径 `16 m`，轴线沿船体反方向 | 画面左侧 |
| 高压电塔 ×5 | 沿船轴 `t = 0.15/0.32/0.49/0.66/0.83`，高 `45→35 m` 递减，塔顶 = 船脊 + `15~20 m` | 塔基落在船体侧肩 |
| 聚落带 | 沿船轴 `t = 0.05~0.65`，向相机侧偏移 `35~60 m`，落地 | 距相机 60~320 m |
| 远景台地 | 距离 `1.5~4 km`，高 `80~200 m` | 地平线 |
| 风暴漩涡 | 画面中右，方位 `Yaw +10°~+30°`，距离 `3~5 km`，跨度 `1.5~3 km` | 体积云 + 卡片 |
| 轨道天球 | 方向 `Yaw +5° / Pitch +22°`，距离 `≈20 km`，半径 `≈8 km` | 角径 ≈ 48.6° ≈ 画面宽 70% |
| 主光源 | Directional Light `Pitch -30° / Yaw -125°`，`4200K` | 太阳位于镜头右前方 55°，阴影拉向左前 |

> [!NOTE]
> 天球尺寸推导：26mm 水平 FOV ≈ 69.4°，70% 宽 ≈ 48.6°，`R/D = sin(24.3°) ≈ 0.41`，取 R = 8 km → D ≈ 19.5 km。

---

## 一、实施步骤（按阶段，带验收标准）

### Phase 0：工程准备（手工，一次性）
1. Plugins 启用：`Python Editor Script Plugin`、`Editor Scripting Utilities`（5.x 部分版本已并入）、`Geometry Script`（可选，用于空心喷口/斜切岩块）、`Niagara`。
2. Project Settings：
   - Rendering：Dynamic GI = **Lumen**，Reflections = **Lumen**，Shadow Map = **Virtual Shadow Maps**，勾选 `Extend default luminance range in Auto Exposure settings`。
   - Python：`Additional Paths` 不必改，脚本放 `Content/Python/` 会自动加入 `sys.path`。
3. 新建**空关卡**（Empty Level，不开 World Partition 也可）：`/Game/Cocoon/Maps/RustAnchor/LV_RustAnchor_Blockout`。
- ✅ 验收：Output Log 中 `import unreal; print(unreal.SystemLibrary.get_engine_version())` 正常。

### Phase 1：基础设施脚本（框架 + 材质）
1. 运行 `00_setup_folders`：创建内容目录（见第二节）。
2. 运行 `01_materials`：生成 `M_BO_Master`（BaseColor / Roughness / Metallic / EmissiveColor / EmissiveStrength 参数）、`M_BO_Translucent`（风暴卡片）、`M_BO_Sky`（天球，Unlit 或 Is Sky），并按色板批量生成 MI。
- ✅ 验收：`/Game/Cocoon/Blockout/Materials/` 下 MI 数量与色板一致，参数可在 MI 中修改。

### Phase 2：定机位
1. 运行 `02_camera`：生成 `CAM_RustAnchor_Main`（CineCameraActor），并设置为 Pilot。
2. 叠一张参考图做对比（可选：在相机前放半透明参考平面 `REF_Overlay`，默认隐藏）。
- ✅ 验收：视口锁定相机后，画面比例 3:2 / 16:9 固定，后续不再动相机，只动物体。

### Phase 3：先摆巨物（L6 → L4）
1. `03_L6_sky`：轨道天球。
2. `04_L4_hero`：船体分段 → 引擎喷口 ×4 → 电塔 ×5 → 悬链电缆。
- ✅ 验收：剪影形成**左高右低斜向主轴**；天球横跨画面上方约 70%；电塔顶端高出船脊。

### Phase 4：前景锚点（L1）
1. `05_L1_foreground`：前景岩脊、骑手胶囊体、摩托组合体、紫色裂隙贴片、红色尾灯。
- ✅ 验收：左下角形成暗色楔形块，骑手高约 1.45 m，与巨舰对比出比例尺。

### Phase 5：聚落与过渡地貌（L3 → L2）
1. `06_L3_settlement`：集装箱堆叠、高脚棚屋/栈道、储罐、路灯（种子随机，可复现）。
2. `07_L2_terrain`：沙丘（压扁球体）、风蚀尖岩（避开道路走廊）、车辙道路分段。
- ✅ 验收：聚落沿船体形成连续的水平“生命线”，道路从右下角引入聚落入口。

### Phase 6：光照与雾效
1. `08_lighting`：Directional / SkyLight / 聚落暖光 / 紫色电弧光 / 红尾灯 / PostProcessVolume。
2. `09_atmosphere`：SkyAtmosphere、ExponentialHeightFog（含 Volumetric Fog）、VolumetricCloud。
- ✅ 验收：切到 **Lighting Only / 去饱和** 检查黑白灰：前景最暗 → 聚落中灰带亮点 → 船体中亮 → 天空最亮；彩色下紫色是唯一冷色。

### Phase 7：远景（L5）
1. `10_L5_background`：远景台地、风暴漩涡卡片群。
- ✅ 验收：船头端被空气透视吃掉一部分，风暴区比船体暗、比天球红。

### Phase 8：校验与出图
1. `11_validate`：命名合规检查、各层 Actor 计数、无 None 材质、输出报告。
2. `HighResShot 2` 从相机出图，存档到 `SettingBook/image/blockout_vXX.png` 与参考图对比。

### Phase 9：资产替换（白盒 → 正式资产）
1. 维护 `asset_manifest.csv`。
2. `12_import_assets`：按清单批量导入 FBX/USD 到规范目录。
3. `13_replace_blockout`：按 `Cat_xxx` 标签把白盒 Actor 替换为正式 Mesh（保留 Transform）。

> [!TIP]
> 所有生成脚本必须**幂等**：运行前先删除带 `BO_Generated` + 对应 `Layer_Lx` 标签的 Actor，再重新生成。这样调 config 后可以单层反复重跑。

---

## 二、内容目录规范（`/Game/Cocoon/`）

```
Content/
├─ Cocoon/
│  ├─ Maps/RustAnchor/            LV_RustAnchor_Blockout, LV_RustAnchor_Art
│  ├─ Blockout/
│  │  ├─ Meshes/                  SM_BO_*（Geometry Script / Modeling 生成的白盒网格）
│  │  ├─ Materials/               M_BO_*, MI_BO_*
│  │  └─ Blueprints/              BP_BO_*（集装箱、棚屋、电塔等可复用占位蓝图）
│  ├─ Environment/
│  │  ├─ Terrain/                 Landscape 材质、LS_*
│  │  ├─ Rocks/                   SM_ENV_Rock_*
│  │  ├─ Mesas/                   SM_ENV_Mesa_*
│  │  └─ Sky/                     SM_SKY_OrbitalSphere, M_SKY_*
│  ├─ Megastructure/Ship/         SM_SHIP_Hull_*, SM_SHIP_Engine_*, SM_SHIP_Pylon_*
│  ├─ Props/Settlement/           SM_PROP_Container_*, SM_PROP_Shack_*, SM_PROP_Tank_*, SM_PROP_Lamp_*
│  ├─ Characters/Rider/           SK_CHR_Rider, SM_CHR_Rider_Static
│  ├─ Vehicles/Motorbike/         SM_VEH_Motorbike_*
│  ├─ FX/                         NS_FX_SandDrift, NS_FX_ArcSpark, T_FX_StormFlipbook
│  ├─ Lighting/                   MPC_Lighting_RustAnchor, 光照预设
│  ├─ Cinematics/                 LS_RustAnchor_Main（Level Sequence）
│  └─ Data/                       DT_AssetManifest（可选，从 CSV 导入）
└─ Python/cocoon_blockout/        （脚本，见第四节）
```

磁盘侧：原始源文件放 `UE5/Cocoon/SourceArt/<同上分类>/`（不进 Content），导入脚本从这里读取。

---

## 三、命名规范

### 3.1 资产前缀

| 类型 | 前缀 | 示例 |
| :--- | :--- | :--- |
| Level | `LV_` | `LV_RustAnchor_Blockout` |
| Static Mesh | `SM_` | `SM_SHIP_Hull_Seg_A` |
| 白盒 Mesh | `SM_BO_` | `SM_BO_EngineTube_D16m` |
| Skeletal Mesh | `SK_` | `SK_CHR_Rider` |
| Material / Instance | `M_` / `MI_` | `M_BO_Master` / `MI_BO_L4_Hull` |
| Texture | `T_`（后缀 `_D/_N/_ORM/_E`） | `T_SHIP_Hull_N` |
| Blueprint | `BP_` | `BP_BO_ContainerStack` |
| Niagara System | `NS_` | `NS_FX_SandDrift` |
| Material Param Collection | `MPC_` | `MPC_Lighting_RustAnchor` |
| Level Sequence | `LS_` | `LS_RustAnchor_Main` |
| Data Table | `DT_` | `DT_AssetManifest` |

规则：`前缀_分类_名称_变体`，PascalCase，无空格/中文；尺寸写进名称时用 `D16m / 12m` 形式。

### 3.2 关卡内 Actor 命名（Label）

格式：`{Layer}_{Category}_{Name}_{Index:03d}`

| 层 | Layer 码 | 示例 Label |
| :--- | :--- | :--- |
| L1 前景 | `L1` | `L1_Rock_Ridge_003`, `L1_Rider_Body_001`, `L1_Bike_Tire_002`, `L1_Crack_Emissive_001` |
| L2 过渡 | `L2` | `L2_Dune_004`, `L2_Spire_017`, `L2_Road_Seg_012` |
| L3 聚落 | `L3` | `L3_Container40_031`, `L3_Shack_Body_008`, `L3_Shack_Leg_044`, `L3_Tank_003`, `L3_Lamp_Pole_010` |
| L4 巨构 | `L4` | `L4_Hull_Seg_007`, `L4_Engine_Outer_002`, `L4_Pylon_Leg_013`, `L4_Cable_S2_008` |
| L5 远景 | `L5` | `L5_Mesa_005`, `L5_Storm_Card_011` |
| L6 天球 | `L6` | `L6_OrbitalSphere_001` |
| 光照 | `LGT` | `LGT_Sun`, `LGT_Sky`, `LGT_Warm_Lamp_010`, `LGT_Arc_Pylon_003`, `LGT_Tail_001` |
| 大气 | `ATM` | `ATM_HeightFog`, `ATM_SkyAtmosphere`, `ATM_VolCloud` |
| 相机 | `CAM` | `CAM_RustAnchor_Main` |

### 3.3 Outliner 文件夹 & Actor Tags

- Outliner：`RustAnchor/L1_Foreground/Rocks`、`RustAnchor/L4_HeroLandmark/Hull` …（`Layer/Category`）
- Tags（每个生成 Actor 必带 3 个）：`BO_Generated`、`Layer_L4`、`Cat_Hull`
  - 用途：幂等清理、单层显隐、后期按类别批量替换正式资产。

---

## 四、脚本目录与执行顺序

```
UE5/Cocoon/Content/Python/cocoon_blockout/
├─ __init__.py
├─ config.py              # 全部数值参数 + 色板 + 随机种子（唯一需要手调的文件）
├─ utils.py               # 单位转换、hex→Linear、spawn/清理/打标签、两点放圆柱、贝塞尔、悬链线
├─ s00_setup_folders.py
├─ s01_materials.py
├─ s02_camera.py
├─ s03_L6_sky.py
├─ s04_L4_hero.py
├─ s05_L1_foreground.py
├─ s06_L3_settlement.py
├─ s07_L2_terrain.py
├─ s08_lighting.py
├─ s09_atmosphere.py
├─ s10_L5_background.py
├─ s11_validate.py
├─ s12_import_assets.py
├─ s13_replace_blockout.py
├─ run_all.py             # 按顺序执行，支持 run(only=["L4","L3"])
└─ data/asset_manifest.csv
```

Editor 内执行：
```python
import importlib, cocoon_blockout.run_all as r; importlib.reload(r); r.run()            # 全部
r.run(only=["L4"])                                                                     # 只重建 L4
```

---

## 五、白盒色板（MI_BO_*，Hex 为 sRGB，脚本需转 Linear）

| MI 名称 | BaseColor | Emissive | 用途 |
| :--- | :--- | :--- | :--- |
| `MI_BO_L1_Rock` | `#2A1714` | — | 前景暗岩 |
| `MI_BO_L1_Rider` | `#1A1210` | — | 骑手剪影 |
| `MI_BO_L1_Bike` | `#2E2522` | — | 摩托 |
| `MI_BO_L2_Sand` | `#9A5A40` | — | 沙地/沙丘 |
| `MI_BO_L2_Spire` | `#5A3028` | — | 风蚀尖岩 |
| `MI_BO_L2_Road` | `#6E3E2E` | — | 车辙 |
| `MI_BO_L3_ContainerA/B/C` | `#7A3B26` / `#3F5552` / `#8F6A3A` | — | 集装箱锈红/褪色青/土黄 |
| `MI_BO_L3_Shack` | `#5C4A3E` | — | 棚屋 |
| `MI_BO_L3_Window` | `#1A0E08` | `#FF9B3D` × 20 | 窗户暖光 |
| `MI_BO_L4_Hull` | `#4A3530` | — | 船体 |
| `MI_BO_L4_EngineInner` | `#0D0807` | `#FF6A2A` × 2 | 喷口内壁余温 |
| `MI_BO_L4_Pylon` | `#2B2220` | — | 电塔/电缆 |
| `MI_BO_FX_Arc` | `#000000` | `#A832FF` × 50（核心 `#F3CCFF`） | 电弧/裂隙 |
| `MI_BO_FX_Tail` | `#000000` | `#FF2414` × 30 | 尾灯 |
| `MI_BO_L5_Mesa` | `#6B3A2E` | — | 远景台地 |
| `MI_BO_L5_Storm` | `#7A241A`（透明度 0.35） | — | 风暴卡片 |
| `MI_BO_L6_Sphere` | `#8A6A66` | — | 轨道天球 |

配套给 GPT 的自动化脚本提示词见：[RustAnchor_GPT_Prompt.md](RustAnchor_GPT_Prompt.md)
