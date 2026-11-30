import Foundation

/// 课程表数据：级别、周、节的组织方式，以及网盘文件夹路径。
/// 路径按 2026-11-30 清点的分享结构写；个别没钻到底的文件夹
///（英语 S2/S3、思维 S2/S4 的周内结构）按已核对的规律推断，
///若网盘里的实际文件夹名有出入，在设置里改根路径或等更新。
enum Catalog {
static let levels = 1...4
static let weeks = 1...48
static let lessonsPerWeek = 1...5

// MARK: - 文件夹名

static func subjectFolder(_ subject: Subject) -> String {
switch subject {
case.english: return "斑马英语"
case.reading: return "斑马语文阅读"
case.thinking: return "斑马思维"
case.encyclopedia: return "斑马百科（已更新31部)"
}
}

static func levelFolder(subject: Subject, level: Int) -> String {
switch subject {
case.english:
switch level {
case 1: return "斑马英语S1"
case 2: return "英语 S2"
case 3: return "英语 S3"
default: return "英语 S4（共48周 每周5节课）"
}
case.thinking:
switch level {
case 1: return "斑马思维S1"
case 2: return "斑马思维S2"
case 3: return "斑马思维S3"
default: return "斑马思维S4"
}
case.reading:
switch level {
case 1: return "斑马语文S1"
case 2: return "斑马语文S2"
case 3: return "斑马语文S3"
default: return "斑马语文S4"
}
case.encyclopedia:
return "斑马百科（已更新31部)"
}
}

/// 某一周的文件夹在网盘里的完整路径。
/// 英语 S4：每 4 周一个单元；思维 S1：前 32 周在第 1–8 单元里，
/// 第 33–48 周平铺；其余都是 48 周平铺。
static func weekFolderPath(root: String, subject: Subject, level: Int, week: Int) -> String {
let base = root + "/" + subjectFolder(subject) + "/" + levelFolder(subject: subject, level: level)
let weekName = "第\(String(format: "%02d", week))周"
switch (subject, level) {
case (.english, 4):
let unit = (week - 1) / 4 + 1
let weekInUnit = (week - 1) % 4 + 1
return base + "/第\(unit)单元/第\(String(format: "%02d", weekInUnit))周"
case (.thinking, 1):
if week <= 32 {
let unit = (week - 1) / 4 + 1
let weekInUnit = (week - 1) % 4 + 1
return base + "/第\(unit)单元/第\(String(format: "%02d", weekInUnit))周"
} else {
return base + "/" + weekName
}
default:
return base + "/" + weekName
}
}

/// 思维 S1 第 N 单元的配套 PDF（第 N 单元.pdf）
static func thinkingUnitPDFPath(root: String, unit: Int) -> String {
root + "/斑马思维/斑马思维S1/第\(unit)单元.pdf"
}

/// 英语单词卡文件夹（0-4 岁 / 4-5 岁 / 5-6 岁）
static func wordCardPath(root: String, ageGroup: String) -> String {
root + "/斑马英语/斑马英语单词卡/" + ageGroup
}

static let wordCardAgeGroups = ["0-4岁单词卡", "4-5岁单词卡", "5-6岁单词卡"]

/// 英语配套练习册文件夹
static func workbookPath(root: String) -> String {
root + "/斑马英语/配套/斑马练习册"
}

/// 英语儿歌文件夹（25 首平铺）
static func rhymesPath(root: String) -> String {
root + "/斑马英语儿歌"
}

/// 百科某主题的文件夹
static func encyclopediaTopicPath(root: String, topic: String) -> String {
root + "/斑马百科（已更新31部)/" + topic
}

// MARK: - 百科主题（25 个，集数按清点结果；未注明的按 12 集）

static let encyclopediaTopics: [(name: String, episodes: Int)] = [
("史前人类", 12), ("哺乳动物", 12), ("航天航空", 12), ("考古", 12),
("昆虫", 12), ("鸟类", 12), ("史记", 13), ("天文", 12),
("鱼类", 12), ("植物", 12), ("mini百科", 7), ("海洋动物", 12),
("机械", 12), ("揭秘食物", 12), ("微生物", 12), ("岩石与矿物", 14),
("地貌", 12), ("古生代动物", 12), ("恐龙", 12), ("欧洲文明", 12),
("人体", 12), ("生活中的化学", 13), ("世界古代文明", 12), ("伟大的发明", 12), ("物理", 12),
]

/// 已知带课名的集（只核对到恐龙主题的两集，其余显示“第 N 集”）
static let knownEpisodeTitles: [String: [Int: String]] = [
"恐龙": [1: "探秘恐龙世界", 12: "巨龙的黄昏"],
]

static func episodeTitle(topic: String, index: Int) -> String {
if let title = knownEpisodeTitles[topic]?[index] { return title}
return "第\(index)集"
}

// MARK: - 英语儿歌（25 首；只核对到 5 首的歌名，其余显示“第 N 首”）

static let knownRhymeTitles: [Int: String] = [
1: "The Alphabet Song",
2: "The Wheels On The Bus",
7: "Five Little Ducks",
16: "The Ants Go Marching",
25: "Twinkle Twinkle Little Star",
]

static func rhymeTitle(index: Int) -> String {
if let title = knownRhymeTitles[index] { return title}
return "儿歌 \(String(format: "%02d", index))"
}

// MARK: - 百度网盘网页地址

/// 打开网盘里某个文件夹的网页地址（新版网页用 disk/main#/all?path=…）
static func baiduFolderURL(path: String) -> URL? {
var components = URLComponents(string: "https://pan.baidu.com/disk/main")
let encoded = path.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? path
components?.fragment = "/all?path=" + encoded + "&vmode=list"
return components?.url
}

static let baiduHomeURL = URL(string: "https://pan.baidu.com/disk/main")!
}
