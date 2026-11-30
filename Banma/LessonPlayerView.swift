import SwiftUI

// MARK: - 可播放的东西：课 / 百科集 / 儿歌

enum PlayTarget: Identifiable {
case lesson(Lesson)
case episode(Episode)
case rhyme(Rhyme)

var id: String {
switch self {
case.lesson(let l): return l.id
case.episode(let e): return e.id
case.rhyme(let r): return r.id
}
}

var title: String {
switch self {
case.lesson(let l): return l.displayName
case.episode(let e): return e.displayName
case.rhyme(let r): return r.title
}
}

var subtitle: String {
switch self {
case.lesson: return "视频课 · 约 7–15 分钟"
case.episode: return "百科视频 · 约 10 分钟"
case.rhyme: return "英语儿歌 · 约 2 分钟"
}
}

var accentColor: Color {
switch self {
case.lesson(let l): return l.subject.color
case.episode: return Subject.encyclopedia.color
case.rhyme: return Subject.english.color
}
}

var symbol: String {
switch self {
case.lesson(let l): return l.subject.symbol
case.episode: return Subject.encyclopedia.symbol
case.rhyme: return "music.note"
}
}

/// 要打开的网盘文件夹路径
func folderPath(root: String) -> String {
switch self {
case.lesson(let l):
return Catalog.weekFolderPath(root: root, subject: l.subject, level: l.level, week: l.week)
case.episode(let e):
return Catalog.encyclopediaTopicPath(root: root, topic: e.topic)
case.rhyme:
return Catalog.rhymesPath(root: root)
}
}

/// 尽量自动点开的文件名（不知道确切文件名时为 nil，靠用户自己点）
var autoOpenFileName: String? {
switch self {
case.lesson(let l):
return l.fileName
case.episode(let e):
guard let known = Catalog.knownEpisodeTitles[e.topic]?[e.index] else { return nil}
return "\(e.index).\(known).mp4"
case.rhyme(let r):
guard let known = Catalog.knownRhymeTitles[r.index] else { return nil}
return "\(String(format: "%02d", r.index)).\(known).mp4"
}
}

/// 看完后的复习类型
var review: ReviewKind {
switch self {
case.lesson(let l):
switch l.subject {
case.english: return.wordCards(level: l.level)
case.thinking:
if l.level == 1 { return.thinkingS1(week: l.week)}
return.plain
default: return.plain
}
default: return.plain
}
}

/// 打开时给用户的提示
var openHint: String {
if let name = autoOpenFileName {
return "正在为你打开 \(name)，点一下就能播"
}
switch self {
case.episode(let e): return "请在列表里点击第 \(e.index) 集"
case.rhyme(let r): return "请在列表里点击第 \(r.index) 首"
case.lesson(let l): return "请在列表里点击 \(l.fileName)"
}
}
}

enum ReviewKind {
case wordCards(level: Int)
case thinkingS1(week: Int)
case plain
}

extension ProgressStore {
/// 下一集没看完的百科（按主题顺序找）
func nextEpisode() -> Episode? {
for (topic, count) in Catalog.encyclopediaTopics {
for index in 1...count {
let episode = Episode(topic: topic, index: index, title: Catalog.episodeTitle(topic: topic, index: index))
if !completed.contains(episode.id) { return episode}
}
}
return nil
}
}

// MARK: - 播放页：看视频 → 复习 → 打卡

struct LessonPlayerView: View {
let target: PlayTarget
@EnvironmentObject var progress: ProgressStore
@EnvironmentObject var settings: AppSettings
@Environment(\.dismiss) var dismiss

@State private var stage: Stage = .watching

enum Stage { case watching, reviewing, done}

var body: some View {
NavigationStack {
VStack(spacing: 0) {
switch stage {
case.watching:
watchingView
case.reviewing:
ReviewView(target: target) { stage = .done}
case.done:
DoneView(target: target) { dismiss()}
}
}
.navigationTitle(target.title)
.navigationBarTitleDisplayMode(.inline)
.toolbar {
ToolbarItem(placement:.cancellationAction) {
Button("退出") { dismiss()}
}
}
}
}

private var watchingView: some View {
VStack(spacing: 0) {
if let url = Catalog.baiduFolderURL(path: target.folderPath(root: settings.baiduRoot)) {
BaiduWebView(url: url, autoOpenFileName: target.autoOpenFileName) {
// 视频播完了，自动进复习
stage = .reviewing
}
} else {
Text("打不开这个文件夹，检查一下网盘路径。")
.padding()
}
VStack(spacing: 12) {
Text(target.openHint)
.font(.subheadline)
.foregroundStyle(.secondary)
.multilineTextAlignment(.center)
Button("看完了，去复习") {
stage = .reviewing
}
.font(.headline)
.foregroundStyle(.white)
.frame(maxWidth:.infinity)
.padding(.vertical, 14)
.background(target.accentColor)
.clipShape(RoundedRectangle(cornerRadius: 16))
}
.padding()
.background(Color(.systemBackground))
}
}
}

// MARK: - 复习页

struct WebPage: Identifiable {
let id = UUID()
let url: URL
let title: String
let autoOpenFileName: String?
}

