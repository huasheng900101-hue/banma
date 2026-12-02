import SwiftUI
import AVFoundation

// MARK: - 答题页（v1.6）：看完视频 → 答 3 道题 → 复习 → 打卡
//
// 题目会读出来（点喇叭读题目和选项），带视频截图，答错了不扣星。

/// 读题目的小喇叭：系统自带朗读，免费、离线。
final class QuizSpeaker: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    private let synth = AVSpeechSynthesizer()
    @Published var speaking = false

    override init() {
        super.init()
        synth.delegate = self
    }

    func speak(question: String, options: [String]) {
        stop()
        let labels = ["一", "二", "三", "四"]
        var text = question
        for (i, option) in options.enumerated() {
            text += "。选项\(labels[i])，\(option)"
        }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "zh-CN")
        utterance.rate = 0.5
        synth.speak(utterance)
        speaking = true
    }

    func stop() {
        synth.stopSpeaking(at: .immediate)
        speaking = false
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        speaking = false
    }
}

/// 视频截图（要带同步码才能取，和单词卡的直接取不一样）。
struct QuizFrameImage: View {
    let lessonId: String
    let frame: Int
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let image = image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 16))
            } else if failed {
                EmptyView()
            } else {
                ProgressView()
                    .frame(height: 120)
            }
        }
        .onAppear { load() }
    }

    private func load() {
        guard let url = QuizService.frameURL(lessonId: lessonId, frame: frame),
              let code = SyncManager.shared.normalizedCode() else {
            failed = true
            return
        }
        var request = URLRequest(url: url)
        request.setValue(code, forHTTPHeaderField: "X-Sync-Code")
        request.timeoutInterval = 10
        URLSession.shared.dataTask(with: request) { data, _, _ in
            DispatchQueue.main.async {
                if let data = data, let loaded = UIImage(data: data) {
                    image = loaded
                } else {
                    failed = true
                }
            }
        }.resume()
    }
}

struct QuizView: View {
    let quiz: LessonQuiz
    let accentColor: Color
    let onDone: () -> Void

    @State private var index = 0
    @State private var selected: Int? = nil
    @State private var correctCount = 0
    @State private var finished = false
    @StateObject private var speaker = QuizSpeaker()

    private var question: QuizQuestion { quiz.questions[index] }
    private var isLast: Bool { index == quiz.questions.count - 1 }
    private let letters = ["A", "B", "C", "D"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 12) {
                    Image("ZebraMascot")
                        .resizable()
                        .scaledToFill()
                        .frame(width: 56, height: 56)
                        .clipShape(Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text("答题时间")
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                        Text(quiz.title)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }

                if finished {
                    VStack(spacing: 16) {
                        Text(correctCount == quiz.questions.count ? "全答对了，真棒！" : "答完了！")
                            .font(.system(size: 26, weight: .bold, design: .rounded))
                        Text("答对 \(correctCount) / \(quiz.questions.count) 道")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                        Text("答错了也没关系，星星还在复习打卡那儿等你。")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button("去复习") {
                            onDone()
                        }
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .banmaGlass(tint: accentColor, interactive: true, cornerRadius: 16)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 20)
                } else {
                    Text("第 \(index + 1) / \(quiz.questions.count) 题")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    if let frame = question.frame {
                        QuizFrameImage(lessonId: quiz.lessonId, frame: frame)
                    }

                    Text(question.question)
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .fixedSize(horizontal: false, vertical: true)

                    Button {
                        if speaker.speaking {
                            speaker.stop()
                        } else {
                            speaker.speak(question: question.question, options: question.options)
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: speaker.speaking ? "speaker.wave.2.fill" : "speaker.wave.2")
                            Text(speaker.speaking ? "别读了" : "读题目")
                                .font(.headline)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .banmaGlass(cornerRadius: 16)
                    }
                    .buttonStyle(.plain)

                    ForEach(question.options.indices, id: \.self) { i in
                        Button {
                            guard selected == nil else { return }
                            selected = i
                            if i == question.answer { correctCount += 1 }
                            speaker.stop()
                        } label: {
                            HStack(spacing: 12) {
                                Text(letters[i])
                                    .font(.headline)
                                    .foregroundStyle(.white)
                                    .frame(width: 32, height: 32)
                                    .background(optionCircleColor(i))
                                    .clipShape(Circle())
                                Text(question.options[i])
                                    .font(.headline)
                                    .foregroundStyle(.primary)
                                    .multilineTextAlignment(.leading)
                                Spacer()
                                if selected != nil && i == question.answer {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(.green)
                                } else if selected == i && i != question.answer {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(.red)
                                }
                            }
                            .padding()
                            .banmaGlass(tint: optionTint(i), interactive: true, cornerRadius: 16)
                        }
                        .buttonStyle(.plain)
                        .disabled(selected != nil)
                    }

                    if let picked = selected {
                        if picked != question.answer {
                            Text("答错了也没关系，正确答案是“\(question.options[question.answer])”。")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        } else {
                            Text("答对了！")
                                .font(.subheadline)
                                .foregroundStyle(.green)
                        }
                        Button(isLast ? "答完了，去复习" : "下一题") {
                            speaker.stop()
                            selected = nil
                            if isLast {
                                finished = true
                            } else {
                                index += 1
                            }
                        }
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .banmaGlass(tint: accentColor, interactive: true, cornerRadius: 16)
                    }

                    Text("答错了不扣星，答完就去复习打卡。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding()
        }
        .onDisappear { speaker.stop() }
    }

    /// 选项圆圈的颜色：没选是主题色，选对变绿，选错变红。
    private func optionCircleColor(_ i: Int) -> Color {
        guard let picked = selected else { return accentColor }
        if i == question.answer { return .green }
        if i == picked { return .red }
        return accentColor
    }

    /// 选项卡片的底色：选对浅绿，选错浅红，其他透明。
    private func optionTint(_ i: Int) -> Color? {
        guard let picked = selected else { return nil }
        if i == question.answer { return Color.green.opacity(0.25) }
        if i == picked { return Color.red.opacity(0.15) }
        return nil
    }
}
