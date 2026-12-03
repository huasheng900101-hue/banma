#!/usr/bin/env python3
"""斑马转写流水线：服务器端取课 worker（v1.6）。

用法：python3 banma-lesson.py '<spec-json>'
spec: {"id": "课 id", "kind": "lesson|episode|rhyme|panda",
       "subject": "英语", "level": 1, "week": 1, "number": 1,   # lesson 用
       "topic": "史前人类", "index": 1,                        # episode/panda 用
       "fileName": "xxx.mp4",                                  # panda 已知文件名时
       "outdir": "/tmp/banma16/<key>"}
只打印一行 JSON 摘要（课名、文件大小、时长、产出路径），绝不打印直链和 token。

找文件夹/文件的规则和 app 里 BaiduAPI.swift 的动态找法一致：
课按级别文件夹含 S{level}、周文件夹按“第U单元-第W周”或“第N周”找；
百科按主题名找文件夹、按文件名开头数字找集；儿歌按 01/02 编号找；熊猫按主题文件夹、按编号找。
"""
import json
import os
import re
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

BAIDU_FILE = "/var/lib/banma-sync/baidu.json"
ROOT = "/斑马全套"
SUBJECT_FOLDERS = {"英语": "斑马英语", "阅读": "斑马语文阅读", "思维": "斑马思维"}
UA = {"User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0 Safari/537.36"}


def _load_tokens():
    with open(BAIDU_FILE, "r", encoding="utf-8") as f:
        return json.load(f)


def _refresh(tok):
    form = urllib.parse.urlencode({
        "grant_type": "refresh_token",
        "refresh_token": tok.get("refreshToken", ""),
        "client_id": tok.get("appKey", ""),
        "client_secret": tok.get("secretKey", ""),
    }).encode("utf-8")
    req = urllib.request.Request(
        "https://openapi.baidu.com/oauth/2.0/token", data=form, method="POST",
        headers={"Content-Type": "application/x-www-form-urlencoded",
                 "User-Agent": UA["User-Agent"]})
    with urllib.request.urlopen(req, timeout=15) as resp:
        data = json.load(resp)
    access = data.get("access_token")
    if not access:
        return None
    tok["accessToken"] = access
    if data.get("refresh_token"):
        tok["refreshToken"] = data["refresh_token"]
    import time
    if data.get("expires_in"):
        tok["expiresAt"] = time.time() + int(data["expires_in"])
    with open(BAIDU_FILE, "w", encoding="utf-8") as f:
        json.dump(tok, f)
    os.chmod(BAIDU_FILE, 0o600)
    return access


class Baidu:
    def __init__(self):
        self.tok = _load_tokens()
        self.access = self.tok.get("accessToken", "")

    def _get(self, url):
        # 百度连续下几个视频后有时会 403（限流），等一会儿、续一次 token 再试
        delay = 30
        for attempt in range(3):
            req = urllib.request.Request(url, headers=UA)
            try:
                with urllib.request.urlopen(req, timeout=30) as resp:
                    return json.loads(resp.read())
            except urllib.error.HTTPError as e:
                if e.code == 403 and attempt < 2:
                    try:
                        new = _refresh(self.tok)
                        if new:
                            self.access = new
                    except Exception:
                        pass
                    time.sleep(delay)
                    delay *= 2
                    continue
                raise RuntimeError(f"baidu http {e.code}")

    def list(self, d):
        url = ("https://pan.baidu.com/rest/2.0/xpan/file?method=list&dir="
               + urllib.parse.quote(d) + "&access_token=" + urllib.parse.quote(self.access))
        res = self._get(url)
        if res.get("errno") == -6:  # token 失效，续期一次再试
            new = _refresh(self.tok)
            if not new:
                raise RuntimeError("baidu refresh failed")
            self.access = new
            url = ("https://pan.baidu.com/rest/2.0/xpan/file?method=list&dir="
                   + urllib.parse.quote(d) + "&access_token=" + urllib.parse.quote(self.access))
            res = self._get(url)
        if res.get("errno") != 0:
            raise RuntimeError(f"baidu list errno {res.get('errno')} dir {d}")
        return res.get("list", [])

    def dlink(self, fs_id):
        url = ("https://pan.baidu.com/rest/2.0/xpan/multimedia?method=filemetas"
               "&access_token=" + urllib.parse.quote(self.access)
               + "&fsids=[" + str(fs_id) + "]&dlink=1")
        res = self._get(url)
        items = res.get("list") or []
        if not items or not items[0].get("dlink"):
            raise RuntimeError("no dlink")
        return items[0]["dlink"]

    def download(self, dlink, out):
        # 直链下载也可能 403（百度限流）：续 token、等一会儿再试，最多 3 次
        delay = 60
        for attempt in range(3):
            url = dlink + "&access_token=" + urllib.parse.quote(self.access)
            req = urllib.request.Request(url, headers=UA)
            total = 0
            try:
                with urllib.request.urlopen(req, timeout=300) as r, open(out, "wb") as f:
                    while True:
                        chunk = r.read(1 << 20)
                        if not chunk:
                            break
                        f.write(chunk)
                        total += len(chunk)
                return total
            except urllib.error.HTTPError as e:
                if e.code == 403 and attempt < 2:
                    try:
                        new = _refresh(self.tok)
                        if new:
                            self.access = new
                    except Exception:
                        pass
                    time.sleep(delay)
                    delay *= 2
                    continue
                raise


