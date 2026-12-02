# 给 GPT 的自动化脚本提示词（The Rust Anchor 白盒）

## 使用方法

1. 新开 GPT 对话，**先发【主提示词】**，并附上两份文件：
   - `RustAnchor_Blockout_Plan.md`（坐标约定、命名、目录、色板）
   - 原始《白盒与资产拆解单》（6 层拆解 + 布光 + 雾效）
2. 等 GPT 回复“已理解”后，**按顺序逐条发送【分批任务 A → E】**。每批只产出几份文件，避免输出被截断。
3. 每批代码放进 `UE5/Cocoon/Content/Python/cocoon_blockout/` 后，在 UE Output Log（Python 模式）里运行；报错时把**完整 Traceback + UE 版本**贴回给 GPT，用【报错修复模板】。

> 发送前把 `<UE_VERSION>` 换成你的引擎版本（如 5.4.4）。当前工程的 `EngineAssociation` 是 GUID，说明是源码版/自定义引擎，在 Help → About 里可以查到版本号。

---

## 【主提示词】

```
你是一名资深 Unreal Engine 技术美术（TA）兼 Python 工具开发者，熟悉 Unreal Editor Python API、Lumen、ExponentialHeightFog、SkyAtmosphere、VolumetricCloud、Geometry Script。

## 项目背景
我在 UE <UE_VERSION> 里为一张科幻概念图《The Rust Anchor》搭白盒：荒漠中一艘坠毁巨舰（长约530m）斜卧，沿船体有棚户聚落，前景是骑摩托的人，天上有一颗巨型轨道人造球体，右侧有红色沙尘风暴。附件 1 是白盒实施规范（坐标约定、命名、目录、色板），附件 2 是 6 层资产拆解单（尺寸、布光、雾效色值）。请把这两份文件当作唯一需求来源；数值冲突时以附件 1 为准。

## 你的任务
编写一套 Unreal Editor Python 脚本包 `cocoon_blockout`，一键或分层生成整个白盒关卡（几何体占位 + 白盒材质 + 相机 + 光照 + 雾效），并支持后期按资产清单导入正式资源、替换白盒。

## 硬性技术约束
1. 只用 UE 自带的 `unreal` 模块和 Python 标准库，不依赖 pip 包。
2. 用新版子系统 API：`unreal.EditorActorSubsystem`、`unreal.EditorAssetSubsystem`、`unreal.LevelEditorSubsystem`、`unreal.UnrealEditorSubsystem`；不要用已弃用的 `EditorLevelLibrary`（只有新 API 确实缺失时才回退，并加注释）。
3. 单位：config 里一律写米(m)，脚本内部统一用 `m()` 转成厘米(UU)。坐标系 +X 前 / +Y 右 / +Z 上，相机在原点朝 +X。
4. 基础网格用引擎自带：`/Engine/BasicShapes/Cube|Cylinder|Sphere|Cone|Plane`（默认尺寸 100cm，Cylinder 轴向为 Z，Plane 为 100×100）。Scale = 目标尺寸(cm) / 100。
5. 空心喷口、斜切岩块：如果 Geometry Script 插件可用（运行时检测），就用 DynamicMesh 生成并保存为 `SM_BO_*` 资产；不可用时回退成基础图元组合（外圆柱 + 内侧深色/弱自发光圆盘做出“空心”的读感），并在日志里打 warning。
6. 幂等：每个生成模块运行前，先删除同时带有 `BO_Generated` 和 `Layer_Lx` 标签的 Actor，再重新生成。所有改动包进 `unreal.ScopedEditorTransaction`，支持 Ctrl+Z。
7. 每个生成的 Actor 都要：
   - Label 按 `{Layer}_{Category}_{Name}_{Index:03d}`
   - Outliner 文件夹 `RustAnchor/{LayerFolder}/{Category}`
   - Tags：`BO_Generated`、`Layer_Lx`、`Cat_{Category}`
   - 白盒用 StaticMeshActor 的 Mobility 设为 Static；灯光按需设为 Movable/Stationary
8. 随机布置（岩石、集装箱、尖岩）全部用 `random.Random(config.SEED + 模块偏移)`，保证结果可复现。
9. 颜色：config 里写 sRGB Hex，`utils.hex_to_linear()` 必须做 sRGB→Linear 的 gamma 转换（不能只除以 255）。
10. 代码规范：Python 3.9+、类型注解、每个函数写 docstring；关键几何计算（旋转对齐、悬链线、贝塞尔）写注释说明公式。不要省略代码，不要用 "..." 代替实现。

## 包结构（必须按这个结构）
Content/Python/cocoon_blockout/
  __init__.py
  config.py            # 所有可调参数：坐标、尺寸、数量、色板、光照、雾效、种子
  utils.py             # 公共工具（见下方）
  s00_setup_folders.py # 按附件 1 第二节创建 /Game/Cocoon/... 目录
  s01_materials.py     # 母材质 + 按色板批量生成 MI
  s02_camera.py        # CineCamera
  s03_L6_sky.py
  s04_L4_hero.py
  s05_L1_foreground.py
  s06_L3_settlement.py
  s07_L2_terrain.py
  s08_lighting.py
  s09_atmosphere.py
  s10_L5_background.py
  s11_validate.py
  s12_import_assets.py
  s13_replace_blockout.py
  run_all.py           # run(only: list[str] | None = None)，only 可为 ["L4","L3","LIGHT"...]
  data/asset_manifest.csv

## utils.py 必须提供的函数
- m(v) -> float：米转厘米
- vec(x, y, z) -> unreal.Vector（入参为米）
- hex_to_linear(hex_str, alpha=1.0) -> unreal.LinearColor
- load_mesh(shape: str) -> unreal.StaticMesh
- spawn_mesh(shape, label, layer, category, location_m, rotation, scale_or_size_m, material=None) -> unreal.StaticMeshActor
- spawn_actor(cls, label, layer, category, location_m, rotation) -> unreal.Actor（灯光、雾、相机等通用）
- clear_layer(layer: str)：按标签删除
- place_cylinder_between(p0_m, p1_m, diameter_m, ...)：在两点之间放一根圆柱（把默认 Z 轴对齐到 p1-p0，用 unreal.MathLibrary.find_look_at_rotation 或手算，并说明 Cylinder 的 Z 轴需额外 pitch 修正）——船体分段、电塔斜杆、电缆、支架都会用到
- bezier2(p0, p1, p2, t) / bezier_points(..., n)：二次贝塞尔采样
- catenary_points(p0, p1, sag_m, n)：两点间悬链线（可用抛物线近似，写清公式）
- hull_point(t) / hull_frame(t)：沿巨舰轴线 t∈[0,1] 返回中心点，以及前/右/上三个方向，供 L3、L4 共用
- log(msg)、warn(msg)：统一前缀 [CocoonBO]

## 交付方式
我会分 A~E 五批向你要代码。每批：
1. 先用不超过 10 行列出本批文件和设计要点；
2. 然后给出每个文件的完整代码（每个文件一个代码块，代码块第一行写文件相对路径注释）；
3. 最后给出 UE 内的运行命令和“预期结果检查清单”。
如果某个 API 在 UE <UE_VERSION> 里可能有差异，在代码里用 try/except + hasattr 做兼容，并在说明里指出来。

读懂需求后，先回复：（1）你对坐标系和 6 个层级布局的理解（简表）；（2）你认为需求里有歧义、需要我确认的点（最多 5 条）。暂时不要写代码。
```

