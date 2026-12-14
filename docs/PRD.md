# 小樱桌面宠物（Sakura Desktop Companion）产品需求文档（PRD）

- **文档版本**：v1.0
- **对应工程基线**：v0.2.0（`DeskSaw-完整项目` / Godot 4.7.2 .NET）
- **目标平台**：Windows 10 / 11（64-bit Desktop）
- **文档定位**：本 PRD 为后续所有迭代开发的**唯一基准规格说明书**。涵盖现有能力盘点、现存缺陷修复清单、目标系统架构、核心功能详细规格、数据结构标准及分阶段研发路线图。

---

## 1. 产品概述与定位

### 1.1 产品愿景
打造一款**兼具情感陪伴温度与轻量桌面效率**的像素风魔法少女桌面宠物（「小樱 / Sakura」）。她安静地栖息在用户的 Windows 桌面上，不抢占注意力、不制造打卡焦虑，在用户点击互动、专注学习工作或日常闲暇时提供自然灵动的动画反馈、有记忆的 AI 对话、温和的番茄钟陪读以及安全的桌面文件整理辅助。

### 1.2 核心设计原则
1. **温和陪伴，绝不打扰（Non-Intrusive First）**：无弹窗轰炸、无惩罚性数值归零、无催促式提醒文案；非交互区域 100% 鼠标穿透，全屏工作/游戏时自动静默。
2. **开箱即用，渐进增强（Zero-Setup to Deep AI）**：无本地显卡或未安装 Ollama 的普通用户可通过云端 API 或内置状态感知台词库直接获得完整陪伴体验；进阶用户可一键连接本地 Ollama。
3. **单角色精品化架构（Pure Sakura Architecture）**：彻底聚焦「小樱」现代桌宠体验，剥离并归档早期开源底座 `DeskSaw` 的物理肢体生物（Expie）、整蛊道具与旧版调试控制台，保持代码库干净可维护。
4. **Windows 原生级桌面融合（Native Windows Feel）**：完善的 Win32 分层窗口穿透、系统托盘常驻、任务栏顶边站立吸附、多显示器适配与低功耗后台运行。

---

## 2. 现有功能盘点与代码审计（v0.2.0 基线）

### 2.1 已实现能力清单

| 模块 | 现有脚本 / 资源路径 | 当前实现状态说明 |
| :--- | :--- | :--- |
| **透明置顶与穿透窗口** | `Scripts/preload/TransparentWindow.cs`<br>`project.godot` | 基于 Win32 `SetWindowLong` (`WS_EX_LAYERED \| WS_EX_TRANSPARENT`) 实现无边框置顶透明窗口；闲置 `45 FPS` / 交互 `60 FPS` 动态切换。 |
| **角色分层渲染与特效** | `scenes/sakura_pet.tscn`<br>`Scripts/sakura_pet_v2.gd`<br>`Scripts/sakura_effects.gd` | 由 `Wings`（翅膀呼吸扇动）、`Body`（主体贴图）、`StaffEffects`（法杖微浮）三层 `Sprite2D` + 环绕像素星星程序化绘制组成；支持闲置呼吸浮动、随机左右走动、左键拖拽移动。 |
| **快捷交互与气泡系统** | `Scripts/sakura_pet_v2.gd` | 左键单击小樱切换顶部 5 按钮快捷栏（`抚摸`、`投喂`、`休息/醒来`、`对话`、`陪读`）；支持自适应驻留时长的粉色像素风头顶气泡与状态文字显示。 |
| **基础四维状态存储** | `Scripts/preload/sakura_state.gd` | 持久化 `user://sakura_state.json`，包含 `mood`（心情）、`hunger`（饱腹）、`energy`（精力）、`affection`（好感度）、`companion_value`（陪伴值）；每 20 秒在线衰减/睡眠恢复一次，精力 `< 12` 自动入睡。 |
| **本地 AI 对话与记忆** | `Scripts/preload/ollama_memory.gd`<br>`Scripts/ui/ollama_chat.gd` | 连接本地 Ollama `/api/chat`（默认 `llama3.2`），持久化最近 24 条消息、最多 20 条用户事实（`/remember` 或输入框添加）及自定义人设；主动互动与自发闲聊会自动注入当前四维状态摘要。 |
| **番茄钟陪读（v1）** | `Scripts/impo/study_companion.gd` | 固定 `25 分钟专注 + 5 分钟休息` 循环，专注期间切换暖色滤镜、接管自发气泡频率（每 10 分钟温和陪伴台词），每完成一轮静默结算 `+25 陪伴值`。 |
| **下载目录分类整理（v1）** | `Scripts/preload/desktop_organizer.gd` | 扫描 `%USERPROFILE%\Downloads` 下图片、视频、音频、文档、压缩包、安装包 6 类扩展名，支持「预览统计 -> 确认移动到分类子目录」两步操作。 |
| **关键帧规范与图层资产** | `assets/concepts/actions/`<br>`assets/concepts/layers/` | 已沉淀 `idle/blink/pet/eat/sleep/talk` 单张透明 PNG 及 `GENERATION_WORKFLOW.md` 多帧关键帧生成标准。 |

### 2.2 现存缺陷与技术债（Phase 0 必改项）

> [!IMPORTANT]
> 以下问题均在当前代码审计中确认，后续开发须在扩展新功能前优先修复。

