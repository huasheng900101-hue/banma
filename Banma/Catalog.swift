import Foundation
import SwiftUI

/// 课程表数据：级别、周、节的组织方式，以及网盘文件夹路径。
/// 注意：网盘里的文件夹名经常带【完结】之类的前后缀，而且每个级别写法都不一样，
/// 所以课和百科的文件夹一律动态找（BaiduAPI.resolveLessonFolder / resolveEncyclopediaTopicFolder），
/// 这里只留已经核对过的准确名字和不用拼路径的数据。
enum Catalog {
static let levels = 1...4
static let weeks = 1...48
static let lessonsPerWeek = 1...5

// MARK: - 文件夹名（2026-11-30 核对过的原样名字）

static func subjectFolder(_ subject: Subject) -> String {
switch subject {
case.english: return "斑马英语"
case.reading: return "斑马语文阅读"
case.thinking: return "斑马思维"
case.encyclopedia: return "斑马百科（已更新31部)"
}
}

static let wordCardAgeGroups = ["0-4岁单词卡", "4-5岁单词卡", "5-6岁单词卡"]

/// 英语儿歌文件夹（25 首平铺；名字已核对）
static func rhymesPath(root: String) -> String {
root + "/斑马英语儿歌"
}

// MARK: - 百科主题（25 个，集数按 2026-12-01 核对结果；mini百科 7 个子文件夹各 2 集，共 14 集）

static let encyclopediaTopics: [(name: String, episodes: Int)] = [
("史前人类", 12), ("哺乳动物", 12), ("航天航空", 12), ("考古", 12),
("昆虫", 12), ("鸟类", 12), ("史记", 12), ("天文", 12),
("鱼类", 12), ("植物", 12), ("mini百科", 14), ("海洋动物", 12),
("机械", 12), ("揭秘食物", 12), ("微生物", 12), ("岩石与矿物", 12),
("地貌", 12), ("古生代动物", 12), ("恐龙", 12), ("欧洲文明", 12),
("人体", 12), ("生活中的化学", 12), ("世界古代文明", 12), ("伟大的发明", 12), ("物理", 12),
]

/// 已知带课名的集（只核对到恐龙主题的两集，其余显示“第 N 集”）
static let knownEpisodeTitles: [String: [Int: String]] = [
"恐龙": [1: "探秘恐龙世界", 12: "上天入海的爬行动物"],
]

static func episodeTitle(topic: String, index: Int) -> String {
if let title = knownEpisodeTitles[topic]?[index] { return title}
return "第\(index)集"
}

// MARK: - 英语儿歌（25 首；2026-12-01 逐个核对过的真实歌名，标点原样）

static let knownRhymeTitles: [Int: String] = [
1: "The Alphabet Song",
2: "Bingo",
3: "Wheels on the Bus",
4: "Hokey Pokey",
5: "Old MacDonald Had a Farm",
6: "If You're Happy and You Know It",
7: "Jingle Bells",
8: "Five Little Monkeys Jumping on the Bed",
9: "Head，Shoulders，Knees and Toes",
10: "In Outer Space",
11: "Zack Went Over the Mountain",
12: "Rain,Rain,Go Away",
13: "We Like to Play Sports and Games",
14: "I'm a Little Teapot",
15: "Walking in the Jungle",
16: "What's Your Favorite Color？",
17: "Jelly on a plate",
18: "The Muffin Man",
19: "I Love Bubbles",
20: "Happy New Year",
21: "Once I Caught a Fish Alive",
22: "Clap Along with Me",
23: "Go Away",
24: "Humpty Dumpty",
25: "Twinkle,Twinkle,Little Star",
]

static func rhymeTitle(index: Int) -> String {
if let title = knownRhymeTitles[index] { return title}
return "儿歌 \(String(format: "%02d", index))"
}

// MARK: - 熊猫博士看世界（2026-11-30 逐个文件夹清点过，共 227 集 + 1 个介绍视频）
// 主题文件夹名是原样名字；indices 是里面实际有的集编号（有的缺号、有的用“第XX集”命名）。

static let pandaColor = Color(red: 0.25, green: 0.62, blue: 0.30)

static let pandaIntroFileName = "00.百科知识课.mp4"

static func pandaRootPath(root: String) -> String {
root + "/熊猫博士看世界"
}

static func pandaTopicPath(root: String, topic: String) -> String {
root + "/熊猫博士看世界/" + topic
}

static let pandaTopics: [(name: String, indices: [Int])] = [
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

/// 主题文件夹名去掉前面的编号（“01.食物的诞生…”→“食物的诞生…”）。
static func pandaShortName(_ folder: String) -> String {
if let dot = folder.firstIndex(of: ".") {
return String(folder[folder.index(after: dot)...])
}
return folder
}

/// 从熊猫博士视频文件名里提取集编号（“1.xxx.mp4”→1，“第01集 xxx.mp4”→1，无编号→nil）。
static func pandaFileNumber(_ fileName: String) -> Int? {
if fileName.hasPrefix("第") {
let digits = fileName.dropFirst().prefix(while: { $0.isNumber})
return Int(digits)
}
let first = fileName.split(separator: ".").first.map(String.init) ?? ""
return Int(first)
}

/// 从熊猫博士视频文件名里提取显示标题（去掉编号和.mp4）。
static func pandaDisplayTitle(_ fileName: String) -> String {
var name = fileName
if name.hasSuffix(".mp4") { name = String(name.dropLast(4))}
if name.hasPrefix("第"), let range = name.range(of: "集") {
return String(name[range.upperBound...]).trimmingCharacters(in:.whitespaces)
}
if let dot = name.firstIndex(of: ".") {
let title = String(name[name.index(after: dot)...])
if title.hasPrefix("熊猫博士看世界：") { return String(title.dropFirst("熊猫博士看世界：".count))}
return title
}
if name.hasPrefix("熊猫博士看世界：") { return String(name.dropFirst("熊猫博士看世界：".count))}
return name
}

// MARK: - 百度网盘网页地址

/// 打开网盘里某个文件夹的网页地址（新版网页用 disk/main#/all?path=…）
static func baiduFolderURL(path: String) -> URL? {
var components = URLComponents(string: "https://pan.baidu.com/disk/main")
let encoded = path.addingPercentEncoding(withAllowedCharacters:.urlQueryAllowed) ?? path
components?.fragment = "/all?path=" + encoded + "&vmode=list"
return components?.url
}

static let baiduHomeURL = URL(string: "https://pan.baidu.com/disk/main")!
}
