# 隐私与安全边界（Security & Privacy）

本项目坚持**「开源代码公开透明，个人数据绝不外泄」**的设计原则。

## 1. 主程序零网络请求、零密钥接触
- 原生主程序（`AIUsageMonitor`）**不发起任何网络请求**，不申请联网权限，也没有任何埋点或遥测。
- 内置采集器只读取本机已有的统计 JSON 文件（配额百分比、重置时间戳、Token 计数），**绝不读取或展示你的对话正文、Prompt、API Key、Cookie 或登录凭证**。

## 2. 第三方 Agent 扩展的安全解耦
- 扩展接口采用**「数据快照解耦」**设计：主程序只读取 `~/.config/ai-usage-monitor/providers/*.provider.json` 纯数据文件，**绝不自动执行插件目录里的任意脚本**，彻底消除恶意脚本注入面。
- 如果你使用 `examples/providers/deepseek_sync.py` 等适配器同步云端 API 余额：
  - API Key **仅通过环境变量传入**（`export DEEPSEEK_API_KEY=...`），绝不写入配置文件或仓库；
  - 写入的 `.provider.json` 自动设置 `0600` 权限（仅当前用户可读），且只包含余额/百分比等汇总数值。
- 前端渲染层对所有外部 Provider 文本执行 `escapeHtml()` 转义，对品牌色值执行 `^#[0-9a-fA-F]{6}$` 严格校验，防止 XSS 或 CSS 注入。

## 3. 开源与隐私隔离（如果你 Fork 本仓库）
- `.gitignore` 已默认屏蔽 `*.env`、`.env.*`、`*.provider.json`、`dist/`，防止误提交任何个人密钥或本机统计快照。
- 请只公开通用代码、Schema 协议与脱敏示例（`*.example`），不要把个人账号、邮箱或真实 Key 放进提交记录。