1. **陪读面板鼠标穿透漏注册（高优 Bug）**：
   - `sakura_pet_v2.gd` 与 `ollama_chat.gd` 均维护了 `GlobalVariable.clickZoneSum`，但 `study_companion.gd` 的计时面板（位于角色下方 `y + 120`，尺寸 `220×116`，底边达 `y + 236`）超出了角色点击框 `_pet_input_rect()`（底边 `y + 200`），且**未注册穿透区域**。在 Windows 下鼠标移至陪读面板下半部分点击「开始/暂停/结束」按钮时会直接穿透到桌面。
2. **引用计数式穿透机制脆弱**：
   - 当前依赖各组件手动增减 `GlobalVariable.clickZoneSum`，一旦任意 UI 节点异常销毁、隐藏顺序错乱或发生边界切换漏扣减，会导致**全局永久无法点击**或**全局锁死桌面鼠标**。
3. **缺少系统托盘与正规退出/找回入口**：
   - 窗口配置了 `minimize_disabled=true` 且隐藏了旧版控制台，用户没有托盘图标可用于退出应用、隐藏桌宠、重置跑出屏幕外的小樱位置或打开全局设置。
4. **聊天窗人设修改保存路径割裂**：
   - `ollama_chat.gd` 中 `persona_input` 位于「记忆与人设」折叠区内，但保存逻辑 `_apply_settings()` 却绑定在下方另一个「Ollama 与整理下载设置」折叠区的「保存」按钮上，用户修改人设后直接关闭会导致修改丢失。
5. **AI 请求通道未隔离**：
   - `OllamaMemory` 使用单一 `busy` 布尔锁与全局信号 `response_received`。当后台自发闲聊请求正在等待响应时，用户在聊天窗点击发送会被静默吞掉；反之聊天响应也可能错误触发状态覆写。
6. **文档与快捷键失步**：
   - `README.md` 仍描述 `F1/F2/F3` 快捷键与左键直接抚摸，但 `sakura_pet_v2.gd` 实际未绑定 `F2/F3` 且左键逻辑已改为展开快捷菜单。
7. **旧版 DeskSaw 冗余代码混杂**：
   - `Scripts/impo/`、`Scripts/nimpo/`、`scenes/objects/`、`scenes/OLD/` 及多个 Autoload（`CommandsGlobal`、`Console`、`VersionNotifier`、开发期 `_mcp_game_helper`）仍驻留运行时，增加启动开销与维护复杂度。

---

## 3. 目标系统架构与交互分层设计

### 3.1 总体模块架构图

```mermaid
flowchart TD
    subgraph Shell["Windows 桌面壳层 (C# / Godot DisplayServer)"]
        TW["TransparentWindow.cs\n(Win32 分层透明置顶 & 帧率调度)"]
        IRM["InputRegionManager\n(统一 UI/角色矩形注册与穿透判定)"]
        TRAY["SystemTrayManager\n(StatusIndicator 托盘图标与原生菜单)"]
    end

    subgraph Core["小樱核心表现层 (Sakura Core)"]
        CTRL["SakuraController\n(主状态机 / 拖拽吸附 / 行为调度)"]
        ANIM["SakuraAnimator\n(多帧关键帧播放 / 图层合成 / 粒子特效)"]
        AUDIO["SakuraAudio\n(交互音效 / 环境提示音 / 可选 TTS)"]
    end

    subgraph Domain["业务与陪伴服务层 (Autoload Services)"]
        STATE["SakuraState\n(四维数值 / 好感等级 / 背包 / 离线结算)"]
        LLM["LLMService\n(Ollama + 云端 OpenAI API + 离线台词降级)"]
        MEM["MemoryStore\n(身份锚点 / 用户事实库 / 对话历史)"]
        STUDY["StudyCompanion v2\n(自定义番茄钟 / 任务标签 / 专注统计)"]
        CARE["CareReminder\n(轻量待办 Todo / 喝水久坐熬夜关怀)"]
        ORG["DesktopOrganizer v2\n(多目录规则分类 / 冲突保护 / 一键撤销)"]
    end

    subgraph UI["分层像素 UI 层 (CanvasLayer)"]
        L1["L1 轻交互层\n(头顶气泡 / 快捷动作栏 / 状态悬浮卡)"]
        L2["L2 功能面板层\n(魔法信箱对话 / 陪读面板 / 背包投喂 / 设置中心)"]
    end

    IRM --> TW
    TRAY --> CTRL
    TRAY --> UI
    CTRL --> ANIM
    CTRL --> AUDIO
    CTRL <--> STATE
    CTRL <--> LLM
    LLM <--> MEM
    STUDY <--> STATE
    CARE <--> STATE
    UI <--> Domain
    UI --> IRM
    CTRL --> IRM
```

### 3.2 三级交互体验分层规范

| 层级 | 包含元素 | 出现时机 | 鼠标穿透与焦点规则 |
| :--- | :--- | :--- | :--- |
| **L0 静默陪伴层** | 小樱角色本体、环绕微星粒、睡眠 `Zzz` 动效、专注姿态滤镜 | 常驻桌面 | 仅角色碰撞包围盒（随缩放动态计算）拦截鼠标事件，其余屏幕区域 100% 穿透到底层软件；不抢夺当前活动窗口键盘焦点。 |
| **L1 轻交互层** | 头顶说话气泡、悬停数值胶囊条、点击呼出的快捷动作栏、右键上下文菜单 | 鼠标悬停/左键点击/右键点击或状态触发时 | 气泡与悬停数值条设为 `MOUSE_FILTER_IGNORE`（可穿透点击）；快捷动作栏注册到 `InputRegionManager`，点击外部或执行动作后自动收起。 |
| **L2 功能面板层** | 魔法信箱（AI 对话窗）、陪读计时与统计面板、点心背包抽屉、文件整理预览窗、全局设置中心 | 用户主动从快捷栏、快捷键或系统托盘打开 | 面板打开期间自动向 `InputRegionManager` 注册自身 `get_global_rect()`；支持拖拽标题栏移动面板位置，按 `Esc` 或右上角 `×` 关闭并立即释放穿透区域。 |

