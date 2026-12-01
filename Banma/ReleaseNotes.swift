import Foundation

/// 每个版本的更新内容：显示在“我的 → 更新内容”里，也用于 GitHub 发布页。
enum ReleaseNotes {
static let currentVersion = "1.4.1"

static let notes: [(version: String, items: [String])] = [
("1.4.1", [
"修好了视频黑屏播不出来：直链的签名不能被改写，现在原样保留链接再拼 token",
]),
("1.4", [
"登录改成官方关联方式：去百度开放平台建个应用，关联一次，之后自动续期，不会再掉登录",
"视频、单词卡、练习都走官方接口，更稳了",
"网络抖动时会自动再试，不会一次断了就报错",
]),
("1.3.2", [
"登录更稳了：现在把浏览器里所有百度 cookie 都带上，不只带 BDUSS 和 STOKEN",
"“我的”里多了登录诊断，能看到 BDUSS 和 STOKEN 在不在",
]),
("1.3.1", [
"修好了视频打不开（错误 -6）：百度接口除了登录凭证还要另外一个 STOKEN，现在一起带上了",
"登录不再几秒就掉",
]),
("1.3", [
"视频打不开修好了：现在 app 自己去网盘里找文件夹，名字带【完结】之类的也能找到",
"整个界面换成液态玻璃",
"底部多了熊猫博士，每天学一节",
"清除学习记录要确认两次，防止哈哈不小心点到",
"更新内容可以在“我的”里看到",
"“我的”里可以检查更新，有新版本直接下载",
]),
("1.1", [
"点课程直接在 app 里播放，不用跳百度网盘",
"“我的”里显示已登录和用户名",
"单词卡直接在 app 里看",
"思维 S1 的练习 PDF 直接在 app 里看",
]),
("1.0", [
"斑马学习 app 第一版",
]),
]

static var currentItems: [String] {
guard let entry = notes.first(where: { $0.version == currentVersion }) else { return [] }
return entry.items
}
}
