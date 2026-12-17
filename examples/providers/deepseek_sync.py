#!/usr/bin/env python3
"""
DeepSeek API 余额同步适配器（零第三方依赖 · 纯标准库）

安全原则：
- API Key 仅从环境变量 DEEPSEEK_API_KEY 读取，绝不写入代码或仓库
- 输出文件权限自动设为 0600（仅当前用户可读）
- 只输出聚合后的余额/百分比数值，不包含任何 Key 或敏感信息

用法：
  export DEEPSEEK_API_KEY="sk-你的Key"
  export DEEPSEEK_BUDGET="50"   # 可选：自定义满额基准（用于计算进度条百分比，默认 50）
  python3 examples/providers/deepseek_sync.py
"""

import json
import os
import time
import urllib.request
from pathlib import Path

API_KEY = os.environ.get("DEEPSEEK_API_KEY", "").strip()
BUDGET = float(os.environ.get("DEEPSEEK_BUDGET", "50"))
OUT_DIR = Path.home() / ".config" / "ai-usage-monitor" / "providers"
OUT_FILE = OUT_DIR / "deepseek.provider.json"


def fetch_balance(api_key: str) -> dict:
    req = urllib.request.Request(
        "https://api.deepseek.com/user/balance",
        headers={
            "Accept": "application/json",
            "Authorization": f"Bearer {api_key}",
        },
        method="GET",
    )
    with urllib.request.urlopen(req, timeout=8) as resp:
        return json.loads(resp.read().decode("utf-8"))


def main() -> None:
    if not API_KEY:
        raise SystemExit("请先设置环境变量：export DEEPSEEK_API_KEY='sk-...'")

    data = fetch_balance(API_KEY)
    infos = data.get("balance_infos") or []
    primary = infos[0] if infos else {}
    currency = primary.get("currency", "CNY")
    total_bal = float(primary.get("total_balance", 0.0))
    granted = float(primary.get("granted_balance", 0.0))
    topped_up = float(primary.get("topped_up_balance", 0.0))

    pct = max(0.0, min(100.0, round((total_bal / BUDGET) * 100.0, 1))) if BUDGET > 0 else 0.0
    symbol = "¥" if currency == "CNY" else "$"

    payload = {
        "schemaVersion": 1,
        "id": "deepseek",
        "name": "DeepSeek API",
        "badge": currency,
        "accent": "#6366f1",
        "available": bool(data.get("is_available", True)),
        "updatedAt": time.time(),
        "meters": [
            {
                "name": f"剩余余额 ({symbol}{total_bal:.2f})",
                "remainingPct": pct,
                "resetAt": 0,
            }
        ],
        "footerLeft": f"充值 {symbol}{topped_up:.2f} · 赠送 {symbol}{granted:.2f}",
        "footerRight": f"基准 {symbol}{BUDGET:.0f}",
    }

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    tmp = OUT_FILE.with_suffix(".tmp")
    tmp.write_text(json.dumps(payload, ensure_ascii=False, indent=2), encoding="utf-8")
    os.chmod(tmp, 0o600)
    tmp.replace(OUT_FILE)
    print(f"Synced DeepSeek balance ({symbol}{total_bal:.2f}) -> {OUT_FILE}")


if __name__ == "__main__":
    main()