### 3.3 统一穿透区域管理器（`InputRegionManager`）设计
废弃所有脚本中手动加减 `GlobalVariable.clickZoneSum` 的逻辑，改为**声明式注册表机制**：
- 任何需要接收鼠标输入的对象（小樱本体、快捷菜单、聊天窗、陪读面板、背包面板、弹窗）只需调用：
  - `InputRegionManager.register_control(control: Control)`（自动读取 `control.is_visible_in_tree()` 与 `control.get_global_rect().grow(4.0)`）
  - 或 `InputRegionManager.register_rect_provider(id: int, callable: Callable)`
- `InputRegionManager` 在 `_process` 中自动清理已销毁（`!is_instance_valid`）的节点，计算当前鼠标全局坐标是否命中任意活跃区域，并将布尔结果同步给 `TransparentWindow.SetClickThrough(!hit)`。从根源上消灭穿透锁死与漏注册问题。

### 3.4 旧版 DeskSaw 遗留清理计划
- **移除/归档场景**：`scenes/OLD/`、`scenes/legacyObjects/`、`scenes/objects/`、`scenes/sawianBase*.tscn`、`scenes/theThing.tscn`。
- **移除/归档脚本**：`Scripts/impo/` 下除重构后的主场景与陪读逻辑外的 Expie 物理/肢体/伤害脚本（`behavior.gd`, `damageHandler.gd`, `dragExp.gd`, `faceSys.gd`, `skinSpawner.gd` 等）、`Scripts/nimpo/` 下旧控制台与旧弹窗脚本。
- **精简 Autoload**：移除 `VersionNotifier`（指向原版作者 GitHub）、`Console`、`CommandsGlobal`；导出 Release 包时禁用 `_mcp_game_helper`（`addons/godot_ai`）。

---

## 4. 核心功能详细需求规格

### 4.1 模块一：桌面基础体验与系统托盘（Shell & Tray）

#### 4.1.1 Windows 系统托盘常驻
使用 Godot 4 原生 `StatusIndicator` 节点配合 `PopupMenu` 实现系统托盘图标与右键菜单：
- **左键单击托盘图标**：若小樱当前隐藏则显示并置顶；若已显示则唤出/聚焦快捷菜单。
- **托盘右键菜单项**：
  1. `显示 / 隐藏小樱`
  2. `召唤回屏幕中央`（解决分辨率切换或多屏拔插后桌宠跑到屏幕外的问题）
  3. `打开魔法信箱（对话）`
  4. `开启 / 查看陪读番茄钟`
  5. `免打扰模式`（勾选开关：开启后暂停自发走动、自发气泡与所有音效）
  6. `锁定位置`（勾选开关：开启后禁止鼠标左键拖拽移动，防误触）
  7. `全局设置...`
  8. `退出小樱`（执行完整存档后安全退出进程）

#### 4.1.2 桌面物理、吸附与多屏适配
- **任务栏顶边吸附**：读取当前所在显示器的 `DisplayServer.screen_get_usable_rect()`，识别任务栏顶边为「桌面地面线（Floor Y）」。拖拽释放时，若小樱脚底距离任务栏顶边 `< 48 px`，自动平滑下落吸附并站立在任务栏上方；若在屏幕中上部释放，可选择「自由悬浮驻留」或「缓落回任务栏」（可在设置中切换，默认支持任意位置驻留 + 靠近任务栏自动吸附）。
- **角色缩放与位置持久化**：
  - 支持 `50% ~ 150%`（步进 `10%`）角色整体缩放，碰撞检测框、气泡锚点偏移量随缩放系数等比缩放。
  - 每次拖拽结束、显示器切换或缩放变更后，自动保存当前显示器索引 `monitor_index`、归一化/绝对坐标 `pet_position` 与 `pet_scale`，下次启动原位恢复（若启动时坐标越界则自动修正至安全区内）。
- **全屏免打扰自动感知（Windows）**：
  - 在 `TransparentWindow.cs` 中通过轻量 Win32 API（每 3 秒检测一次前景全屏独占/无边框全屏窗口，排除桌面 `Progman`/`WorkerW`）自动进入「临时静默态」，不主动弹气泡、不发声，退出全屏后自动恢复。
- **电源与帧率优化**：
  - 交互/拖拽/播放动作过渡时：`60 FPS`
  - 常态待机与鼠标穿透时：`30 ~ 45 FPS`
  - 睡眠状态（`SLEEPING`）或隐藏到托盘时：`15 FPS`（隐藏时暂停 `_draw` 与图层动画计算）

#### 4.1.3 交互手势与快捷键规范
- **左键单击角色**：展开 / 收起快捷交互栏（或可配置为「左键单击直接抚摸，右键单击打开交互菜单」，**推荐默认改为：左键单击抚摸互动 + 右键单击角色弹出交互菜单**，更符合主流桌宠直觉，同时在设置中保留开关）。
- **左键按住拖拽（移动 > 12px）**：提起小樱移动位置（播放 `drag` 惊讶/飞起动画）。
- **滚轮（按住 `Ctrl` + 鼠标滚轮悬停角色）**：快捷微调小樱显示大小（可在设置中开关）。
- **可选全局/窗口快捷键**（默认仅应用聚焦时生效，避免污染用户其他软件快捷键）：`Esc` 关闭当前打开的 L2 面板。