def number_after_di(name):
    i = name.find("第")
    if i < 0:
        return None
    m = re.match(r"\d+", name[i + 1:])
    return int(m.group(0)) if m else None


def week_number(name):
    if "周" not in name or "第" not in name:
        return None
    start = name.find("第") + 1
    end = name.rfind("周")
    if start >= end:
        return None
    digits = re.sub(r"\D", "", name[start:end])
    return int(digits) if digits else None


def unit_week(name):
    parts = name.split("-")
    if len(parts) != 2:
        return None
    u = number_after_di(parts[0])
    w = number_after_di(parts[1])
    if u is None or w is None or "单元" not in parts[0] or "周" not in parts[1]:
        return None
    return (u, w)


def episode_number(name):
    m = re.match(r"\d+", name)
    return int(m.group(0)) if m else None


def is_video(name):
    low = name.lower()
    return low.endswith(".mp4") or low.endswith(".mov") or low.endswith(".ts")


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


def resolve(api, spec):
    kind = spec["kind"]
    if kind == "rhyme":
        folder = ROOT + "/斑马英语儿歌"
        idx = spec["index"]
        return folder, find_file(api, folder,
                                 lambda n: n.split(".")[0] == f"{idx:02d}")
    if kind == "lesson":
        subject = spec["subject"]
        level = spec["level"]
        week = spec["week"]
        number = spec["number"]
        subject_path = ROOT + "/" + SUBJECT_FOLDERS[subject]
        level_path = child_folder(api, subject_path, lambda n: f"S{level}" in n)
        entries = [e for e in api.list(level_path) if e.get("isdir")]
        unit = (week - 1) // 4 + 1
        week_in_unit = (week - 1) % 4 + 1
        folder = None
        for e in entries:
            if unit_week(e["server_filename"]) == (unit, week_in_unit):
                folder = level_path + "/" + e["server_filename"]
                break
        if folder is None:
            for e in entries:
                n = e["server_filename"]
                if "单元" not in n and week_number(n) == week:
                    folder = level_path + "/" + n
                    break
        if folder is None:
            for e in entries:
                n = e["server_filename"]
                if "单元" in n and "-" not in n and number_after_di(n) == unit:
                    unit_path = level_path + "/" + n
                    for sub in api.list(unit_path):
                        if sub.get("isdir") and week_number(sub["server_filename"]) == week_in_unit:
                            folder = unit_path + "/" + sub["server_filename"]
                            break
                    break
        if folder is None:
            raise RuntimeError(f"week folder not found: {subject} S{level} week {week}")
        # 有的级别文件是 1.mp4，有的补 0 写成 01.mp4（语文 S2 就是），两个都认：
        # 文件名去掉扩展名是纯数字、数字等于课号就行。
        def lesson_match(n):
            if not is_video(n):
                return False
            base = n.rsplit(".", 1)[0]
            return base.isdigit() and int(base) == number
        return folder, find_file(api, folder, lesson_match)
    if kind == "episode":
        topic = spec["topic"]
        index = spec["index"]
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
            return subfolder, videos[(index - 1) % 2]
        folder = child_folder(api, baike, lambda n: topic in n)
        return folder, find_file(api, folder,
                                 lambda n: is_video(n) and episode_number(n) == index)
    if kind == "panda":
        topic = spec["topic"]
        index = spec["index"]
        if not topic:
            folder = ROOT + "/熊猫博士看世界"
            return folder, find_file(api, folder, lambda n: n == "00.百科知识课.mp4")
        folder = ROOT + "/熊猫博士看世界/" + topic
        if spec.get("fileName"):
            want = spec["fileName"]
            return folder, find_file(api, folder, lambda n: n == want)
        def panda_num(name):
            if name.startswith("第"):
                m = re.match(r"\d+", name[1:])
                return int(m.group(0)) if m else None
            first = name.split(".")[0]
            return int(first) if first.isdigit() else None
        return folder, find_file(api, folder,
                                 lambda n: is_video(n) and panda_num(n) == index)
    raise RuntimeError(f"unknown kind {kind}")


