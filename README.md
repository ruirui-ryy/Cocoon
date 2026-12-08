# Cocoon（《星骸与光》）

一个设定在垂直戴森球底层荒星的废土科幻游戏项目。当前仓库用于管理**世界观/策划文档**与 **Godot 玩法原型**（本地的 UE5 场景工程与打包产物暂不纳入版本控制）。

---

## 目录结构

```text
Cocoon/
├── docs/                  # 世界观设定、关卡规划与概念图
│   ├── worldbuilding/     # 核心世界观与剧情大纲
│   ├── plans/             # 场景白盒与设计方案
│   └── concept-art/       # 概念参考图
└── Godot/
    └── cocoon/            # Godot 4 玩法原型工程
        ├── scenes/        # 场景文件（含教程关卡与核心物件）
        ├── scripts/       # GDScript 脚本
        └── shaders/       # 着色器（如铁砂地形）
```

---

## 快速开始（Godot 原型）

- **引擎版本**：Godot 4.7（Forward Plus / Jolt Physics）
- **启动方式**：在 Godot 编辑器中导入并打开 `Godot/cocoon/project.godot`，直接运行即可进入引导关卡（`scenes/tutorial/01_Movement.tscn`）。

### 基础操作

| 按键 | 功能 |
| :--- | :--- |
| `W / A / S / D` | 移动 |
| `Space` | 跳跃 |
| `鼠标左键` | 磁控塑形（抬升铁砂） |
| `鼠标右键` | 消磁 |
| `鼠标滚轮` | 调整笔刷大小 |
| `E` | 交互 |
| `R` | 重置地形 |
| `Enter` | 继续教程 |

### 联机竞技

从主菜单进入 **联机竞技**。房主创建断磁环（1v1、BO7）或双极熔炉（2v2、BO9），其他玩家填入房主地址和同一个 UDP 端口（默认 `24707`）。同机测试用 `127.0.0.1`，局域网用房主的局域网地址。跨网段直连需要房主端口可达。房间满员后自动开局。

| 默认操作 | 功能 |
| :--- | :--- |
| `Shift` / `Ctrl` | 滑铲 |
| `1` / `2` / `3`，鼠标左键 | 选择并塑形沙墙、磁坡或垂直磁墙 |
| 鼠标右键 | 按住蓄力，松开发射动能炮。高速放出磁墙后，快速发射可击碎磁墙并反向跳 |
| `E` / `Q` / `F` | 按住磁力牵引 / 切换钢化 / 消磁或拆除未钢化磁墙 |
| `Esc` | 释放鼠标，显示退出房间按钮 |

回合末 20 秒激活核心，单队连续控制 5 秒取胜。时间到按全队剩余生命判定，同血量为平局且不加分。比赛开始后，客户端可在原游戏进程里对同一地址和端口选择 **加入 / 重连**，凭本次连接的凭据恢复席位。服务器检测到掉线后保留 20 秒宽限，存活角色在这段时间仍可受击。

从 `Godot/cocoon` 运行独立服务器和测试。Windows 可将下列 `godot` 替换为本地 Godot 的控制台可执行文件路径。

```sh
godot --headless res://scenes/pvp/PvPLobby.tscn -- --pvp-host=2v2:24707
godot --headless res://tests/movement_layer1_smoke.tscn
godot --headless --fixed-fps 60 res://tests/pvp_smoke.tscn
python tests/run_pvp_network.py --godot /path/to/godot --mode 1v1
python tests/run_pvp_network.py --godot /path/to/godot --mode 2v2 --delay-ms 45 --loss 0.025
```

---

## 文档索引

- [核心世界观设定与第一章大纲](docs/worldbuilding/setting1.md)
- [锈锚镇白盒规划](docs/plans/RustAnchor_Blockout_Plan.md)
- 概念图目录：`docs/concept-art/`