---

### 4.2 模块二：角色视觉、逐帧动画与声音表现（Visuals & Audio）

#### 4.2.1 多帧关键帧动画系统（`SakuraAnimator`）
严格对接 `assets/concepts/actions/GENERATION_WORKFLOW.md` 资产规范（`1254×1254` 透明 Alpha PNG，固定脚底基准线，纯主体不含翅膀与法杖）：
- **双轨资源兼容加载机制**：
  1. 优先扫描 `res://assets/concepts/actions/keyframes/<pose_name>/` 下的序列帧（如 `blink_01.png`, `blink_02.png`, `blink_03.png`），自动构建运行时帧序列。
  2. 若该动作尚无多帧目录，自动回退读取 `res://assets/concepts/actions/<pose_name>.png` 单帧贴图。
  3. 若单帧贴图亦不存在，安全回退至 `idle` 帧，绝不报错或闪烁。

#### 4.2.2 动作状态机与播放规格表

| 动作标识 (`pose`) | 触发状态 / 条件 | 建议帧数 & 帧率 | 循环模式 | 优先级 | 视觉与粒子叠加效果 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `idle` | 常态待机 | 2 帧 @ 2 FPS | 循环 | P0（最低） | 翅膀舒缓扇动、环绕星粒 |
| `blink` | 待机每 4~8 秒随机（80% 概率） | 3 帧 @ 10 FPS | 单次 → 回 `idle` | P1 | 保持基础图层微动 |
| `wink` | 待机随机（20% 概率）或高好感闲聊 | 3 帧 @ 6 FPS | 单次 → 回 `idle` | P1 | 飘出 1~2 颗小星星粒子 |
| `hungry` | 待机且 `hunger < 25` 时周期触发 | 2 帧 @ 3 FPS | 持续 3s → 回 `idle` | P1 | 翅膀扇动放缓 |
| `walk` | 自发水平漫步移动时 | 2~4 帧 @ 6 FPS | 循环（移动中） | P2 | 根据目标方向水平翻转 `VisualRoot` |
| `study` | 陪读「专注阶段」持续驻留 | 2 帧 @ 2 FPS | 循环 | P2 | 暖色柔和光晕 `WARM_TINT`，星粒减速 |
| `rest` | 陪读「休息阶段」持续驻留 | 2 帧 @ 2 FPS | 循环 | P2 | 恢复自然色调 |
| `talk` | 弹出说话气泡期间 | 3 帧 @ 7 FPS | 按字数循环 2~5s | P3 | 嘴型开合同步气泡显示 |
| `feed_wait` | 打开点心背包/悬停食物准备投喂时 | 2 帧 @ 4 FPS | 循环（悬停中） | P4 | 期待眼神 |
| `pet` | 用户执行抚摸互动 | 3 帧 @ 6 FPS | 单次（约 1.8s） | P4 | Q 弹缩放 Tween + 飘出粉色像素爱心粒子 |
| `eat` | 用户投喂食物 | 3 帧 @ 5 FPS | 单次（约 2.2s） | P4 | 飘出音符/闪光粒子 + 饱腹度飘字提示 |
| `sleep` | 用户点击休息 / 精力 `< 12` 自动入睡 | 2 帧 @ 1.5 FPS | 循环 | P5 | 蓝紫夜色滤镜、翅膀收拢静止、浮动 `Zzz` |
| `wake` | 从睡眠状态唤醒过渡 | 3 帧 @ 5 FPS | 单次 → 回 `idle` | P5 | 滤镜平滑恢复纯白 |
| `drag` | 鼠标左键拖拽移动中 | 2 帧 @ 6 FPS | 循环（拖拽中） | P6（最高） | 法杖与裙摆随拖拽水平速度产生轻微惯性倾斜 |

#### 4.2.3 音效与可选语音系统（`SakuraAudio`）
- **音频总线划分**：`Master` -> `SFX`（交互微音效）、`Voice`（语音/嘟囔音）、`Timer`（番茄钟与提醒提示音），三路音量独立可调并支持一键静音。
- **关键音效点位**：抚摸轻柔反馈音、进食满足音、气泡弹出轻响（可关，避免频繁打扰）、专注开始/完成风铃音。
- **可选 TTS 语音接口（P2 扩展）**：预留 `TTSProvider` 抽象接口（支持接入本地 Edge-TTS / GPT-SoVITS 或云端短语音 API），开启后聊天回复与特定互动台词可自动朗读并同步 `talk` 口型帧。

---

### 4.3 模块三：深度养成、数值循环与好感度系统（Nurturing & Affection）

#### 4.3.1 核心状态指标与数值公式

| 指标 | 字段名 | 取值范围 | 初始值 | 在线变化速率（每分钟） | 说明 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **心情** | `mood` | `0.0 ~ 100.0` | `70.0` | `-0.24 / min`（饱腹 `<20` 时加倍为 `-0.48 / min`） | 影响小樱日常台词情绪基调与自发动作活跃度 |
| **饱腹** | `hunger` | `0.0 ~ 100.0` | `85.0` | `-1.05 / min`（睡眠期间减半为 `-0.50 / min`） | 低于 `30` 触发喊饿表现，靠背包点心投喂恢复 |
| **精力** | `energy` | `0.0 ~ 100.0` | `80.0` | 清醒 `-2.10 / min`；睡眠 `+12.0 / min` | 低于 `12` 自动打盹入睡；恢复至 `95+` 可自动或手动醒来 |
| **好感度** | `affection` | `0 ~ 99999`（单调不降） | `0` | 不随时间衰减 | 通过抚摸、投喂、聊天、陪读获取，决定**好感等级** |
| **陪伴值** | `companion_value` | `0 ~ 999999` | `50`（新手赠礼） | 不随时间衰减 | 专注陪读、完成待办、每日首次问候产出，用于兑换点心 |
| **累计陪伴时长** | `total_companion_minutes` | `0 ~ ∞` | `0` | 在线每满 1 分钟 `+1` | 用于解锁陪伴里程碑纪念徽章与对话彩蛋 |