def probe_duration(spec):
    """只探总时长：找到文件、拿到直链，让 ffprobe 直接读网上的视频头（只读几 MB，不下载整个视频）。
    只打印一行 {"duration": 秒数或 null}，绝不打印直链和 token。"""
    api = Baidu()
    folder, entry = resolve(api, spec)
    dlink = api.dlink(entry["fs_id"])
    url = dlink + "&access_token=" + urllib.parse.quote(api.access)
    r = subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration",
                        "-of", "csv=p=0", url], capture_output=True, text=True, timeout=90)
    out = (r.stdout or "").strip()
    try:
        dur = float(out)
        if dur <= 0:
            dur = None
    except ValueError:
        dur = None
    print(json.dumps({"duration": dur}, ensure_ascii=False))


def main():
    if len(sys.argv) >= 3 and sys.argv[1] == "--probe-duration":
        try:
            probe_duration(json.loads(sys.argv[2]))
        except Exception as e:
            print(json.dumps({"duration": None, "error": str(e)}, ensure_ascii=False))
        return
    spec = json.loads(sys.argv[1])
    outdir = spec["outdir"]
    os.makedirs(outdir, exist_ok=True)
    api = Baidu()
    folder, entry = resolve(api, spec)
    name = entry["server_filename"]
    video = os.path.join(outdir, "video.mp4")
    size = api.download(api.dlink(entry["fs_id"]), video)
    dur = float(subprocess.check_output(
        ["ffprobe", "-v", "error", "-show_entries", "format=duration",
         "-of", "csv=p=0", video], text=True).strip())
    audio = os.path.join(outdir, "audio.mp3")
    subprocess.run(["ffmpeg", "-y", "-v", "error", "-i", video,
                    "-vn", "-ac", "1", "-ar", "16000", "-b:a", "64k", audio],
                   check=True)
    frames = []
    for i, frac in enumerate((0.25, 0.5, 0.75), start=1):
        frame = os.path.join(outdir, f"frame{i}.jpg")
        subprocess.run(["ffmpeg", "-y", "-v", "error", "-ss", str(dur * frac),
                        "-i", video, "-frames:v", "1", "-vf", "scale=640:-1",
                        "-q:v", "3", frame], check=True)
        frames.append(frame)
    os.remove(video)
    print(json.dumps({
        "id": spec["id"], "dir": folder, "file": name, "size": size,
        "duration": round(dur, 1), "audio": audio, "frames": frames,
    }, ensure_ascii=False))


if __name__ == "__main__":
    try:
        main()
    except Exception as e:
        print(json.dumps({"error": str(e)}, ensure_ascii=False))
        sys.exit(1)
