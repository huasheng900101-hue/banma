#!/usr/bin/env python3
"""斑马 1.6 转写流水线：本地编排（v1.6）。

流程（每节课）：服务器 worker 下视频→抽音频+3 帧 → 音频拉回本地 →
Groq Whisper 转写 → Groq 出 3 道选择题 → 题目 JSON + 截图传回服务器 /var/lib/banma-quiz。
Groq key 只在 Muse 安全存储里（经 custom.groq 连接器调用），不进本脚本、不上服务器。

用法：python3 pipeline.py [--only KEY ...] [--limit N]
状态记在 state.json，做完的跳过；日志 pipeline.log；断了重跑接着做。
"""
import argparse
import json
import os
import re
import subprocess
import sys
import time
import urllib.parse

BASE = os.path.dirname(os.path.abspath(__file__))
WORK = os.path.join(BASE, "work")
STATE_FILE = os.path.join(BASE, "state.json")
LOG_FILE = os.path.join(BASE, "pipeline.log")
GROQ = "/home/hatch/workspace/custom-connectors/custom.groq/bin/groq.py"
SSH = ["ssh", "-i", "/home/hatch/.ssh/oracle-daily",
       "-o", "UserKnownHostsFile=/home/hatch/.ssh/known_hosts",
       "-o", "StrictHostKeyChecking=yes", "-o", "BatchMode=yes",
       "ubuntu@64.181.236.87"]
SCP_BASE = ["scp", "-i", "/home/hatch/.ssh/oracle-daily",
            "-o", "UserKnownHostsFile=/home/hatch/.ssh/known_hosts",
            "-o", "StrictHostKeyChecking=yes"]
REMOTE = "ubuntu@64.181.236.87"


def log(msg):
    line = f"{time.strftime('%H:%M:%S')} {msg}"
    print(line, flush=True)
    with open(LOG_FILE, "a", encoding="utf-8") as f:
        f.write(line + "\n")


def quiz_key(lesson_id):
    return urllib.parse.quote(lesson_id, safe="-_")


def run(cmd, timeout=600):
    r = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
    return r


def groq_transcribe(audio_path, language):
    r = run(["python3", GROQ, "transcribe", "--file", audio_path,
             "--language", language], timeout=300)
    if r.returncode != 0:
        raise RuntimeError("transcribe failed: " + r.stdout[-500:] + r.stderr[-500:])
    return json.loads(r.stdout)


def groq_questions(title, kind, transcript):
    prompt = (
        "你是一位幼儿园老师。下面是一节课的转写文字（可能有少量听错的字）：\n\n"
        f"课程：{title}\n转写：\n{transcript[:8000]}\n\n"
        "请出 3 道选择题给 5 岁孩子，考察他是否认真看了这节课。要求：\n"
        "1. 题目用中文出，语言简单，适合 5 岁孩子听懂。\n"
        "2. 每道题 4 个选项，只有 1 个正确；干扰项要合理，不能一眼看穿，也不能有争议。\n"
        "3. 只问转写里明确讲到的、有把握的内容；不要问人名、地名、数字等容易听错的细节；不要问转写里没有的东西。\n"
        "4. 如果这节课教了英文单词，至少 1 道题的选项直接用英文单词。\n"
        "5. 每道题配一张图：视频里截了 3 张图（frame 1 在视频约 1/4 处，frame 2 在约一半处，"
        "frame 3 在约 3/4 处），选最能说明这道题的一张填 frame（1/2/3），没有合适的填 null。\n"
        "只返回 JSON，不要其他文字，格式："
        '{"questions": [{"question": "...", "options": ["...", "...", "...", "..."], '
        '"answer": 0, "frame": 2}]}'
    )
    r = run(["python3", GROQ, "chat", "--prompt", prompt, "--json"], timeout=180)
    if r.returncode != 0:
        raise RuntimeError("chat failed: " + r.stdout[-500:] + r.stderr[-500:])
    content = json.loads(r.stdout)["choices"][0]["message"]["content"]
    data = json.loads(content)
    qs = data["questions"]
    assert len(qs) == 3, f"expected 3 questions, got {len(qs)}"
    for q in qs:
        assert len(q["options"]) == 4, "options != 4"
        assert isinstance(q["answer"], int) and 0 <= q["answer"] <= 3, "bad answer"
        assert q.get("frame") in (None, 1, 2, 3), "bad frame"
    return qs


def lesson_title(spec):
    kind = spec["kind"]
    if kind == "rhyme":
        return spec.get("title") or f"儿歌第{spec['index']}首"
    if kind == "lesson":
        return f"{spec['subject']} S{spec['level']} 第{spec['week']}周 第{spec['number']}节"
    if kind == "episode":
        return f"{spec['topic']} · 第{spec['index']}集"
    if kind == "panda":
        short = re.sub(r"^\d+\.", "", spec["topic"])
        return f"{short} · 第{spec['index']}集"
    return spec["id"]