> [!TIP]
> **每日好感度软上限设计**：为防止连点器刷满好感度破坏养成节奏，抚摸每日前 15 次每次 `+2 好感度`（之后每次 `+0.2`，但依然有心情加成与动画反馈）；投喂、深度对话、完成番茄钟每日均有丰厚好感收益。

#### 4.3.2 温和的离线时间结算规则
每次启动读取 `last_seen_unix` 与当前系统时间戳差值 $\Delta t$（分钟）：
1. **单次离线结算封顶保护**：$\Delta t_{\text{eff}} = \min(\Delta t, 480\text{ 分钟})$（最多按 8 小时计算衰减），且**离线结算最低保底值**为：`hunger >= 25.0`、`mood >= 40.0`，**好感度永不扣除**。
2. **离线睡眠精力恢复**：若上次退出时处于睡眠状态，或离线跨度超过 3 小时（视为小樱自己睡了一觉），启动时 `energy` 自动恢复至 `85.0 ~ 100.0`。
3. **重逢问候触发**：
   - 离线 `< 30 分钟`：普通欢迎台词。
   - 离线 `30 分钟 ~ 24 小时`：结合当前时段（早安/午安/晚上好）问候。
   - 离线 `> 3 天`：触发专属想念台词（非责备语气，如*“喵喵！好几天没见，我把星星擦得亮亮的等你回来啦！”*）。

#### 4.3.3 点心背包与多样化投喂系统
点击菜单「投喂」展开轻量级**点心抽屉（Snack Drawer）**，使用「陪伴值」兑换或每日免费补给：

| 点心名称 | 消耗陪伴值 | 饱腹恢复 | 心情加成 | 精力变化 | 好感度 | 特殊效果 / 台词表现 |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **小樱饼干**（基础口粮） | 免费（无限） | `+18` | `+3` | `+0` | `+2` | 基础投喂保底，随时可喂 |
| **热牛奶** | `10` | `+12` | `+6` | `+15` | `+4` | 适合熬夜或犯困时补充精力 |
| **樱花草莓蛋糕** | `25` | `+35` | `+15` | `+5` | `+8` | 小樱最爱甜点，触发高开心特效与专属台词 |
| **章鱼小丸子** | `20` | `+45` | `+8` | `+5` | `+6` | 高饱腹主食，快速解决饥饿状态 |
| **魔法星光茶** | `15` | `+8` | `+12` | `+20` | `+5` | 适合开启陪读前饮用，提振精神 |

- **过饱保护**：当 `hunger >= 95` 时继续投喂主食/甜点，小樱会温柔摆手拒绝（*“唔……肚肚已经圆滚滚啦，等会儿再吃好不好？”*），不扣除陪伴值。

#### 4.3.4 好感度等级体系（Lv.1 ~ Lv.10）

| 等级 | 称号 | 所需累计好感度 | 解锁权益与陪伴变化 |
| :--- | :--- | :--- | :--- |
| **Lv.1** | 初遇星光 | `0` | 基础互动、默认台词库、基础饼干与热牛奶 |
| **Lv.2** | 桌面邻座 | `50` | 解锁点心「章鱼小丸子」；待机新增 `wink` 俏皮眨眼频率提升 |
| **Lv.3** | 熟悉伙伴 | `150` | 解锁点心「樱花草莓蛋糕」；解锁早/中/晚时段专属主动问候 |
| **Lv.4** | 贴心陪读 | `350` | 解锁点心「魔法星光茶」；陪读完成新增专属夸奖台词组 |
| **Lv.5** | 秘密信箱 | `700` | AI System Prompt 亲密度阶梯升级（更自然地记住并主动提起与喵喵的共同回忆） |
| **Lv.6 ~ Lv.10** | 挚友 → 星之羁绊 | `1200 ~ 6000` | 解锁纪念日祝福、累计陪伴里程碑徽章墙、更多隐藏互动彩蛋台词 |

---

### 4.4 模块四：双模 AI 对话与记忆系统（Dual-Engine AI & Memory）

#### 4.4.1 统一大模型网关（`LLMService`）
将原 `OllamaMemory` 拆分为**职责清晰的两个模块**：`LLMService`（网络协议与队列调度）与 `MemoryStore`（人设、事实库与历史持久化）。

支持三种运行模式（可在设置中一键切换并点击「测试连接」验证）：
1. **云端 API 模式（OpenAI 兼容格式，推荐普通用户开箱即用）**：
   - 协议标准：`POST {base_url}/chat/completions`（兼容 DeepSeek `https://api.deepseek.com/v1`、硅基流动、通义千问兼容接口、OpenAI 等）。
   - 配置项：`API Base URL`、`API Key`（密码框掩码显示）、`Model Name`（如 `deepseek-chat`）、`Temperature`（默认 `0.75`）。
   - 支持 **SSE 流式输出（Streaming）** 或非流式快速返回，魔法信箱聊天窗支持打字机逐字浮现。