---

## 【分批任务 A】框架 + 材质

```
开始第 A 批：config.py、utils.py、s00_setup_folders.py、s01_materials.py、run_all.py、__init__.py。

要求：
- config.py 写全附件 1 第 0 节的坐标表、第五节的色板，以及附件 2 里所有尺寸区间（区间写成 (min, max) 元组），分区块用注释隔开：CAMERA / L1~L6 / LIGHTING / FOG / SEED / PATHS。
- s01_materials.py 用 unreal.MaterialEditingLibrary 生成：
  1) M_BO_Master（Opaque，DefaultLit）：VectorParam BaseColor、ScalarParam Roughness(默认0.85)、Metallic(0)、VectorParam EmissiveColor、ScalarParam EmissiveStrength(0)；Emissive = EmissiveColor × EmissiveStrength。
  2) M_BO_Translucent（Translucent，Surface TranslucencyLightingVolume）：BaseColor、Opacity、EmissiveStrength。
  3) M_BO_Sky（Unlit，并尽量开启 Is Sky；不支持就关闭 fog 相关选项并给出说明）：Color、FresnelRimColor、RimPower，用 Fresnel 做右上方的边缘亮带。
  4) 按 config.PALETTE 批量创建 MI_BO_*；已存在就更新参数，不重复创建。
  所有资产保存到 /Game/Cocoon/Blockout/Materials/ 并调用 save。
- run_all.run(only) 按 s00→s13 的顺序执行（s12/s13 默认跳过，需要显式传入），每个模块单独 try/except，失败不影响后续模块，最后打印汇总。
```

