import Foundation

// MARK: - 课后答题（v1.6）：题目是服务器上转写流水线出的
//
// 流水线在 Dream 自己的 Oracle 服务器上跑：下视频 → ffmpeg 抽音频和截图 →
// Groq Whisper 转写 → Groq 出 3 道选择题 → 题目 JSON + 截图存在 /var/lib/banma-quiz，
// 由 banma-sync 服务的 /quiz/ 位置提供，和同步用同一把钥匙（X-Sync-Code）。
// app 只管取：有题就答，没题（还没生成）就直接进复习，不卡住打卡。
// 答错了不扣星，星星只在复习页点“打卡”时才给。

struct QuizQuestion: Codable {
    let question: String
    let options: [String]
    let answer: Int
    /// 配图是第几张视频截图（1/2/3，分别在视频约 1/4、1/2、3/4 处）；nil 就是没配图。
    let frame: Int?
}

struct LessonQuiz: Codable {
    let lessonId: String
    let title: String
    /// 全文转写（留给以后领读用，现在答题不用它）。
    let transcript: String?
    let questions: [QuizQuestion]
}

enum QuizService {
    /// 课 id 转成服务器上的文件名：百分号编码，只留字母数字和 -_.~，
    /// 和服务器流水线里 quote(lesson_id, safe='-_') 的结果一致。
    /// 比如 "英语-S1-w1-l1" → "%E8%8B%B1%E8%AF%AD-S1-w1-l1"。
    static func quizKey(for lessonId: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-_.~")
        return lessonId.addingPercentEncoding(withAllowedCharacters: allowed) ?? lessonId
    }

    /// 取一节课的题。200 且能解出来就返回，没有题（404）或没配服务器就返回 nil。
    static func fetch(lessonId: String, completion: @escaping (LessonQuiz?) -> Void) {
        guard let base = SyncManager.shared.normalizedServerURL(),
              let code = SyncManager.shared.normalizedCode() else {
            completion(nil)
            return
        }
        let url = base
            .appendingPathComponent("quiz")
            .appendingPathComponent(quizKey(for: lessonId) + ".json")
        var request = URLRequest(url: url)
        request.setValue(code, forHTTPHeaderField: "X-Sync-Code")
        request.timeoutInterval = 10
        URLSession.shared.dataTask(with: request) { data, response, _ in
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  let data = data,
                  let quiz = try? JSONDecoder().decode(LessonQuiz.self, from: data),
                  quiz.questions.count >= 1 else {
                completion(nil)
                return
            }
            completion(quiz)
        }.resume()
    }

    /// 第几张视频截图的地址（带同步码才能取，见 QuizFrameImage）。
    static func frameURL(lessonId: String, frame: Int) -> URL? {
        guard let base = SyncManager.shared.normalizedServerURL() else { return nil }
        return base
            .appendingPathComponent("quiz")
            .appendingPathComponent("\(quizKey(for: lessonId))-frame\(frame).jpg")
    }
}
