<div align="center">

# AI 用量监控（Antigravity + Codex）

**一个贴在 Mac 桌面上的原生实时用量小组件：一眼看清 Antigravity（反重力）和 Codex 还剩多少配额、多久重置、今天用了多少。**

零外部依赖 · 纯本地只读 · 3 秒实时同步 · 稳态 CPU `0.0%` · 内存 `32 MB`

![macOS](https://img.shields.io/badge/macOS-13%2B%20(Sonoma%20%2F%20Sequoia)-000000?logo=apple&logoColor=white)
![Language](https://img.shields.io/badge/Objective--C-AppKit%20%2B%20WKWebView-2563EB)
![Dependencies](https://img.shields.io/badge/外部依赖-0%20个-10B981)
![Performance](https://img.shields.io/badge/单次采集-5.9ms%20(CPU%200.0%25)-0EA5E9)
![Privacy](https://img.shields.io/badge/网络请求-0%20次（纯本地只读）-6366F1)
![License](https://img.shields.io/badge/License-MIT-lightgrey)

<br>

<img src="docs/widget-full.png" width="420" alt="AI 用量监控 完整桌面小组件截图">

<sub>真实渲染效果（完整模式）：贴合在 macOS 桌面壁纸层，同时展示 Antigravity 双配额池与 Codex 5h/7天限额、倒计时及今日用量。</sub>

</div>

---

## 为什么做这个工具

日常同时开着 **Antigravity（反重力）** 和 **Codex** 写代码、跑任务时，总有几个绕不开的小痛点：

- **配额藏太深**：想知道 Gemini / Claude 池还剩多少、Codex 的 5 小时窗口什么时候重置，每次都得切回各自面板或翻终端命令，打断思路。
- **快撞限额才发现**：Codex 的 5h 短期窗口和 7 天周限额经常在跑大任务中途突然见底；Antigravity 不同模型池独立计费，切模型前总要心里估一下。
- **现有方案要么太重，要么不实时**：Electron 监控工具动辄占几百 MB 内存；而苹果原生 WidgetKit 沙盒既不让直接读 `~/.codex/`，又把刷新频率限流到 5–15 分钟，根本做不到「实时」。

所以我用纯原生 **Objective-C + AppKit** 写了一个贴在 Mac 桌面壁纸层的小组件：不挡任何软件窗口、直接读本地日志零网络请求，后台常驻几乎不耗电。

---

## 它解决了什么

| 日常痛点 | AI 用量监控的做法 |
|---|---|
| 切来切去查 Antigravity 与 Codex 剩余额度 | **一张桌面小组件 + 顶部菜单栏** 同时展示两边的剩余百分比与重置倒计时 |
| 悬浮窗总挡住代码编辑器或浏览器 | 固定在 **`kCGDesktopIconWindowLevel + 1`** 桌面层，永远处于所有应用窗口下方，回到桌面直接可见 |
| 桌面太大/太小，想随时调位置或换尺寸 | 鼠标按住任意位置**丝滑拖拽并记忆坐标**，支持多显示器与一键切换「完整卡片 / 紧凑模式」 |
| 担心后台常驻吃 CPU、掉电 | `mtime + fileSize` 增量缓存 + 大文件尾部 512KB 快读，**单次采集 5.9ms，稳态 CPU 0.0%，内存 32 MB** |
| 担心账号和隐私泄露 | **0 次网络请求**，只读本地已有状态文件与会话日志，不碰任何 API Key、Token 或对话正文 |
| 以后还想监控 Claude Code、DeepSeek、Cursor | **预留标准 `.provider.json` 扩展接口**，零改源码、丢进目录 3 秒自动多出一张品牌卡片 |

---

## 界面与交互预览

<table>
  <tr>
    <td width="52%" align="center">
      <img src="docs/widget-full.png" width="100%" alt="完整卡片模式">
      <br><sub><b>完整桌面小组件（338 × 324）</b><br>展示 Antigravity 各配额池（Gemini 4 / Claude 5.5）与 Codex（5h / 7天）进度条、精确重置倒计时、今日调用与估算费用</sub>
    </td>
    <td width="48%" align="center">
      <img src="docs/widget-compact.png" width="100%" alt="紧凑胶囊模式">
      <br><sub><b>紧凑模式（338 × 118）</b><br>适合小屏笔记本或放桌面角落，并排显示两边核心剩余额度与最快重置倒计时</sub>
    </td>
  </tr>
</table>

- **顶部菜单栏常驻摘要**：即使所有窗口全屏遮住桌面，抬头看 Mac 顶部菜单栏就能看到 `AG 89% · CX 52%`；点开菜单可一键显隐小组件、切换紧凑模式、重置位置、立即刷新或开启**开机自动启动**（自动写入/移除 `LaunchAgent`）。
- **无干扰交互**：右上角 4 个小按钮（置顶切换 / 紧凑切换 / 刷新 / 隐藏）平时自动隐藏，鼠标移到小组件上时才柔和浮现，平时看着就是一块干净的 macOS Sonoma 原生毛玻璃卡片。

---

## 架构与实现原理

![系统架构图](docs/architecture.svg)

整体分三层，全部编译进一个 **124 KB 的原生二进制**（无 Node/Python/Electron 运行时依赖）：

```mermaid
flowchart LR
    A1["Antigravity Context Monitor<br>state-v1.json & daily-ledger"] --> C["UsageCollector.m<br>串行队列 · mtime 缓存 · 5.9ms"]
    A2["Codex 会话日志<br>~/.codex/sessions/*.jsonl"] --> C
    C --> D1["macOS 桌面小组件<br>NSVisualEffectView + DraggableWebView"]
    C --> D2["顶部菜单栏<br>AG 89% · CX 52%"]
    D1 -. "1s 轻量级倒计时<br>只更新文本节点" .-> D1
```

### 1. 数据从哪来（纯本地只读）
- **Antigravity（反重力）**：读取 `~/Library/Application Support/Antigravity Context Monitor/` 下的 `state-v1.json`（按模型家族自动归并 `Gemini 4` / `Claude 5.5` 配额池的 `remainingFraction` 与 `resetTime`）以及 `telemetry-v2/manifest.json` 指向的当日账本（统计今日调用次数、Token 总量与估算 API 价值）。
- **Codex**：扫描 `~/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl` 中最新的 `token_count` 事件，提取 `rate_limits.primary`（5h 窗口）、`rate_limits.secondary`（7 天周限额）、今日会话数与当前上下文占比；如果窗口的 `resets_at` 已过当前时间，会自动识别为**已重置（100%）**。

### 2. 怎么做到「既贴桌面、又能拖动、还不挡窗口」
macOS 的桌面其实分好几层：
- `kCGDesktopWindowLevel` (`-2147483623`)：纯壁纸层
- `kCGDesktopIconWindowLevel` (`-2147483603`)：Finder 桌面图标层
- `NSNormalWindowLevel` (`0`)：所有正常软件窗口

把小组件窗口放在 **`kCGDesktopIconWindowLevel + 1`（`-2147483602`）**，同时加上 `CanJoinAllSpaces | Stationary | IgnoresCycle` 属性，就能刚好压在 Finder 桌面图标层之上（正常接收点击与拖动）、又严格处于所有应用窗口之下（绝不挡代码或网页）。

---

## 开发中的 4 次真实踩坑与优化

把做这个工具过程中实际遇到、并用数据验证过的几个关键问题记在这里：

1. **为什么不做苹果系统级 WidgetKit？**
   - 一来 WidgetKit 扩展强制 App Sandbox，无法直接读取 `~/.codex/` 与 `~/Library/Application Support/`；二来系统会限制 Timeline 刷新频率（通常 5–15 分钟一次），无法做到 3 秒实时监控。改用 AppKit 原生桌面层窗口后，保留了 Sonoma 小组件的毛玻璃观感与桌面定位，同时突破了刷新延迟限制。
2. **为什么最初 Codex 读到了 44 天前的旧记录？**
   - 排查发现 Codex 客户端在后台同步或重开旧线程时，会刷新旧 `.jsonl` 文件的修改时间（`mtime`），导致单纯按 `mtime` 排序取第一个文件时命中了旧对话。改为**全量扫描当日目录 + 最近修改的 20 个文件，严格按 JSON 内真实 `timestamp` 取最新事件**后彻底解决。
3. **如何把后台 CPU 从 `4.9%` 压到 `0.0%`？**
   - 第一版每 3 秒全量重读 20 个 `.jsonl` 文件，单次采集耗时 `91.6ms`。第二版引入 `mtime + fileSize` 内存缓存，并对超过 512 KB 的大日志优先只读末尾 512 KB，同时把 1 秒倒计时改为只更新文本节点而非重建 DOM。压测结果显示单次采集降至 **`5.9ms`（提速 15.6×）**，稳态 CPU 降为 **`0.0%`**。
4. **为什么小组件一开始点不动、拖不了？**
   - 两个原因叠加：一是最初窗口层级设成了 `kCGDesktopWindowLevel + 1`，被上方的 Finder 图标层吃掉了所有鼠标事件；二是通过 `WKWebView` 的异步 `postMessage` 调 `performWindowDragWithEvent:` 时，原生鼠标事件早已过期。改为 `kCGDesktopIconWindowLevel + 1` + 自定义 `DraggableWebView` 在 `mouseDown:` 中同步触发原生拖窗（并开启 `acceptsFirstMouse`）后，一抓即拖。

---

## 如何接入 Claude Code / DeepSeek / 任意新 Agent（3 步扩展指南）

除了内置的 **Antigravity** 和 **Codex**，小组件预留了通用的 **Provider 插件协议（Schema v1）**——不需要改一行 Objective-C 源码，也不用重新编译，只要往插件目录里放一个 `.provider.json` 文件，3 秒内就会在桌面自动多出一张带自定义品牌色的实时卡片。

![第三方 Agent 接入协议图](docs/plugin-architecture.svg)

### 第 1 步：打开插件目录
点击 Mac 顶部菜单栏 `AG XX% · CX XX%` → **「打开第三方 Agent 插件目录…」**（路径为 `~/.config/ai-usage-monitor/providers/`）。

### 第 2 步：放入标准 JSON（或跑一次适配器脚本）

#### 方式 A：接入 DeepSeek API 余额（开箱即用脚本）
仓库里已提供零依赖标准库脚本 [examples/providers/deepseek_sync.py](examples/providers/deepseek_sync.py)，API Key 仅走环境变量，绝不落盘：

```bash
export DEEPSEEK_API_KEY="sk-你的Key"
export DEEPSEEK_BUDGET="50"   # 可选：满额基准（用于进度条百分比，默认 50）
python3 examples/providers/deepseek_sync.py
```

运行后会自动生成权限为 `0600` 的 `deepseek.provider.json`，桌面小组件 3 秒内自动出现 **DeepSeek API** 靛蓝色卡片（可配合 macOS `crontab` 或 `launchd` 每 5 分钟定时刷新一次）。

#### 方式 B：接入 Claude Code / Cursor / Kimi / 任意自定义 Agent
只需让你的本地脚本或 Hook 往 `~/.config/ai-usage-monitor/providers/<任意名字>.provider.json` 写入以下标准格式（完整示例见 [examples/providers/](examples/providers/)）：

```json
{
  "schemaVersion": 1,
  "id": "claude-code",
  "name": "Claude Code",
  "badge": "Max 5x",
  "accent": "#d97757",
  "available": true,
  "updatedAt": 1797483000,
  "meters": [
    { "name": "5h 窗口", "remainingPct": 68.0, "resetAt": 1797494000 },
    { "name": "7天周限额", "remainingPct": 84.0, "resetAt": 1797990000 }
  ],
  "footerLeft": "今日 42 次 · 1.25M tok",
  "footerRight": "≈$1.85"
}
```

| 字段 | 类型 | 说明 |
|---|---|---|
| `name` / `badge` | string | 卡片标题与右上角胶囊标签（如 `Claude Code` / `Max 5x`） |
| `accent` | `#RRGGBB` | 品牌主题色（严格正则校验，防止 CSS 注入） |
| `meters[].remainingPct` | `0–100` | 剩余百分比（≤35% 自动变琥珀黄，≤15% 自动变告警红） |
| `meters[].resetAt` | Unix 秒 | 重置时间戳；填 `0` 不显示倒计时，时间一过自动显示「已重置」 |
| `footerLeft` / `footerRight` | string | 底部左右自定义摘要（调用次数、Token、估算费用、余额等） |

### 第 3 步：自动生效
保存文件后**无需重启小组件**：
- 桌面小组件会在 3 秒内自动拉高窗口并渲染新卡片；
- 删掉对应的 `.provider.json` 文件，卡片会自动收起恢复原高度。

### 隐私与安全边界
详见 [SECURITY.md](SECURITY.md)：
- **主程序永远 0 网络请求、不执行外部脚本**：所有第三方接入都通过只读 `.provider.json` 数据快照解耦，彻底杜绝恶意脚本执行；
- **密钥绝不进仓库**：`.gitignore` 默认屏蔽 `*.env` 与 `*.provider.json`，API Key 只留在你本机的环境变量里，开源仓库里只放脱敏模板与通用代码。

---

## 30 秒自己编译安装

仅需一台 macOS（Apple Silicon / Intel 均可）以及系统自带的 Xcode Command Line Tools（无需安装几十 GB 的 Xcode.app）：

```bash
git clone https://github.com/ziheng-work/ai-usage-monitor.git
cd ai-usage-monitor
./build.sh --install
open "/Applications/AI用量监控.app"
```

> **前提说明**：
> - Antigravity 数据依赖已启用的 `Antigravity Context Monitor` 插件；
> - Codex 数据依赖本地 Codex CLI 或 Codex Desktop 产生的 `~/.codex/sessions/` 日志；
> - 如果只装了其中任意一个，另一张卡片会优雅降级显示「暂无数据」，不影响使用。

---

## 目录结构

```text
ai-usage-monitor/
├── Sources/AIUsageMonitor/
│   ├── main.m              # AppKit 入口、桌面层窗口、DraggableWebView、菜单栏与开机自启
│   ├── UsageCollector.h    # 数据快照模型接口
│   └── UsageCollector.m    # Antigravity + Codex 本地采集与 mtime 增量缓存引擎
├── Resources/
│   ├── hud.html            # 透明毛玻璃卡片 UI、完整/紧凑双视图与 1s 倒计时
│   ├── Info.plist          # macOS App Bundle 配置（LSUIElement 无 Dock 图标）
│   ├── make_icon.m         # CoreGraphics 原生双环图标生成脚本
│   └── AppIcon.icns        # 已生成的多分辨率 macOS 应用图标
├── examples/providers/
│   ├── claude-code.provider.json.example  # Claude Code 接入模板
│   ├── deepseek_sync.py                   # DeepSeek API 余额同步脚本（环境变量读取 Key）
│   └── custom-agent.provider.json.example # Cursor / Kimi / 自定义 Agent 模板
├── docs/
│   ├── widget-full.png     # 完整模式实拍图
│   ├── widget-compact.png  # 紧凑模式实拍图
│   ├── architecture.svg    # 核心架构图
│   └── plugin-architecture.svg # 第三方 Agent 接入协议图
├── build.sh                # 一键编译、签名并安装到 /Applications/
├── SECURITY.md             # 隐私与安全边界说明
└── LICENSE                 # MIT
```

## 许可证

[MIT](LICENSE)