BAIKE_TOPICS = [
    ("史前人类", 12), ("哺乳动物", 12), ("航天航空", 12), ("考古", 12),
    ("昆虫", 12), ("鸟类", 12), ("史记", 12), ("天文", 12),
    ("鱼类", 12), ("植物", 12), ("mini百科", 14), ("海洋动物", 12),
    ("机械", 12), ("揭秘食物", 12), ("微生物", 12), ("岩石与矿物", 12),
    ("地貌", 12), ("古生代动物", 12), ("恐龙", 12), ("欧洲文明", 12),
    ("人体", 12), ("生活中的化学", 12), ("世界古代文明", 12), ("伟大的发明", 12),
    ("物理", 12),
]

PANDA_TOPICS = [
    ("01.食物的诞生：走进食材的世界", [0, 1, 2, 3, 4, 5, 6, 7, 8]),
    ("02.巨兽的秘密：寻找恐龙消亡史", [0, 1, 2, 3, 4, 5, 6, 7, 8]),
    ("03.地球探险队：大自然的“坏脾气”", [0, 1, 2, 3, 4, 5, 6, 7, 8]),
    ("04.思维大爆炸：神奇植物在哪里", [1, 2, 3, 4, 5, 6, 7, 8]),
    ("05.人体小宇宙：吃喝拉撒那些事", [0, 1, 2, 3, 4, 5, 6, 7, 8]),
    ("06.超萌动物园：新奇动物大派对", [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16]),
    ("07.带你去旅行：玩转有趣的国家", [0, 1, 2, 3, 4, 5, 6, 7, 8]),
    ("08.极地大冒险：南北极探秘之旅", [0, 1, 2, 3, 4, 5, 6, 7, 8]),
    ("09.小小探索家：跟着地球去流浪", [0, 1, 2, 3, 4, 5, 6, 7, 8]),
    ("10.博物馆之旅：如果宝物会说话", [0, 1, 2, 3, 4, 5, 6, 7, 8]),
    ("11.新冠肺炎全科普", [1, 2, 3, 4]),
    ("12.昆虫奇遇记：小昆虫的大世界", [0, 1, 2, 3, 4, 5, 6, 7, 8]),
    ("13.奇趣水族馆：海洋动物总动员", [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16]),
    ("14.史前动物馆：恐龙世界探险记", [0, 1, 2, 3, 4, 5, 6, 7, 8]),
    ("15.垃圾分类总动员", [1, 2]),
    ("16.地球的前世今生", [0, 1, 2, 3, 4, 5, 6, 7, 8]),
    ("17.古生物进化史", [0, 1, 2, 3, 4, 5, 6, 7, 8]),
    ("18.奇幻非洲历险记", [0, 1, 2, 3, 4, 5, 6, 7, 8]),
    ("19.人类简史", [0, 1, 2, 3, 4, 5, 6, 7, 8]),
    ("20.人体奥秘", [0, 1, 2, 3, 4, 5, 6, 7, 8]),
    ("21.史前巨兽帝国", [0, 1, 2, 3, 4, 5, 6, 7, 8]),
    ("22.寻找外星人", [0, 1, 2, 4, 5, 6, 7, 8]),
    ("23.珍稀动物图鉴", [0, 1, 2, 3, 4, 5, 7, 8]),
    ("24.微生物王国", [0, 1, 2, 3, 4, 5, 6, 7, 8]),
    ("25.汽车的小秘密", [0]),
    ("26.孩子的科学必修课", [1, 2, 3, 4, 5, 6, 7, 8, 9]),
]


def manifest():
    # Dream 2026-12-02 12:27 定：语文从 S2 第一周第一节开始（S1 不做）；
    # 百科、熊猫博士按每天要上的做，每天出第二天的题（just-in-time，见 daily.py）。
    # 儿歌不用出题，英语、思维先不跑。
    # 总量：百科 302 + 熊猫博士 227 + 语文 S2–S4 720 = 1249 节。
    items = []
    for topic, count in BAIKE_TOPICS:
        for i in range(1, count + 1):
            items.append({"id": f"baike-{topic}-{i}", "kind": "episode",
                          "topic": topic, "index": i})
    for topic, indices in PANDA_TOPICS:
        for i in indices:
            spec = {"id": f"panda-{topic}-{i}", "kind": "panda",
                    "topic": topic, "index": i}
            if topic == "25.汽车的小秘密" and i == 0:
                spec["fileName"] = "熊猫博士看世界：汽车的小秘密.mp4"
            items.append(spec)
    for level in (2, 3, 4):
        for week in range(1, 49):
            for n in range(1, 6):
                items.append({"id": f"阅读-S{level}-w{week}-l{n}", "kind": "lesson",
                              "subject": "阅读", "level": level, "week": week, "number": n})
    return items


