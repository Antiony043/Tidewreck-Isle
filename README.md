<div align="center">
  <img src="assets/ui/title_island.svg" alt="Tidewreck Isle" width="360" />
  <h1>Tidewreck Isle / 潮痕孤岛</h1>
  <p>简体中文 | <a href="README_EN.md">English</a></p>
  <p>作者：<a href="https://github.com/Antiony043">Antiony043</a></p>
  <p>
    <img src="https://img.shields.io/badge/version-0.1.0-blue" alt="version" />
    <img src="https://img.shields.io/badge/license-AGPL--3.0--only-green" alt="license" />
    <img src="https://img.shields.io/badge/engine-Godot%204.7.2-478cbf" alt="engine" />
    <img src="https://img.shields.io/badge/platform-Windows%20%7C%20Web-2f6f62" alt="platform" />
  </p>
</div>

正俯视硬像素单人海岛生存冒险。漂流到岬灯岛后，从潮水留下的物资起步，解决饮水、食物与营地，探索八个区域，修复废弃中继，并在接应潮窗到来时决定登艇离开或留下生活。

> 本仓库是 **2026-11-30 赛事源码快照**。正式 Windows/Web 试玩包、魔搭创空间入口和演示材料由赛事交付页统一维护；源码启动说明见下文。
>
> 兼容性说明：`project.godot` 的内部工程名保留早期标识，以维持已有本地存档目录不变；对外正式名称统一为“潮痕孤岛 / Tidewreck Isle”。

## 试玩与获取

- 阅读 [PLAYTEST.md](PLAYTEST.md) 了解开局、操作、设施状态、存档和已知边界。
- 本仓库只包含可运行 Godot 工程、确定性素材源、测试和工程工具，不包含 Windows/Web 二进制包。
- 想直接运行源码，按下方“快速开始”准备工具链；首次启动会创建被 Git 忽略的 `.local/` 工作目录。

## 核心体验

- **求生优先**：饮水、食物、保暖、休息、伤病与恢复，资源容器显示真实内容。
- **手工与营地**：制作、建营、修理、种植、捕鱼、套索、烹饪、烧制与设施状态反馈。
- **八区探索**：海岸、林地、旧渔村、湿地、山脊、中继站、采石场与黑潮入海口，逐步记录地图和日记。
- **可选逃离**：修复中继、预约潮窗、在接应海湾发信并守湾，最终登艇离开或留岛。
- **统一表现**：硬像素角色、建筑、地图、背包、工位和结局画面共用同一视觉语言。
- **双平台工程**：同一 Godot 项目导出 Windows 独立程序与单线程 Web，不依赖外部玩法后台。

## 操作

| 操作 | 按键 |
| --- | --- |
| 移动 | `WASD` / 方向键 |
| 疾跑 / 潜行 | `Shift` / `Ctrl` |
| 交互 | `F` |
| 背包 | `E` |
| 显式使用一份 / 建造旋转 | `R` |
| 制作 | `C` |
| 建造营地设施 | `B` |
| 地图 / 日记 | `M` / `J` |
| 照明 | `L` |
| 快速保存 / 打开快速槽 | `F5` / `F9` |
| 暂停 / 设置 | `Esc` |

左键或双击不会自动吃喝。先在背包选择物品并绑定到六格快捷栏，再按 `R` 明确使用。

## 快速开始

需要 Windows x86_64、PowerShell 5.1+、Python 3.11+、Git。Godot 4.7.2 Standard、GUT 9.7.1、Python 依赖和导出模板由 `tools/bootstrap.ps1` 按锁定版本安装到 `.local/`。

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/bootstrap.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tools/project.ps1 run
```

使用编辑器：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/project.ps1 editor
```

## 构建与验证

```powershell
# 文档/资源导航、工具测试、格式、lint 与引擎类型检查
powershell -NoProfile -ExecutionPolicy Bypass -File tools/project.ps1 check

# 日常定向 GUT；跨系统问题或最终候选才使用不带筛选的全量测试
powershell -NoProfile -ExecutionPolicy Bypass -File tools/project.ps1 test -TestPath res://tests/integration/test_departure.gd

# 导出正式 Windows / 单线程 Web
powershell -NoProfile -ExecutionPolicy Bypass -File tools/project.ps1 export -Platform Windows
powershell -NoProfile -ExecutionPolicy Bypass -File tools/project.ps1 export -Platform Web
```

导出会刷新 `BUILD` 与 `SHA256SUMS.txt`，记录来源提交、内容版本、完整载荷大小和 SHA256。`smoke` 只证明独立启动和退出，不代替输入、画面、存档、音频或性能验收。

## 工程结构

```text
src/       玩法、会话、规则、UI、世界与存档
scenes/    Godot 场景
data/      物品、配方、建筑与生态定义
assets/    硬像素美术、确定性绘制源、音频、字体与来源说明
tests/     GUT 单元/集成测试和工程工具测试
tools/     固定工具链、检查、导出与公开快照脚本
```

- <a href="ARCHITECTURE.md">ARCHITECTURE.md</a>：技术职责、状态归属与恢复边界
- <a href="GAME_DESIGN.md">GAME_DESIGN.md</a>：完整玩法、区域、设施与验收范围
- [PLAYTEST.md](PLAYTEST.md)：试玩步骤和反馈信息
- [THIRD_PARTY.md](THIRD_PARTY.md)：第三方组件、字体和许可

## 技术栈

- Godot 4.7.2 Standard，静态类型 GDScript，Compatibility 渲染器
- 1280×720 世界视口、硬像素最近邻采样、确定性 SVG/绘制脚本
- GUT 9.7.1、gdtoolkit 4.5.0、Python 3.11+
- Windows x86_64 独立程序与单线程 Web 导出

## 当前范围

当前快照覆盖可玩的开局求生、探索、工位、背包/快捷栏、地图/日记、设施生产与修理、中继修复、救援预约、海湾发信和结局系统。完整长期平衡、全岛逐区深挖、完整自然两尾声回归、目标平台性能和辅助功能验收仍在继续；赛事提交材料会按实际验证范围表述。

## 许可

Copyright (C) 2026 [Antiony043](https://github.com/Antiony043)。

本项目自有代码与原创素材采用 [GNU Affero General Public License v3.0 only](LICENSE)（`AGPL-3.0-only`）。你可以依照该许可证使用、修改和分发本项目；通过网络提供修改版时，需按 AGPL 的要求向用户提供对应源码。

第三方引擎、测试框架和字体继续遵循各自许可，详见 [THIRD_PARTY.md](THIRD_PARTY.md) 与素材旁的 `SOURCE.md`。

## AI 协作说明

项目由人工确定方向，并通过 Codex/AI 编程会话协助完成代码、测试、文档、确定性像素绘制与调试。AI 提供实现和检查建议；产品取舍、运行证据、文件选择和最终提交由作者控制。本仓库不包含凭据、玩家存档或私有开发历史。