2. **本地 Ollama 模式（隐私与零成本）**：
   - 协议标准：`POST {base_url}/api/chat`（默认 `http://127.0.0.1:11434`）。
   - 新增：`GET /api/tags` **自动拉取本地已安装模型下拉列表**，免去用户手敲模型名拼写错误。
3. **纯离线陪伴模式（零配置保底 & 故障自动降级）**：
   - 当用户选择纯离线，或本地/云端接口连接超时（超时阈值：`AMBIENT` 请求 `5s`，`CHAT` 请求 `20s`）时，**不弹生硬报错覆盖陪伴感**（仅在聊天窗底部状态栏温和提示连接状态），自动从结构化本地台词库 `res://assets/data/dialogue_bank.json` 按「动作类型 × 状态高低 × 好感等级 × 时段」选取匹配台词。

#### 4.4.2 双通道请求隔离机制
- **`CHAT` 通道（魔法信箱用户主动聊天）**：高优先级，携带完整 System Persona + 用户事实库 + 当前状态与时段上下文 + 最近 20 轮对话历史，回复写入持久化记忆。
- **`AMBIENT` 通道（抚摸/投喂/自发闲聊气泡）**：低优先级，使用独立 `HTTPRequest` 实例，携带精简状态 Prompt，**不污染聊天窗历史记录**；若当前 `CHAT` 通道正在请求中，或距离上次 AI 气泡不足 15 秒，`AMBIENT` 直接秒回本地结构化台词库，保证点击互动零延迟、零冲突。

#### 4.4.3 记忆与人设管理体验升级
- **核心身份保护**：保留 `小樱` 与称呼用户 `喵喵`（支持用户在设置中自定义昵称，默认 `喵喵`）的核心锚点。
- **可视化记忆管理列表**：在魔法信箱「记忆与人设」抽屉中，将已记住的 `facts` 展示为可单独点击 `×` 删除的标签/条目列表，新增或修改人设后**即时自动保存或提供当前面板直达保存按钮**（修复原版保存按钮藏在另一面板的体验缺陷）。
- **时空与状态感知注入**：每次构建 System Prompt 时自动附加一行环境感知：
  `当前现实时间：周日 19:30（傍晚）；小樱状态：心情 82/100，饱腹 76/100，精力 68/100，好感等级 Lv.3；陪读状态：未开启。`

---

### 4.5 模块五：桌面效率与陪伴工具套件（Productivity & Care Suite）

#### 4.5.1 陪读番茄钟增强（`StudyCompanion v2`）
在继承现有 `study_companion.gd` 静默无压迫设计基础上升级：
1. **灵活时长档位**：提供快捷预设 `25 / 5 分钟`、`45 / 10 分钟`、`60 / 10 分钟` 以及自定义分钟数（专注 `5~120 min`，休息 `1~30 min`）。
2. **当前专注事项标签（可选）**：面板顶部可输入一行简短目标（如 `写毕业论文`、`刷算法题`），专注期间小樱的鼓励气泡可结合该事项自然回应。
3. **专注数据统计**：持久化记录 `user://study_stats.json`（今日专注轮数、今日专注总分钟数、历史累计专注时长、近 7 日每日专注分钟），在陪读面板底部可展开迷你统计摘要。
4. **奖励联动**：按实际完成专注时长动态结算陪伴值（每专注 1 分钟结算 `+1 陪伴值` + `+0.4 好感度`，单轮完成额外奖励 `+5 陪伴值`）。

#### 4.5.2 轻量待办清单与健康关怀（`CareReminder`）
1. **口袋待办便签（Pocket Todo）**：
   - 最多展示当日核心待办（支持快速回车添加、勾选完成、清理已完成）。
   - 每次勾选完成一项待办，小樱切换开心姿态弹出夸奖气泡，并奖励 `+5 陪伴值`、`+3 心情`、`+2 好感度`。
2. **可选健康关怀提醒**（默认提供独立开关，默认仅开启熬夜关怀，绝不强制弹窗）：
   - **喝水/久坐舒展关怀**：连续在线且未进入睡眠/免打扰每满 `60 / 90 分钟`（可配），通过普通头顶气泡轻声说一句（如*“喵喵已经坐了好久啦，要不要喝口水伸个懒腰呀？”*）。
   - **深夜熬夜关怀**：系统时间处于 `23:30 ~ 04:00` 期间，小樱每隔 45 分钟温柔关心一次（如*“已经很晚啦喵喵，早点休息明天才更有精神哦，需要我陪你再待一会儿吗？”*）。

#### 4.5.3 桌面与文件夹智能整理增强（`DesktopOrganizer v2`）
将原隐藏在聊天设置角落的下载整理独立为清晰安全的**「魔法整理助手」面板**：
1. **多目标目录支持**：支持一键选择「下载目录（Downloads）」「系统桌面（Desktop）」或通过 `FileDialog` 选择任意自定义文件夹。
2. **安全过滤白名单（极其重要）**：
   - 默认**跳过桌面快捷方式与系统入口**（`.lnk`, `.url`, `.ini`, `desktop.ini`），防止把用户桌面软件图标移走。
   - 默认**跳过未完成下载临时文件**（`.crdownload`, `.part`, `.tmp`, `.opdownload`）。
   - 支持自定义分类映射规则及排除文件名关键词。
3. **防同名文件覆盖保护**：
   - 若目标分类子文件夹中已存在同名文件（如 `report.pdf`），自动重命名为 `report (1).pdf`（递增序号），**严禁覆盖或静默丢弃已有文件**。