def process(spec, state):
    lid = spec["id"]
    key = quiz_key(lid)
    outdir = f"/tmp/banma16/{key}"
    localdir = os.path.join(WORK, key)
    os.makedirs(localdir, exist_ok=True)
    spec = dict(spec)
    spec["outdir"] = outdir
    log(f"[{lid}] worker 取课…")
    r = run(SSH + ["python3 /usr/local/bin/banma-lesson.py '" + json.dumps(spec, ensure_ascii=False) + "'"], timeout=600)
    if r.returncode != 0:
        raise RuntimeError("worker failed: " + (r.stdout + r.stderr)[-800:])
    summary = json.loads(r.stdout.strip().splitlines()[-1])
    if "error" in summary:
        raise RuntimeError("worker error: " + summary["error"])
    if spec["kind"] == "rhyme":
        fname = summary["file"]
        title = re.sub(r"^\d+[.\-]", "", fname)
        title = re.sub(r"\.(mp4|mov|ts)$", "", title, flags=re.I)
        spec["title"] = title
    log(f"[{lid}] {summary['file']} {summary['size']//1048576}MB {summary['duration']}s，音频拉回…")
    r = run(SCP_BASE + [f"{REMOTE}:{outdir}/audio.mp3", os.path.join(localdir, "audio.mp3")], timeout=300)
    if r.returncode != 0:
        raise RuntimeError("scp audio failed: " + r.stderr[-500:])
    lang = "en" if spec["kind"] == "rhyme" else "zh"
    log(f"[{lid}] Groq 转写…")
    tr = groq_transcribe(os.path.join(localdir, "audio.mp3"), lang)
    text = tr.get("text", "")
    segments = [{"start": round(s["start"], 1), "end": round(s["end"], 1), "text": s["text"]}
                for s in tr.get("segments", [])]
    log(f"[{lid}] 转写 {len(text)} 字，{len(segments)} 段，出题…")
    time.sleep(2)
    try:
        questions = groq_questions(lesson_title(spec), spec["kind"], text)
    except Exception:
        log(f"[{lid}] 出题第一次没成，再试一次")
        time.sleep(5)
        questions = groq_questions(lesson_title(spec), spec["kind"], text)
    quiz = {
        "lessonId": lid,
        "title": lesson_title(spec),
        "generatedAt": int(time.time()),
        "transcript": text,
        "segments": segments,
        "questions": questions,
    }
    qpath = os.path.join(localdir, "quiz.json")
    with open(qpath, "w", encoding="utf-8") as f:
        json.dump(quiz, f, ensure_ascii=False, indent=2)
    log(f"[{lid}] 传回服务器…")
    files = [qpath] + [os.path.join(localdir, f"frame{i}.jpg") for i in (1, 2, 3)]
    # 帧还在服务器上，直接在服务器端改名进题目目录
    r = run(SSH + [f"for i in 1 2 3; do cp {outdir}/frame$i.jpg /var/lib/banma-quiz/{key}-frame$i.jpg; done && rm -rf {outdir}"], timeout=120)
    if r.returncode != 0:
        raise RuntimeError("server frames failed: " + r.stderr[-500:])
    r = run(SCP_BASE + [qpath, f"{REMOTE}:/var/lib/banma-quiz/{key}.json"], timeout=120)
    if r.returncode != 0:
        raise RuntimeError("scp quiz failed: " + r.stderr[-500:])
    state[lid] = {"status": "done", "at": int(time.time()),
                  "duration": summary["duration"], "chars": len(text)}
    log(f"[{lid}] 完成 ✓ {len(questions)} 道题")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", nargs="*")
    ap.add_argument("--limit", type=int)
    args = ap.parse_args()
    os.makedirs(WORK, exist_ok=True)
    state = {}
    if os.path.exists(STATE_FILE):
        state = json.load(open(STATE_FILE, encoding="utf-8"))
    items = manifest()
    if args.only:
        items = [it for it in items if it["id"] in args.only]
    if args.limit:
        items = items[: args.limit]
    done = failed = 0
    for spec in items:
        if state.get(spec["id"], {}).get("status") == "done":
            continue
        try:
            process(spec, state)
            done += 1
        except Exception as e:
            state[spec["id"]] = {"status": "failed", "error": str(e)[:300]}
            log(f"[{spec['id']}] 失败 ✗ {e}")
            failed += 1
        json.dump(state, open(STATE_FILE, "w", encoding="utf-8"), ensure_ascii=False, indent=2)
        time.sleep(15)  # 百度连续下载会限流，每节之间歇一会儿
    log(f"本轮完成：成功 {done}，失败 {failed}")


if __name__ == "__main__":
    main()
