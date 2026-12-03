# 斑马答题流水线（quiz-pipeline）

2026-12-03 从米修的机器移交给鹿鹿。出题脚本原来只在米修本地，现放进仓库，app 代码和出题脚本都在一个地方。

## 文件说明

- `outline_quiz.py` —— 当前在用的出题脚本（2026-12-02 晚 Dream 定：改成现成材料出题）。读 `Catalog.swift` 里的百科/熊猫博士要点 + 每集真实集名（Baidu 列表接口走服务器代理 + curl 拿，只拿文件名、不下视频），Groq `gpt-oss-120b` 出 3 道选择题（只能依据要点+集名，不许编），无截图。题目写到服务器 `/var/lib/banma-quiz/`。每天 20:00 跑，做第二天的题。
- `pipeline.py` —— 转写出题（备用）。百度下载整天报 403，走不通才改成现成材料；以后百度松了，阅读还能用它。不要删。
- `daily.py` —— 转写法时代的每日驱动（just-in-time 选课），备用。`outline_quiz.py` 复用它的选课逻辑和 `load_daily_state()`。
- `banma-lesson.py` —— 服务器上的转写 worker。正式的跑在 free-arm-1 的 `/usr/local/bin/banma-lesson.py`，这里是同款备份。
- `state.json` —— 已出题记录（做过哪些课、成功/失败）。接手时带着它，别从头做；里面的儿歌条目是转写法时代留下的历史，outline 只做百科和熊猫博士。

## 不在仓库里的东西（绝不要提交）

- `daily-state.json` —— 里面有同步码（`sync_code`）。只存本地文件，绝不进仓库、绝不贴聊天。接手时自己建一个：`{"sync_code": "<8 位同步码>"}`，同步码从服务器快照文件名取，或找 Dream 要。
- 日志（`*.log`）、`__pycache__/`、`work/`、`pilot/` —— 中间产物，不提交。

## 接手时要改的路径（原来写的是米修机器的绝对路径）

- `outline_quiz.py` 里的 `CATALOG`：改成你自己 clone 的 `Banma/Catalog.swift` 路径。
- `pipeline.py` 里的 `GROQ`（Groq 调用 helper）、`SSH`/`SCP_BASE` 里的密钥路径（`~/.ssh/oracle-daily`）：改成你自己的。
- Groq key 在米修的安全存储里，带不过来——你要自己准备一个 Groq API key（免费账号就行），走你自己的连接器/helper 调用 `groq.py`。

## 每天 20:00 的 cron（要在你那边重建）

原来是米修 Muse 上的定时任务 `banma-quiz-pipeline-progress`，每天 20:00，跑在米修机器上——所以它不会出现在你的定时任务列表、也不会出现在服务器 crontab 里。你接手要在你那边建一个同样的：

1. 先查进程，确认没有 `outline_quiz.py` / `daily.py` / `pipeline.py` 在跑，避免重复启动。
2. 跑 `python3 <你的路径>/outline_quiz.py`，它从服务器同步快照读进度（学完的课跳过，每天几节按 app 里的设置来；只做百科和熊猫博士；失败的第二天自动重跑）。
3. 数一下 `state.json` 里两科已出题的总数，报一句短进度。
4. 失败超过 1 节、或连续两天同一节失败：告诉 Dream 哪节没出成、原因是什么；不要自己改清单、不要高频重试。
5. 观察记录写到当天的 `~/memory/YYYY-MM-DD.md`，不要改 `MEMORY.md`。token、订阅链接原文、同步码绝不写进聊天或日志。

在你能跑之前，米修那边的 cron 继续跑，不会断档。
