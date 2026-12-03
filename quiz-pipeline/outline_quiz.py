#!/usr/bin/env python3
"""斑马 1.6 答题流水线（现成材料版）：用 Catalog 里的每课要点 + 每集的真实集名出题。

Dream 2026-12-02 20:29 定：出题来源从“视频转写”改成“现成材料出题”。
原因：百度下载整天报 403（13:00、18:36、20:00 三轮，阅读和百科一节都没做出来）；
现成材料不用下载视频，只调百度列表接口（列表一直通），绕开限流。

只做百科和熊猫博士两科：要点在 Catalog.swift 的 encyclopediaOutlines / pandaOutlines
（按主题，不是按集，每主题 4 条）；集名从百度列表接口拿。
阅读（语文 S2–S4）没有现成材料，这次跳过、不记失败、不走转写。
转写那套（pipeline.py、banma-lesson.py、daily.py）原样留着，以后百度松了阅读还能用。

Quiz JSON 和转写版同格式，只是 transcript=null、segments=[]、每题 frame=null
（没有视频截图；app 端 frame 为 null 时不显示图，不用改 app）。
题目用 Groq 出（custom.groq 连接器，key 只在安全存储，不进本脚本）。
用法：python3 outline_quiz.py；输出一行 JSON 摘要 {"made": [...], "failed": [...]}。
"""
import json
import os
import re
import subprocess
import sys
import time
import urllib.parse

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import daily
import pipeline

BASE = os.path.dirname(os.path.abspath(__file__))
CATALOG = "/home/hatch/workspace/banma-147/Banma/Catalog.swift"
SERVER = "https://sub.dreamnature.ccwu.cc"
ROOT = "/斑马全套"


def log(msg):
    pipeline.log(f"[outline] {msg}")


# ---------- 1. 解析 Catalog 里的要点 ----------

def parse_outlines():
    """返回 (encyclopediaOutlines, pandaOutlines)，都是 {主题: [4 条要点]}。"""
    src = open(CATALOG, encoding="utf-8").read()
    out = {}
    for name in ("encyclopediaOutlines", "pandaOutlines"):
        m = re.search(re.escape(name) + r": \[String: \[String\]\] = \[(.*?)\n\]",
                      src, re.S)
        if not m:
            raise RuntimeError(f"Catalog 里没找到 {name}")
        body = m.group(1)
        d = {}
        for km in re.finditer(r'"([^"]+)": \[([^\]]*)\]', body):
            items = re.findall(r'"([^"]*)"', km.group(2))
            d[km.group(1)] = items
        out[name] = d
    return out["encyclopediaOutlines"], out["pandaOutlines"]


# ---------- 2. 走服务器代理调百度列表接口（只拿文件名，不下载） ----------

class ServerBaidu:
    def __init__(self, code):
        self.code = code

    def list(self, d):
        params = urllib.parse.urlencode({
            "method": "list", "dir": d, "order": "name", "desc": "0", "limit": "1000",
        })
        url = f"{SERVER}/baidu/rest/2.0/xpan/file?{params}"
        # 注意：Python urllib 走 Cloudflare Tunnel 时，大一点的响应会被中途截断
        # （IncompleteRead，curl 和直连 23737 都正常）；所以列表改用 curl 拿。
        last_err = None
        for attempt in range(3):
            r = subprocess.run(
                ["curl", "-s", "-m", "30",
                 "-H", f"X-Sync-Code: {self.code}",
                 "-H", "User-Agent: Mozilla/5.0", url],
                capture_output=True, text=True, timeout=60)
            try:
                data = json.loads(r.stdout)
                break
            except ValueError:
                last_err = (r.stdout[-200:] + r.stderr[-200:]) or "empty response"
                time.sleep(3)
                continue
        else:
            raise RuntimeError(f"baidu list curl 失败（重试 3 次）dir {d}: {last_err}")
        if data.get("errno") != 0:
            raise RuntimeError(f"baidu list errno {data.get('errno')} dir {d}")
        return data.get("list", [])


def is_video(name):
    low = name.lower()
    return low.endswith(".mp4") or low.endswith(".mov") or low.endswith(".ts")


def episode_number(name):
    m = re.match(r"\d+", name)
    return int(m.group(0)) if m else None


def panda_num(name):
    if name.startswith("第"):
        m = re.match(r"\d+", name[1:])
        return int(m.group(0)) if m else None
    first = name.split(".")[0]
    return int(first) if first.isdigit() else None


