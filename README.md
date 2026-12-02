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

---

## 文档索引

- [核心世界观设定与第一章大纲](docs/worldbuilding/setting1.md)
- [锈锚镇白盒规划](docs/plans/RustAnchor_Blockout_Plan.md)
- 概念图目录：`docs/concept-art/`