struct ReviewView: View {
let target: PlayTarget
let onDone: () -> Void
@EnvironmentObject var progress: ProgressStore
@EnvironmentObject var settings: AppSettings
@State private var page: WebPage?

var body: some View {
ScrollView {
VStack(alignment:.leading, spacing: 20) {
HStack(spacing: 12) {
Image("ZebraMascot")
.resizable()
.scaledToFill()
.frame(width: 56, height: 56)
.clipShape(Circle())
VStack(alignment:.leading, spacing: 2) {
Text("复习时间")
.font(.system(size: 22, weight:.bold, design:.rounded))
Text(target.title)
.font(.subheadline)
.foregroundStyle(.secondary)
}
}

switch target.review {
case.wordCards:
Text("读一读下面的单词卡，认识的就大声读出来吧。")
.font(.headline)
ForEach(Catalog.wordCardAgeGroups, id: \.self) { group in
ReviewMaterialButton(title: group + "单词卡", subtitle: "图片单词卡 · 点开慢慢看") {
if let url = Catalog.baiduFolderURL(path: Catalog.wordCardPath(root: settings.baiduRoot, ageGroup: group)) {
page = WebPage(url: url, title: group + "单词卡", autoOpenFileName: nil)
}
}
}
case.thinkingS1(let week):
Text("这节课的配套练习在这里，看一看、做一做。")
.font(.headline)
if week <= 32 {
let unit = (week - 1) / 4 + 1
ReviewMaterialButton(title: "第\(unit)单元练习", subtitle: "配套 PDF") {
let folder = settings.baiduRoot + "/斑马思维/斑马思维S1"
if let url = Catalog.baiduFolderURL(path: folder) {
page = WebPage(url: url, title: "第\(unit)单元练习", autoOpenFileName: "第\(unit)单元.pdf")
}
}
}
let month = (week - 1) / 12 + 1
ReviewMaterialButton(title: "S1第\(month)月练习", subtitle: "配套 PDF") {
let folder = settings.baiduRoot + "/斑马思维/斑马思维S1"
if let url = Catalog.baiduFolderURL(path: folder) {
page = WebPage(url: url, title: "S1第\(month)月练习", autoOpenFileName: "S1第\(month)月.pdf")
}
}
case.plain:
Text("想一想这节课学到了什么，跟爸爸妈妈讲一讲吧。")
.font(.headline)
.padding()
.frame(maxWidth:.infinity)
.background(Color(.secondarySystemBackground))
.clipShape(RoundedRectangle(cornerRadius: 16))
}

Button("复习完了，打卡") {
progress.complete(target.id)
onDone()
}
.font(.headline)
.foregroundStyle(.white)
.frame(maxWidth:.infinity)
.padding(.vertical, 14)
.background(target.accentColor)
.clipShape(RoundedRectangle(cornerRadius: 16))
}
.padding()
}
.sheet(item: $page) { page in
NavigationStack {
BaiduWebView(url: page.url, autoOpenFileName: page.autoOpenFileName)
.ignoresSafeArea()
.navigationTitle(page.title)
.navigationBarTitleDisplayMode(.inline)
.toolbar {
ToolbarItem(placement:.cancellationAction) {
Button("完成") { self.page = nil}
}
}
}
}
}
}

struct ReviewMaterialButton: View {
let title: String
let subtitle: String
let action: () -> Void

var body: some View {
Button(action: action) {
HStack {
Image(systemName: "doc.text.fill")
.font(.title2)
.foregroundStyle(Color(red: 0.95, green: 0.60, blue: 0.10))
VStack(alignment:.leading, spacing: 2) {
Text(title)
.font(.headline)
.foregroundStyle(.primary)
Text(subtitle)
.font(.caption)
.foregroundStyle(.secondary)
}
Spacer()
Image(systemName: "chevron.right")
.foregroundStyle(.secondary)
}
.padding()
.background(Color(.secondarySystemBackground))
.clipShape(RoundedRectangle(cornerRadius: 16))
}
.buttonStyle(.plain)
}
}

// MARK: - 完成页

struct DoneView: View {
let target: PlayTarget
let onClose: () -> Void
@EnvironmentObject var progress: ProgressStore

var body: some View {
VStack(spacing: 20) {
Spacer()
Text("⭐")
.font(.system(size: 90))
Text("太棒了！")
.font(.system(size: 30, weight:.bold, design:.rounded))
Text("\(target.title) 学完啦\n又得一颗小星星")
.font(.headline)
.foregroundStyle(.secondary)
.multilineTextAlignment(.center)
Text("一共 \(progress.stars) 颗星星")
.font(.subheadline)
.foregroundStyle(.secondary)
.padding(.horizontal, 16)
.padding(.vertical, 8)
.background(Color.yellow.opacity(0.2))
.clipShape(Capsule())
Spacer()
Button("回到今日") {
onClose()
}
.font(.headline)
.foregroundStyle(.white)
.frame(maxWidth:.infinity)
.padding(.vertical, 14)
.background(target.accentColor)
.clipShape(RoundedRectangle(cornerRadius: 16))
.padding()
}
}
}