4. **事务记录与一键撤销（Undo Last Organize）**：
   - 每次执行整理时，将实际移动成功的 `[{"from": "...", "to": "..."}]` 完整映射及时间戳写入 `user://organize_history.json`（保留最近 10 次记录）。
   - 面板提供**「撤销上一次整理」**按钮，点击后按记录逆向移回原路径并清理空分类目录，彻底消除用户对自动移动文件的顾虑。

---

## 5. 数据存储与配置文件规范（Data Schemas）

所有用户数据统一存储在 Godot `user://` 目录下（发布正式版时将 `project.godot` 中的 `custom_user_dir_name` 由 `deedee14/desksawPRE-RELEASE` 规范升级为 `SakuraCompanion`，并提供首次启动旧存档迁移检测）。

### 5.1 养成状态存档 `user://sakura_state.json`
```json
{
  "schema_version": 2,
  "pet_name": "小樱",
  "user_nickname": "喵喵",
  "mood": 75.0,
  "hunger": 85.0,
  "energy": 80.0,
  "affection": 120.0,
  "affection_level": 2,
  "companion_value": 150,
  "total_companion_minutes": 340,
  "daily_pet_count": 5,
  "daily_reset_date": "2026-12-13",
  "is_sleeping": false,
  "inventory": {
    "milk": 2,
    "sakura_cake": 1,
    "takoyaki": 0,
    "star_tea": 1
  },
  "last_seen_unix": 1797160900
}
```

### 5.2 全局设置配置 `user://sakura_settings.json`
```json
{
  "schema_version": 1,
  "window": {
    "monitor_index": 0,
    "pet_position_x": 1380.0,
    "pet_position_y": 840.0,
    "pet_scale": 0.30,
    "snap_to_taskbar": true,
    "lock_position": false,
    "auto_dnd_fullscreen": true,
    "dnd_enabled": false,
    "launch_on_startup": false
  },
  "interaction": {
    "left_click_mode": "pet",
    "ctrl_wheel_zoom": true,
    "ambient_walk_enabled": true,
    "ambient_talk_interval_min": 45,
    "ambient_talk_interval_max": 90
  },
  "audio": {
    "mute_all": false,
    "sfx_volume": 0.8,
    "voice_volume": 0.9,
    "timer_volume": 0.85,
    "bubble_sound_enabled": false,
    "tts_enabled": false
  },
  "ai": {
    "provider": "cloud_openai",
    "ollama_url": "http://127.0.0.1:11434",
    "ollama_model": "llama3.2",
    "cloud_base_url": "https://api.deepseek.com/v1",
    "cloud_api_key": "",
    "cloud_model": "deepseek-chat",
    "temperature": 0.75
  },
  "care": {
    "water_reminder_enabled": false,
    "water_interval_minutes": 60,
    "late_night_care_enabled": true
  }
}
```

### 5.3 专注与效率存档
- `user://ai_memory.json`：存储 `persona`、`persona_version`、`facts: Array[String]`、`messages: Array[Dictionary]`。
- `user://study_stats.json`：存储默认专注/休息时长配置、累计专注分钟数、按日期索引 `YYYY-MM-DD` 的每日专注分钟与完成轮数。
- `user://todos.json`：存储待办事项数组 `[{"id": "uuid", "text": "...", "done": false, "created_at": 0}]`。
- `user://organize_history.json`：存储最近 10 次文件整理批次记录，供一键撤销使用。

---

## 6. 非功能性需求与质量红线

1. **资源占用指标**：
   - 后台待机时 CPU 占用率 `< 1.5%`，内存（RAM）占用 `< 150 MB`，显存占用 `< 120 MB`。
   - 杜绝每帧无条件创建临时对象或重复磁盘 I/O（状态数值定时每 20~30 秒落盘一次，关键购买/退出操作即时落盘）。
2. **异常鲁棒性**：
   - 网络断开、本地 Ollama 未启动、云端 API Key 无效或欠费时，**桌宠所有主流程（动画、互动、陪读、整理、本地气泡）100% 正常运行**，无卡顿、无未捕获异常。
   - 多显示器热插拔或分辨率缩放（Windows DPI 100% / 125% / 150% / 200%）变更时，桌宠与所有 L2 面板自动钳制（Clamp）在可见屏幕矩形内，绝不丢失到屏幕外不可达区域。
3. **文件与隐私安全**：
   - 文件整理功能**只允许执行重命名移动（Move），严禁包含任何删除（Delete）用户文件的代码分支**；同名文件强制自动加序号后缀。
   - 云端 `API Key` 仅保存在本地 `user://sakura_settings.json`，界面展示使用 `secret = true` 掩码，任何日志输出与错误提示中不得打印明文 Key。
4. **视觉风格统一**：
   - 所有新增 L1/L2 UI 面板统一采用小樱魔法少女像素美学（暖粉浅底 `#FFF1FA`、樱花粉描边 `#EF70AB`、深莓紫文字 `#8F3F6B`、`Unifont` 像素字体、圆角投影卡片），彻底淘汰原版 DeskSaw 的暗黑终端风格组件。

---

## 7. 研发路线图与迭代里程碑（Development Roadmap）

后续开发严格按以下 4 个阶段推进，每个阶段均可独立验收运行：

