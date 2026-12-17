# AI 用量监控（Antigravity + Codex）

轻量级原生 macOS 桌面浮窗 + 顶部菜单栏实时监控工具，同时追踪 **Antigravity（反重力）** 与 **Codex** 的配额剩余、重置倒计时与今日用量。

## 功能特性

- **零外部依赖、纯原生 macOS**：Objective-C + AppKit (`NSVisualEffectView` 毛玻璃材质 + `NSPanel` + `NSStatusItem`) + 透明 `WKWebView`，编译只需 1 秒，后台内存/CPU 占用极低。
- **Antigravity（反重力）实时监控**：
  - 读取本地 `Antigravity Context Monitor` 插件数据（`~/Library/Application Support/Antigravity Context Monitor/`）
  - 自动按配额池分组（如 `Gemini 4` 池、`Claude 5.5` 池），显示剩余百分比、进度条和重置倒计时
  - 显示今日调用次数、Token 总量与估算 API 价值
- **Codex 实时监控**：
  - 读取本地 `~/.codex/sessions/` 会话日志中的 `token_count` 事件
  - 显示 `5h 窗口` 与 `7天周限额` 剩余百分比与重置倒计时（窗口过期自动识别为「已重置」）
  - 汇总今日会话数、Token 总量与当前会话上下文占比
- **桌面交互**：
  - 顶部菜单栏实时显示 `AG XX% · CX XX%`
  - 浮窗支持任意拖拽并记住屏幕位置
  - 一键切换 **置顶悬浮 / 贴合桌面**（`📌`）
  - 一键切换 **完整卡片 / 紧凑胶囊模式**（`⊟`）
  - 支持菜单栏一键开启/关闭 **开机自动启动**（`LaunchAgent`）

## 本地编译与安装到桌面

需要 macOS（Apple Silicon 或 Intel）与 Xcode Command Line Tools：

```bash
git clone https://github.com/ziheng-work/ai-usage-monitor.git
cd ai-usage-monitor
./build.sh --install-desktop
open "$HOME/Desktop/AI用量监控.app"
```

## 隐私与安全

- 纯本地只读解析，不发起任何网络请求，不读取或上传任何 API Key / Token / 对话正文。