## 【分批任务 B】相机 + 天球 + 巨舰（L6 / L4）

```
开始第 B 批：s02_camera.py、s03_L6_sky.py、s04_L4_hero.py。

s02_camera：
- 生成 CAM_RustAnchor_Main（CineCameraActor），焦距取 config 值（默认 26mm），Filmback 36×24，关闭自动对焦，手动对焦距离 150m，光圈 f/8；可选：把视口 pilot 到该相机。

s03_L6_sky：
- 按 config 的方向（Yaw/Pitch）和距离（≈20km）放置轨道天球 Sphere，半径 8km，使用 MI_BO_L6_Sphere / M_BO_Sky；关闭投射阴影；设置足够的 bounds / cull distance，避免被远裁剪面裁掉。打印实际角径并与“画面宽 70%”做对比。

s04_L4_hero：
1) 船体：沿 hull_point(t) 分 12 段圆柱，半径在 26/29m 间交替做阶梯装甲，段与段之间加窄环（半径+1.5m、长 3m）；船顶加一条脊线 Box。
2) 引擎喷口：船尾端面 2×2 排布 4 个，直径 16m、深 25m，轴线沿船体反向；先尝试 Geometry Script 空心管（壁厚 1.2m），失败就回退成组合图元。内壁用 MI_BO_L4_EngineInner。
3) 电塔 5 座：在 t = config 列表位置，塔顶高度 = 船脊 + 15~20m，高度从 45 递减到 35m；每座由 4 根向上收拢的斜腿（place_cylinder_between）+ 2~3 层横撑 + 顶部横担组成；横担两端放紫色自发光小球（MI_BO_FX_Arc）。
4) 电缆：相邻塔横担端点之间用 catenary_points 生成，下垂 6~10m，每根 16 段细圆柱（直径 0.3m）；最后一座塔再拉 2 根线到地面聚落方向。
- 所有子件命名示例：L4_Hull_Seg_007、L4_Hull_Ring_003、L4_Engine_Outer_002、L4_Pylon_Leg_013、L4_Cable_S2_008。
```

## 【分批任务 C】前景 + 聚落 + 过渡地貌（L1 / L3 / L2）

