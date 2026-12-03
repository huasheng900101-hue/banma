#!/usr/bin/env python3
"""斑马 1.6 答题流水线：每天给第二天的课出题（just-in-time）。

Dream 2026-12-02 12:27 定：
- 语文从 S2 第一周第一节开始（S1 不做）；
- 百科、熊猫博士按每天要上的做；
- 每天把第二天的题做好。

做法：每科每天 N 节（默认 1 节，和 app 里每科每天的节数一致），
从各科顺序清单里取最早的、还没出过题、也没学完的 N 节，跑通后把题目传上服务器。
失败的第二天自动重跑（状态记在 state.json，做完的跳过）。

进度来源：daily-state.json 里的 sync_code（只存本地文件，不进聊天和记忆），
每天去他自己的服务器上读一次同步快照，学完的课直接跳过、每天几节按他 app 里的设置来。
没有同步码时按本地顺序做。
用法：python3 daily.py；输出一行 JSON 摘要 {"made": [...], "failed": [...]}。
"""
import json
import os
import sys
import time
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import pipeline

BASE = os.path.dirname(os.path.abspath(__file__))
DAILY_STATE_FILE = os.path.join(BASE, "daily-state.json")


def load_daily_state():
    if os.path.exists(DAILY_STATE_FILE):
        return json.load(open(DAILY_STATE_FILE, encoding="utf-8"))
    return {"per_day": {"reading": 1, "baike": 1, "panda": 1}}


def ordered_reading():
    items = []
    for level in (2, 3, 4):
        for week in range(1, 49):
            for n in range(1, 6):
                items.append({"id": f"阅读-S{level}-w{week}-l{n}", "kind": "lesson",
                              "subject": "阅读", "level": level, "week": week, "number": n})
    return items


def ordered_baike():
    items = []
    for topic, count in pipeline.BAIKE_TOPICS:
        for i in range(1, count + 1):
            items.append({"id": f"baike-{topic}-{i}", "kind": "episode",
                          "topic": topic, "index": i})
    return items


def ordered_panda():
    items = []
    for topic, indices in pipeline.PANDA_TOPICS:
        for i in indices:
            spec = {"id": f"panda-{topic}-{i}", "kind": "panda",
                    "topic": topic, "index": i}
            if topic == "25.汽车的小秘密" and i == 0:
                spec["fileName"] = "熊猫博士看世界：汽车的小秘密.mp4"
            items.append(spec)
    return items


def read_progress(cfg):
    """读同步快照：返回 (已学完的课 id 集合, 每科每天节数, 起点 id 集合)。
    读不到就返回空集合和 None（按本地顺序做）。"""
    code = cfg.get("sync_code")
    server = cfg.get("server_url", "https://sub.dreamnature.ccwu.cc")
    if not code:
        return set(), None, set()
    try:
        req = urllib.request.Request(
            f"{server}/sync/{code}",
            headers={"User-Agent": "Mozilla/5.0"})
        with urllib.request.urlopen(req, timeout=15) as resp:
            snap = json.load(resp)
    except Exception as e:
        pipeline.log(f"读同步进度失败（按本地顺序继续）: {e}")
        return set(), None, set()
    comp = snap.get("completed", [])
    watched = set(comp.keys()) if isinstance(comp, dict) else set(comp)
    per_day = None
    settings = snap.get("settings", {})
    if isinstance(settings, dict):
        per_day = {
            "reading": int(settings.get("lessonsReading", 1)),
            "baike": int(settings.get("lessonsEncyclopedia", 1)),
            "panda": int(settings.get("lessonsPanda", 1)),
        }
    starts = set()
    sp = snap.get("startPoints", {})
    if isinstance(sp, dict):
        starts = {v for v in sp.values() if isinstance(v, str)}
    return watched, per_day, starts


def main():
    cfg = load_daily_state()
    watched, snap_per_day, starts = read_progress(cfg)
    per_day = snap_per_day or cfg.get("per_day", {"reading": 1, "baike": 1, "panda": 1})
    state = {}
    if os.path.exists(pipeline.STATE_FILE):
        state = json.load(open(pipeline.STATE_FILE, encoding="utf-8"))
    done_ids = {k for k, v in state.items() if v.get("status") == "done"}
    subjects = [("reading", ordered_reading()),
                ("baike", ordered_baike()),
                ("panda", ordered_panda())]
    made, failed = [], []
    for name, ordered in subjects:
        n = int(per_day.get(name, 1))
        # 从起点（app 里设的“从这节开始上”，没有就从头）往后取最早的 N 节
        start_idx = 0
        if starts:
            for i, s in enumerate(ordered):
                if s["id"] in starts:
                    start_idx = i
                    break
        todo = [s for s in ordered[start_idx:]
                if s["id"] not in done_ids and s["id"] not in watched][:n]
        for spec in todo:
            try:
                pipeline.process(spec, state)
                made.append(spec["id"])
            except Exception as e:
                state[spec["id"]] = {"status": "failed", "error": str(e)[:300]}
                pipeline.log(f"[{spec['id']}] 失败 ✗ {e}")
                failed.append(spec["id"])
            json.dump(state, open(pipeline.STATE_FILE, "w", encoding="utf-8"),
                      ensure_ascii=False, indent=2)
            time.sleep(15)  # 百度连续下载会限流，每节之间歇一会儿
    print(json.dumps({"made": made, "failed": failed}, ensure_ascii=False))
    pipeline.log(f"今日出题：成功 {len(made)}，失败 {len(failed)}")


if __name__ == "__main__":
    main()
