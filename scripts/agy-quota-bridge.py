#!/usr/bin/env python3
"""Antigravity CLI (agy) -> TokenWatch 本地 Gemini 额度快照桥接脚本。

用法：
1. 如未自定义 statusLine，可在 ~/.gemini/antigravity-cli/settings.json 配置：
   {
     "statusLine": {
       "type": "command",
       "command": "/path/to/agy-quota-bridge.py",
       "stack_with_default": true,
       "enabled": true
     }
   }
2. 如已自定义 statusLine，也可配置到 "title" 字段，或在现有 statusline 脚本中调用同类写盘逻辑。

本脚本只提取并原子写入 Gemini 额度桶到 ~/.gemini/antigravity-cli/tokenwatch_quota.json，
不联网、不读取任何凭据，且发生异常时静默退出，避免触发 agy 的连续失败禁用。
"""
import json
import os
import sys
import tempfile
import time

DEFAULT_OUTPUT_PATH = os.path.expanduser("~/.gemini/antigravity-cli/tokenwatch_quota.json")
HEARTBEAT_SECONDS = 30.0


def extract_gemini_quota(raw_quota: object) -> dict:
    """只保留未禁用且包含有效 remaining_fraction 的 Gemini 桶。"""
    if not isinstance(raw_quota, dict):
        return {}

    filtered = {}
    for key, bucket in raw_quota.items():
        if not isinstance(key, str) or "gemini" not in key.lower():
            continue
        if not isinstance(bucket, dict) or bucket.get("disabled") is True:
            continue
        fraction = bucket.get("remaining_fraction")
        if not isinstance(fraction, (int, float)):
            continue
        entry = {"remaining_fraction": float(fraction)}
        reset_time = bucket.get("reset_time")
        if isinstance(reset_time, str) and reset_time.strip():
            entry["reset_time"] = reset_time.strip()
        reset_secs = bucket.get("reset_in_seconds")
        if isinstance(reset_secs, (int, float)) and reset_secs >= 0:
            entry["reset_in_seconds"] = float(reset_secs)
        filtered[key] = entry
    return filtered


def should_skip_write(output_path: str, account: str, gemini_quota: dict, now_sec: float) -> bool:
    """额度与账号未变化且距上次落盘不足 HEARTBEAT_SECONDS 时跳过写盘，减少高频 I/O。"""
    try:
        with open(output_path, "r", encoding="utf-8") as f:
            prev = json.load(f)
        if not isinstance(prev, dict):
            return False
        prev_ms = prev.get("recordedAtMs")
        if not isinstance(prev_ms, (int, float)):
            return False
        if (now_sec - prev_ms / 1000.0) >= HEARTBEAT_SECONDS:
            return False
        return prev.get("account") == (account or None) and prev.get("quota") == gemini_quota
    except Exception:
        return False


def persist_quota_snapshot(data: dict, output_path: str = DEFAULT_OUTPUT_PATH) -> None:
    """将最小 Gemini 额度快照原子写入目标文件。"""
    gemini_quota = extract_gemini_quota(data.get("quota"))
    if not gemini_quota:
        return

    account = (data.get("email") or "").strip()
    now_sec = time.time()
    if should_skip_write(output_path, account, gemini_quota, now_sec):
        return

    payload = {
        "schemaVersion": 1,
        "recordedAtMs": int(now_sec * 1000),
        "account": account or None,
        "quota": gemini_quota,
    }
    plan_tier = (data.get("plan_tier") or "").strip()
    if plan_tier:
        payload["planTier"] = plan_tier

    parent_dir = os.path.dirname(output_path)
    os.makedirs(parent_dir, exist_ok=True)
    fd, tmp_path = tempfile.mkstemp(prefix=".tokenwatch_quota.", suffix=".tmp", dir=parent_dir)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            json.dump(payload, f, ensure_ascii=False, separators=(",", ":"))
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp_path, output_path)
    except Exception:
        try:
            os.unlink(tmp_path)
        except OSError:
            pass


def main() -> None:
    raw = sys.stdin.read()
    try:
        data = json.loads(raw) if raw.strip() else {}
    except Exception:
        return
    if isinstance(data, dict):
        try:
            output_path = os.environ.get("TOKENWATCH_AGY_QUOTA_PATH") or DEFAULT_OUTPUT_PATH
            persist_quota_snapshot(data, output_path=output_path)
        except Exception:
            pass


if __name__ == "__main__":
    main()
