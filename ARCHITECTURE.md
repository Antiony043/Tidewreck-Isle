# 技术架构

本页只记录稳定的技术选择与状态归属。完整玩法在[设计稿](GAME_DESIGN.md)，实际进度在状态页，文件入口在项目地图，字段/迁移合同在contracts。

## 技术栈

| 部分 | 决定 |
| --- | --- |
| 引擎与语言 | Godot4.7.2 Standard、静态类型GDScript、Compatibility |
| 世界与界面 | TileMapLayer/TileSet、CharacterBody2D；1280×720世界渲染、zoom2、640×360逻辑范围，根UI独立缩放 |
| 内容 | 自定义Resource与文本tres，稳定定义ID，共享定义只读 |
| 几何与导航 | WorldGrid统一地形/占位/门/地板，AStarGrid2D路线缓存 |
| 行为 | 本地状态机与感知规则；运行时大模型NPC不在当前实现中 |
| 文件 | FileAccess/带版本JSON、校验与备份；ConfigFile设置独立于世界档 |
| 检查与交付 | GUT、Python unittest、gdtoolkit、引擎类型检查；Windows独立EXE与同工程单线程Web |

版本/哈希只有[工具锁](tools/toolchain.lock.json)维护；决策理由见ADR0001，视口采样与测量见ADR0002。制作软件按实际使用记录，不把计划工具写成运行依赖。

## 装配与状态归属

```mermaid
flowchart LR
    App[AppRoot 菜单/设置/会话切换] --> Session[GameSession 装配/统一推进]
    UI[输入与界面请求] --> Session
    Session --> Rules[所属规则与状态]
    Data[只读内容定义] --> Rules
    Rules --> Views[世界/UI/动画/声音]
    App --> Restore[完整候选恢复]
    Restore --> Session
```

| 状态 | 所属实现 |
| --- | --- |
| 新世界与内容 | DefinitionRegistry/IslandLayout只读；NewGameFactory装配初始实例 |
| 世界和环境 | WorldState/EntityRegistry拥有实体与采集预算；WorldClock/WeatherSystem/TideSystem提供统一时间环境 |
| 库存与动作 | InventoryService拥有实例、容量和锁；ReservationService拥有正式动作及一次结算；SupplyActions协调用物/制作，CraftingService负责配方产出 |
| 设施与几何 | BuildingService/PlacementRules拥有设施/占位/入口；FacilityService及状态对象拥有生产，FacilityContents统一取回/残骸；FixedInteriors拥有固定室内 |
| 战斗与种群 | IslandCombat/BowCombat/HostileArrows结算；会话私有EcologySchedule持有近远选择与余量；单体拥有行为，WildlifeControls/FaunaControls/HumanControls拥有来源、世代、尸体和再生 |
| 探索与救援 | ExpeditionLog拥有知识；RescueEventService拥有预约/接应；BaySignal协调现场守湾，CampEvents协调常态出征 |
| 装备与地面袋 | EquipmentService保存对真实背包物品的引用；PortableLights保存物品燃料；GroundItems只拥有袋ID/创建时间/图像，物资本身归原库存 |
| 文件与恢复 | SaveRepository拥有封套/文件策略；SessionRestorer校验并恢复候选；IslandRestorer重建岛屿/设施及实体库存关系 |

界面只请求规则并读取结果，查询/绘制/提示没有结算副作用。共享定义不存运行数量/耐久。派生缓存不成为第二份持久状态，新增模块须有实际复用、状态所有权或生命周期理由。

## 空间、时间与恢复

地表和两洞共享网格但空间隔离；视线、寻路、声音、灯光和保护点均依据`space_at`。门户只移动玩家，不为NPC加跨洞传送边。洞内环境只影响玩家，地表设施继续用原天气。新世界/恢复完成最终几何后预建导航，真实占位变化才使缓存失效。

发现与执行分离；设施使用实体入口或更近的现有室内床位，统一2.5米和LOS。展示图不能另造碰撞/可达规则。床的天气/敌人/伤势条件、火的燃烧条件仍由所属规则校验。

桶与笼在实际收支和生产阶段变化时通知会话。岛上图像和已打开的工位摘要共用同一选帧逻辑，读档按实际余水、结晶、可取渔获和布笼状态重建。四穴作物分别随生长阶段更新。箱盖只在查看该箱时打开。

GameSession统一推进现实秒与游戏分钟，战斗与守湾共用时步；睡眠12倍仍分步结算天气/生存/生产/威胁。暂停、死亡和关闭停止推进，UI/动画/音频不维护第二套业务时钟。

EcologySchedule在玩家同空间48米内选最多32个近活跃体，含守湾演员；其余按整秒推进并保存未满一秒的余量。常规生态使用睡眠倍率后的AI秒，守湾演员使用现实秒。离散线索与命中先同步旧时间，最终命中几何仍由战斗重查；具体状态与恢复顺序见生态合同。

存档记录稳定ID与普通数据，不保存Node路径、Resource实例、按键状态或缓存。外部数据在负责约束的入口校验一次，完成动作复查动态条件。AppRoot仅在候选全部成功后替换旧会话，失败保留现会话与原文件。合法零剩余动作可以恢复且只结算一次；旧营地不因新室内墙而被删除。

## 表现与平台

PlayerHUD只投影正式生存状态，不持有第二份数值或动作计时。角色状态、环境信息与六格快捷栏分别贴角布局，世界视口保持完整；次要零值按需隐藏，详细状态可悬停查看，普通通知限时退场，危险提示持续跟随实际状态。

SessionFeedback从ReservationService读取正式当前动作；`supplies.active`只提供起始身份，不能当实时余时。角色动画、世界条与PlayerAudio都消费这份状态；脚步依据真实位移，声音只改播放副本，不发奖或推进动作。

生态步态由实际路径段步程驱动，前摇/挥击/收招读取正式余时及锁点；图形朝向不回写感知。BayRaider在原规则step外统一收束表现，避免多个早退遗漏刷新，原命中/退却/0秒语义与快照保持原样。换图的脚点、血条和警示依据实际帧尺寸校对。

制作列表与世界条共用配方标题查询，按正式定义和批数呈现产物/总量；不把显示名称写入动作或存档。世界条跟随界面/文字缩放，在角色上方为底部提示留出空间。

AppRoot持有Soundscape，按真实地区/昼夜/天气/威胁/救援切配乐与环境；五路总线由独立设置拥有。Web焦点要区分DOM离开和Godot内部Popup，不能只凭Window事件认定浏览器已失焦。当前包的Firefox单击/双击与欠验情况以Web验收为准。

WorldScenery一次装配静态地表，WorldView负责树冠/地板表现，FixedInteriors负责结构/屋顶；地图只投影已知信息，不靠浏览解锁知识。UX要求仍须用正式包实际画面与输入验收。

桌面与Web共享规则/状态，浏览器存储、音频、焦点、iframe和性能分别验收。没有为参赛另建玩法后台；AI NPC仅在用户明确选择后，通过受限规则行动接口接入。公开部署及赛事提交由项目作者决定；公开源码快照采用 AGPL-3.0-only。