### Phase 0：架构清理与核心缺陷修复（基建稳固期） — 已完成
- [x] **P0-1 统一穿透管理器**：新建 `InputRegionManager` Autoload，重构角色本体、快捷菜单、魔法信箱聊天窗的穿透注册逻辑，**彻底修复陪读面板下半部点击穿透桌面的 Bug**（同时修复了陪读面板收起后倒计时冻结与文本不刷新的缺陷）。
- [x] **P0-2 Windows 系统托盘**：基于 `StatusIndicator` 实现系统托盘图标与右键菜单（显示/隐藏、召唤回屏幕中央、打开对话/陪读、免打扰、锁定位置、退出），并支持右键直接点击小樱呼出相同快捷菜单。
- [x] **P0-3 修复聊天面板与请求通道缺陷**：修复人设修改直接保存逻辑与自定义记忆可视化删除；将 `AMBIENT` 气泡请求与 `CHAT` 聊天请求通道解耦，无本地 Ollama 时自动无缝降级至内置台词库。
- [x] **P0-4 清理旧版 DeskSaw 遗产**：通过 `_legacy_desksaw/.gdignore` 归档隔离 Expie 生物、旧物理道具与旧版 F1 终端加载逻辑，精简 `project.godot` 与主场景并同步更新 `README.md`。

### Phase 1：视觉逐帧动画与桌面壳层完善（体验成型期） — 已完成
- [x] **P1-1 多帧关键帧动画器 `SakuraAnimator`**：实现 `actions/keyframes/<pose>/` 多帧播放与单帧自动回退机制，落地全状态优先级状态机。
- [x] **P1-2 补齐核心动作贴图与交互粒子**：精修原有 6 张图棋盘格并归一化等高基准（`1024×1024 / 911px / Y=942`），通过直连 `doubao` CLI 补齐 `wink`、`walk`、`fly`、`study`、`rest`、`hungry` 6 张核心动作图与 2 套《魔卡少女小樱》新服装（友枝小学水手服、星光天蓝魔法裙），新增抚摸爱心、进食音符与星光像素粒子特效。
- [x] **P1-3 桌面物理与交互打磨**：实现位置与缩放（`50%~150%` + `Ctrl+滚轮`）持久化、任务栏顶边精确站立吸附、左键菜单/直接抚摸双交互模式、Win32 全屏应用自动免打扰检测及睡眠/隐藏降帧节能。
- [x] **P1-4 音效系统与统一设置面板**：搭建 `SakuraAudio` 八音盒合成微音效管理器，开发统一的粉色像素风「全局设置中心」面板（含 Windows 启动目录开机自启开关）。

### Phase 2：双模 AI 引擎与深度养成闭环（灵魂注入期） — 已完成
- [x] **P2-1 双模 AI 网关 `OllamaMemory / LLMService`**：新增 OpenAI 兼容云端 API（DeepSeek、通义、硅基流动等）支持与 `HTTPClient` SSE/NDJSON 真流式打字机输出，保留本地 Ollama 并支持 `/api/tags` 自动拉取已安装模型列表与一键连接测试。
- [x] **P2-2 结构化离线台词库 `DialogueBank`**：建立按「动作 × 状态区间 × 好感等级 × 现实时间段 × 重逢跨度」索引的 `assets/data/dialogue_bank.json`，支持自定义用户昵称占位替换与纯离线关键词对话陪伴。
- [x] **P2-3 离线结算与点心背包系统 `SnackDrawer`**：实现 8 小时封顶且带保底保护的温和离线时间状态结算与重逢问候；由豆包生成 5 款像素点心图标（樱花曲奇、魔法热牛奶、章鱼小丸子、魔法星光茶、樱花草莓蛋糕），开发「小樱的魔法点心篮」抽屉支持库存消耗、陪伴值兑换与过饱保护。
- [x] **P2-4 好感度等级与记忆可视化**：实现 `Lv.1 ~ Lv.10` 好感度等级晋升特效、称号展示与点心解锁权益；升级魔法信箱中的自定义称呼设定与可视化记忆增删列表。

### Phase 3：效率陪伴套件升级与正式打包发布（完整产品期） — 已完成
- [x] **P3-1 陪读番茄钟 v2 与桌面时间统计看板**：升级 `Scripts/impo/study_companion.gd` 与 `Scripts/preload/productivity_store.gd`，支持 `15/25/45/60m` 预设及 `±5m` 自定义专注时长、专注任务标签绑定、今日完成事件数统计、Win32 本地无隐私侵入的前台应用活跃时长 Top 5 进度条及近 7 日完成/专注/活跃趋势视图。
- [x] **P3-2 苹果备忘录风格任务清单与健康关怀**：落地 Apple Notes 风格圆点划线清单（左侧圆点由空心 `○` 变饱满实心 `●`、文字自动绘制清晰水平完成横线并沉底保留成就记录、首次完成奖励 `+8` 陪伴值并触发小樱爱心粒子夸奖）；上线 `Scripts/preload/care_reminder.gd` 可开关的久坐喝水提醒与深夜熬夜温柔关怀。
- [x] **P3-3 魔法整理助手 v2**：升级 `Scripts/preload/desktop_organizer.gd` 并开发独立面板 `Scripts/ui/organizer_panel.gd`，支持下载目录/系统桌面/任意自定义目录选择、`.lnk/.url` 快捷方式与未完成下载白名单保护、同名文件自动编号（`report (1).pdf`）零覆盖保护、持久化事务历史与**一键原路撤销上次整理**。
- [x] **P3-4 正式版配置与首启引导**：正式版本号升至 `v1.0.0`，存档目录切换至 `%APPDATA%/SakuraCompanion`（含旧版 `deedee14/desksawPRE-RELEASE` 全量存档自动无损迁移），接入首次启动欢迎引导并完成 `export_presets.cfg` 正式版 Windows Desktop 打包预设（`build/SakuraCompanion.exe` + 多尺寸原生图标）。