```
开始第 C 批：s05_L1_foreground.py、s06_L3_settlement.py、s07_L2_terrain.py。

s05_L1_foreground：
- 前景岩脊：4~5 块不规则岩体，单块 1.5~4m，沿左下→中下斜线排列；用 Cube 非均匀缩放 + 随机旋转（Pitch/Roll ±25°）模拟斜切体，Geometry Script 可用时改用随机切角的 Box。
- 紫色裂隙：在岩块之间放 3~5 条细长发光 Box（宽 0.08m、长 1~3m，MI_BO_FX_Arc），并配 1~2 个紫色 PointLight（这些灯由 s08 统一创建，这里只输出挂点到一个 Python 全局注册表 / 或带 Tag "LightAnchor_Arc" 的空 Actor）。
- 骑手：Capsule 近似（Cylinder + 2 Sphere），坐姿总高 1.45m；摩托：车身 Box 2.2×0.85×0.6、前后轮 Cylinder（直径 0.75m、宽 0.25m）、后尾箱 Box、尾灯小 Box（MI_BO_FX_Tail），整体朝向道路终点。尾灯处放 Tag "LightAnchor_Tail"。

s06_L3_settlement（重点：规律排布）：
- 沿 hull_point(t)，t ∈ config 区间，向相机方向偏移 35~60m，生成 6~9 个“簇”，簇间留 8~20m 空隙形成节奏。
- 集装箱：20ft = 6.06×2.44×2.59m，40ft = 12.19×2.44×2.59m，比例 4:6；每簇 2~4 列，每列堆叠 1~3 层（上层概率递减）；Yaw 取 0°/90° 对齐船轴，再加 ±3° 抖动；颜色在 ContainerA/B/C 中随机；上层可以错位 0.5~2m 制造参差轮廓。
- 高脚棚屋：屋体 4~8m 见方、层高 3m；支腿 4~6 根细圆柱（直径 0.15m，高 2~6m）；单坡屋顶 = 旋转 8~15° 的薄 Box；1~2 个窗户（MI_BO_L3_Window 发光 Box，嵌在面向相机的墙上）；相邻棚屋之间 40% 概率加栈道（宽 1.2m 薄 Box + 栏杆细圆柱）。
- 工业储罐：每 2 簇放 1 个横卧圆柱（直径 3~4m，长 8~12m）+ 两个半球封头 + 2 个鞍座 Box。
- 路灯：沿道路和聚落前沿每 15~25m 一根，杆高 6~8m（直径 0.2m），顶部发光小 Box，并放 Tag "LightAnchor_Warm"。
- 生成结束打印统计：集装箱数 / 棚屋数 / 储罐数 / 路灯数，并确认所有物体距相机在 60~320m 内（超出则 warn）。

s07_L2_terrain：
- 地面：10km×10km Plane（MI_BO_L2_Sand），Z=0。
- 沙丘：8~12 个压扁的 Sphere（半径 15~40m，Z 缩放 0.08~0.15），分布在 25~100m 区间。
- 车辙道路：按 config 的贝塞尔控制点采样 24 段，每段一个薄 Box（宽 5m，厚 0.05m，略高于地面 2cm），朝向切线方向；两侧各一条车辙深色细条。
- 风蚀尖岩：25~40 个 Cone，高 1.5~6m，XY 非均匀缩放 0.4~1.0，倾斜 ±15°；用拒绝采样避开道路走廊（距道路中心线 < 6m 不放）和前景岩脊区域。
```

## 【分批任务 D】光照 + 雾效 + 远景（LIGHT / FOG / L5）

```
开始第 D 批：s08_lighting.py、s09_atmosphere.py、s10_L5_background.py。参数一律从 config 读取。

s08_lighting：
- LGT_Sun：DirectionalLight，Rotation Pitch -30 / Yaw -125（太阳在镜头右前方约 55°，阴影拉向左前），use_temperature=True、temperature=4200，light_color 用 #FFBA85，开启 Atmosphere Sun Light，强度可配置。
- LGT_Sky：SkyLight，real_time_capture=True，Movable，light_color 偏暖砖红（用于让暗部保持 #261311~#3A1E1B 的倾向，参数可调）。
- 暖光：扫描 Tag "LightAnchor_Warm" 的 Actor，在每个位置生成 PointLight（2600K，#FF9B3D~#FFC168 随机插值，衰减半径 12m，cast_shadows=False）；总数超过 config.MAX_WARM_LIGHTS（默认 40）时均匀抽稀，其余只保留自发光。
- 紫光：Tag "LightAnchor_Arc" 及电塔横担端点各放一个 PointLight（#A832FF，衰减 8~15m）。
- 尾灯：Tag "LightAnchor_Tail" 处放小 PointLight（#FF2414，衰减 3m）。
- PPV_Global：无限范围 PostProcessVolume，曝光模式和补偿可配置（默认锁定手动 EV，避免自动曝光干扰白盒判断），轻微暗角。

s09_atmosphere：
- ATM_SkyAtmosphere：提高 Mie Scattering / Mie Absorption 让天空偏红，Rayleigh 颜色往暖色调；参数可配置。
- ATM_HeightFog：ExponentialHeightFog，inscattering 颜色 #8E4438，directional inscattering 颜色 #D4724C，start distance 15m，height falloff 中等偏低（默认 0.12，可调），开启 Volumetric Fog（albedo #C87A5B，extinction scale 可调）。
- ATM_VolCloud：VolumetricCloud，云层底部 / 厚度参数可配置（如果没有合适的云材质，就保持默认材质并在日志里提示后续替换）。
- 注意兼容：不同版本里属性名可能是 fog_inscattering_luminance / fog_inscattering_color，请用 hasattr 做兼容。

s10_L5_background：
- 远景台地：在 1.5~4km 范围、方位 -40°~+40° 之间放 10~14 个平顶山（扁平 Cylinder 或 Cube，高 80~200m，宽 200~800m），左侧略高、右侧被风暴遮挡。
- 风暴漩涡：方位 +10°~+30°、距离 3~5km，用 8~14 张大尺度 Plane 卡片（跨度 300~1500m，MI_BO_L5_Storm 半透明）绕同一中心螺旋分布并面向相机，形成漩涡剪影；颜色在 #7A241A~#A63626 之间插值。
```