def child_folder(api, parent, match):
    for e in api.list(parent):
        if e.get("isdir") and match(e.get("server_filename", "")):
            return parent + "/" + e["server_filename"]
    raise RuntimeError(f"folder not found under {parent}")


def find_file(api, folder, match):
    for e in api.list(folder):
        if not e.get("isdir") and match(e.get("server_filename", "")):
            return e
    raise RuntimeError(f"file not found in {folder}")


def resolve_episode_file(api, spec):
    """按 banma-lesson.py 同样的规则找到那一集的文件，返回 (文件夹, 文件名)。"""
    kind = spec["kind"]
    if kind == "episode":
        topic, index = spec["topic"], spec["index"]
        baike = child_folder(api, ROOT, lambda n: "斑马百科" in n)
        if topic == "mini百科":
            folder = child_folder(api, baike, lambda n: "mini" in n)
            subs = sorted([e for e in api.list(folder) if e.get("isdir")],
                          key=lambda e: e["server_filename"])
            sub = subs[(index - 1) // 2]
            subfolder = folder + "/" + sub["server_filename"]
            videos = sorted([e for e in api.list(subfolder)
                             if not e.get("isdir") and is_video(e["server_filename"])],
                            key=lambda e: e["server_filename"])
            return subfolder, videos[(index - 1) % 2]["server_filename"]
        folder = child_folder(api, baike, lambda n: topic in n)
        entry = find_file(api, folder,
                          lambda n: is_video(n) and episode_number(n) == index)
        return folder, entry["server_filename"]
    if kind == "panda":
        topic, index = spec["topic"], spec["index"]
        folder = ROOT + "/熊猫博士看世界/" + topic
        if spec.get("fileName"):
            entry = find_file(api, folder, lambda n: n == spec["fileName"])
            return folder, entry["server_filename"]
        entry = find_file(api, folder,
                          lambda n: is_video(n) and panda_num(n) == index)
        return folder, entry["server_filename"]
    raise RuntimeError(f"unknown kind {kind}")


def episode_title(filename):
    """从文件名里取集名：去掉扩展名和开头的集号，剩下的就是集名；没有就返回 None。"""
    base = filename.rsplit(".", 1)[0] if "." in filename else filename
    if base.startswith("第"):
        m = re.match(r"第\d+集\s*[.、\-:：]?\s*(.*)", base)
        if m:
            return m.group(1).strip() or None
        return None
    m = re.match(r"\d+\s*[.、\-:：_ ]\s*(.*)", base)
    if m:
        return m.group(1).strip() or None
    return None


# ---------- 3. Groq 出题（只问要点和集名里明确提到的内容） ----------

def groq_outline_questions(title, topic, ep_name, points):
    material = "\n".join(f"- {p}" for p in points)
    ep_line = f"本集名字：{ep_name}\n" if ep_name else ""
    prompt = (
        "你是一位幼儿园老师。下面是一节课的要点（这节课讲了什么）和本集的名字：\n\n"
        f"课程：{title}\n{ep_line}要点：\n{material}\n\n"
        "请出 3 道选择题给 5 岁孩子，考察他是否认真看了这节课。要求：\n"
        "1. 题目用中文出，语言简单，适合 5 岁孩子听懂。\n"
        "2. 每道题 4 个选项，只有 1 个正确；干扰项要合理，不能一眼看穿，也不能有争议。\n"
        "正确答案的位置要随机打乱，不要总是第 1 个。\n"
        "3. 只问要点和集名里明确提到的内容；不要编这节课没提到的细节，不要问人名、地名、数字等容易记错的细节。\n"
        "4. 每道题都不要配图。\n"
        "只返回 JSON，不要其他文字，格式："
        '{"questions": [{"question": "...", "options": ["...", "...", "...", "..."], '
        '"answer": 0, "frame": null}]}'
    )
    last_err = None
    for attempt in range(2):
        r = pipeline.run(["python3", pipeline.GROQ, "chat",
                          "--model", "openai/gpt-oss-120b",
                          "--prompt", prompt, "--json"], timeout=180)
        if r.returncode != 0:
            last_err = "chat failed: " + r.stdout[-500:] + r.stderr[-500:]
            continue
        try:
            content = json.loads(r.stdout)["choices"][0]["message"]["content"]
            data = json.loads(content)
            qs = data["questions"]
            assert len(qs) == 3, f"expected 3 questions, got {len(qs)}"
            for q in qs:
                assert len(q["options"]) == 4, "options != 4"
                assert isinstance(q["answer"], int) and 0 <= q["answer"] <= 3, "bad answer"
                q["frame"] = None  # 现成材料没有视频截图
            return qs
        except Exception as e:
            last_err = str(e)
    raise RuntimeError(f"groq questions failed: {last_err}")


# ---------- 4. 生成一节课的题并传上服务器 ----------

def process(spec, state, api, outlines):
    lid = spec["id"]
    kind = spec["kind"]
    topic = spec["topic"]
    points = (outlines[0] if kind == "episode" else outlines[1]).get(topic)
    if not points:
        raise RuntimeError(f"Catalog 里没有主题 {topic} 的要点")
    folder, filename = resolve_episode_file(api, spec)
    ep_name = episode_title(filename)
    title = pipeline.lesson_title(spec)
    if ep_name:
        title = f"{title}：{ep_name}"
    log(f"[{lid}] 集名：{ep_name or '（无）'}，要点 {len(points)} 条")
    questions = groq_outline_questions(title, topic, ep_name, points)
    quiz = {
        "lessonId": lid,
        "title": title,
        "generatedAt": int(time.time()),
        "transcript": None,
        "segments": [],
        "questions": questions,
    }
    key = pipeline.quiz_key(lid)
    local = os.path.join(BASE, "work", key + ".json")
    os.makedirs(os.path.dirname(local), exist_ok=True)
    json.dump(quiz, open(local, "w", encoding="utf-8"), ensure_ascii=False, indent=2)
    r = pipeline.run(pipeline.SCP_BASE + [local, f"{pipeline.REMOTE}:/var/lib/banma-quiz/{key}.json"],
                     timeout=60)
    if r.returncode != 0:
        raise RuntimeError("scp failed: " + r.stdout[-300:] + r.stderr[-300:])
    state[lid] = {"status": "done", "at": int(time.time()), "source": "outline"}
    log(f"[{lid}] 完成 ✓ {key}.json")


# ---------- 5. 选课（复用 daily.py 的逻辑，只做百科和熊猫博士） ----------

def select_todo():
    cfg = daily.load_daily_state()
    watched, snap_per_day, starts = daily.read_progress(cfg)
    per_day = snap_per_day or cfg.get("per_day", {"reading": 1, "baike": 1, "panda": 1})
    state = {}
    if os.path.exists(pipeline.STATE_FILE):
        state = json.load(open(pipeline.STATE_FILE, encoding="utf-8"))
    done_ids = {k for k, v in state.items() if v.get("status") == "done"}
    todo = []
    for name, ordered in (("baike", daily.ordered_baike()),
                          ("panda", daily.ordered_panda())):
        n = int(per_day.get(name, 1))
        start_idx = 0
        if starts:
            for i, s in enumerate(ordered):
                if s["id"] in starts:
                    start_idx = i
                    break
        todo.extend([s for s in ordered[start_idx:]
                     if s["id"] not in done_ids and s["id"] not in watched][:n])
    return todo, state


def main():
    cfg = daily.load_daily_state()
    code = cfg.get("sync_code")
    if not code:
        raise SystemExit("daily-state.json 里没有 sync_code，做不了")
    outlines = parse_outlines()
    log(f"要点已解析：百科 {len(outlines[0])} 主题，熊猫博士 {len(outlines[1])} 主题")
    todo, state = select_todo()
    log(f"今日待做：{[s['id'] for s in todo]}")
    api = ServerBaidu(code)
    made, failed = [], []
    for spec in todo:
        try:
            process(spec, state, api, outlines)
            made.append(spec["id"])
        except Exception as e:
            state[spec["id"]] = {"status": "failed", "error": str(e)[:300]}
            log(f"[{spec['id']}] 失败 ✗ {e}")
            failed.append(spec["id"])
        json.dump(state, open(pipeline.STATE_FILE, "w", encoding="utf-8"),
                  ensure_ascii=False, indent=2)
        time.sleep(5)  # 只调列表接口，歇一下就行
    print(json.dumps({"made": made, "failed": failed}, ensure_ascii=False))
    log(f"今日出题（现成材料）：成功 {len(made)}，失败 {len(failed)}")


if __name__ == "__main__":
    main()