## 【分批任务 E】校验 + 导入 + 替换

```
开始第 E 批：s11_validate.py、s12_import_assets.py、s13_replace_blockout.py、data/asset_manifest.csv。

s11_validate：
- 扫描所有带 BO_Generated 的 Actor：检查 Label 是否匹配正则 ^(L[1-6]|LGT|ATM|CAM)_[A-Za-z0-9]+(_[A-Za-z0-9]+)*_\d{3}$（LGT_Sun 这类单例允许没有序号），检查 Tags 是否齐全，检查是否有没指定材质的 StaticMeshComponent。
- 输出每层 Actor 数量、三角面估算、灯光数量（区分是否投射阴影）。
- 检查 /Game/Cocoon 下的资产前缀是否符合规范（SM_/M_/MI_/T_/BP_/NS_/LS_/LV_/MPC_/DT_/SK_）。
- 报告同时打印到日志，并写入 Saved/CocoonBO/validate_<时间戳>.md。

asset_manifest.csv 字段：
asset_name,asset_type,layer,category,source_file,dest_path,replaces_category,pivot_note,status
- 先填 15~20 行示例：船体分段、引擎、电塔、集装箱 20/40ft、棚屋、储罐、路灯、岩石 3 种、台地、骑手、摩托、天球。
- source_file 是相对路径，相对于 UE5/Cocoon/SourceArt/。

s12_import_assets：
- 读取 CSV，对 status=ready 的行用 unreal.AssetImportTask 批量导入 FBX/OBJ（USD 可选），自动开 automated=True、replace_existing=True、save=True；StaticMesh 导入选项里关闭自动生成材质（或可配置），开启 Nanite（可配置）。
- 导入后检查名称前缀，导入成功的行把 status 改成 imported 并回写 CSV（写回前先备份）。

s13_replace_blockout：
- 按 replaces_category 找到带 Cat_xxx 标签的白盒 Actor，把 StaticMesh 替换成正式资产，保留 Transform。由于白盒用了 scale 表达尺寸，需要支持 3 种模式：keep_scale / reset_scale / fit_bounds（按白盒包围盒等比适配），默认 fit_bounds。
- 替换后把 Tag BO_Generated 换成 ART_Placed，避免下次重新生成白盒时被删掉；支持 dry_run=True 只打印不执行。
```

---

## 【报错修复模板】

```
运行 <脚本名> 报错，UE 版本 <UE_VERSION>。
完整 Traceback：
<粘贴>
相关 Output Log 上下文（前后 20 行）：
<粘贴>
请：1) 说明原因；2) 只给出需要修改的函数的完整新代码（不要只给片段）；3) 如果是 API 版本差异，给出兼容写法。
```

## 【构图迭代模板】

```
我截取了当前相机画面（附图），并附上参考图 the-rust-anchor.png。请对比两张图，只通过修改 config.py 的数值来调整：
- 巨舰轴线的起止点 / 下沉量
- 天球方向、距离、半径
- 前景岩脊的范围
- 聚落簇的 t 区间和偏移
请给出修改后的 config 片段，并说明每处修改对应解决哪个构图问题。
```
