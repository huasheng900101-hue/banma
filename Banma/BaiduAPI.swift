import Foundation
import WebKit

/// 百度网盘直链：用登录后的 cookie（BDUSS）调网盘网页接口，
/// 把文件解析成能直接播、直接看的地址，不再打开百度网页。
/// 接口做法来自开源项目 BaiduPCS-Go（pan.baidu.com/api/download + /api/list，
/// 签名来自网盘首页 yunData 的 sign1/sign3/timestamp，算法是 RC4 + Base64）。
enum BaiduAPI {

    enum BaiduError: Error, LocalizedError {
        case notLoggedIn
        case network(Error)
        case api(Int)
        case fileNotFound(String)
        case signFailed
        case badResponse

        var errorDescription: String? {
            switch self {
            case .notLoggedIn:
                return "还没登录百度网盘，先去“我的”里登录。"
            case .network:
                return "网络不太好，点重试再试一次。"
            case .api(let code):
                return "网盘那边打不开这个文件（错误 \(code)），请检查登录和文件夹路径。"
            case .fileNotFound(let path):
                return "网盘里没找到这个文件：\(path)"
            case .signFailed:
                return "网盘签名失败，点重试再试一次。"
            case .badResponse:
                return "网盘返回的数据看不懂，点重试再试一次。"
            }
        }
    }

    // MARK: - 登录态（登录用的 cookie 存在 app 自己的网页存储里）

    /// 读登录 cookie，拼成完整的 Cookie 请求头。
    /// 只发 BDUSS 不够：百度网页接口还要 STOKEN，缺了就报 errno -6（未登录）。
    /// 干脆把浏览器里所有 baidu.com 的 cookie 都带上，跟浏览器发的一样。
    /// 登录是在 app 内的百度网页里完成的，密码 app 碰不到。
    /// 返回的是整个 Cookie 头的值，调用处直接拿去当 Cookie 头用；
    /// 传给下面各函数的 `bduss` 参数也是这个完整请求头，不只是 BDUSS 本身。
    static func bduss(completion: @escaping (String?) -> Void) {
        WKWebsiteDataStore.default().httpCookieStore.getAllCookies { cookies in
            let baidu = cookies.filter { $0.domain.contains("baidu.com") }
            guard baidu.contains(where: { $0.name == "BDUSS" }) else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            let header = baidu.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
            DispatchQueue.main.async { completion(header) }
        }
    }

    /// 诊断：浏览器存里有哪些百度 cookie（显示在“我的”里，方便排查登录问题）。
    static func cookieDiagnostics(completion: @escaping (String) -> Void) {
        WKWebsiteDataStore.default().httpCookieStore.getAllCookies { cookies in
            let names = cookies.filter { $0.domain.contains("baidu.com") }.map(\.name)
            let bduss = names.contains("BDUSS") ? "BDUSS 有" : "BDUSS 无"
            let stoken = names.contains("STOKEN") ? "STOKEN 有" : "STOKEN 无"
            DispatchQueue.main.async { completion("\(bduss) · \(stoken) · 共 \(names.count) 个") }
        }
    }

    /// 退出登录：清掉百度相关的网页数据和缓存的签名。
    static func logout(completion: @escaping () -> Void) {
        cachedSign = nil
        let store = WKWebsiteDataStore.default()
        store.fetchDataRecords(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes()) { records in
            let baidu = records.filter { $0.displayName.contains("baidu") }
            store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), for: baidu) {
                DispatchQueue.main.async { completion() }
            }
        }
    }

    // MARK: - RC4（Sign2：key 是 sign3，data 是 sign1）

    static func rc4(key: [UInt8], data: [UInt8]) -> [UInt8] {
        var s = [UInt8](0...255)
        var j = 0
        for i in 0..<256 {
            j = (j + Int(s[i]) + Int(key[i % key.count])) % 256
            s.swapAt(i, j)
        }
        var i = 0
        j = 0
        var out = [UInt8]()
        out.reserveCapacity(data.count)
        for byte in data {
            i = (i + 1) % 256
            j = (j + Int(s[i])) % 256
            s.swapAt(i, j)
            let k = s[(Int(s[i]) + Int(s[j])) % 256]
            out.append(byte ^ k)
        }
        return out
    }

    // MARK: - 网盘首页（签名和用户名都在这里）

    private static func fetchHomeHTML(bduss: String, completion: @escaping (Result<String, BaiduError>) -> Void) {
        var request = URLRequest(url: URL(string: "https://pan.baidu.com/disk/home")!)
        request.setValue(bduss, forHTTPHeaderField: "Cookie")
        request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: request) { data, response, error in
            let done: (Result<String, BaiduError>) -> Void = { result in
                DispatchQueue.main.async { completion(result) }
            }
            if let error = error { done(.failure(.network(error))); return }
            if let url = response?.url, url.host?.contains("passport") == true {
                done(.failure(.notLoggedIn)); return
            }
            guard let data = data, let html = String(data: data, encoding: .utf8) else {
                done(.failure(.badResponse)); return
            }
            done(.success(html))
        }.resume()
    }

    // MARK: - 签名（1 小时有效，和 BaiduPCS-Go 一样缓存）

    private static var cachedSign: (sign: String, timestamp: String, expires: Date)?

    static func signature(bduss: String, completion: @escaping (Result<(sign: String, timestamp: String), BaiduError>) -> Void) {
        if let cached = cachedSign, cached.expires > Date() {
            completion(.success((cached.sign, cached.timestamp)))
            return
        }
        fetchHomeHTML(bduss: bduss) { result in
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let html):
                guard let regex = try? NSRegularExpression(pattern: "\"sign1\":\"(.*?)\"[\\s\\S]*\"sign3\":\"(.*?)\",\"timestamp\":(\\d*?),"),
                      let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
                      match.numberOfRanges == 4,
                      let r1 = Range(match.range(at: 1), in: html),
                      let r3 = Range(match.range(at: 2), in: html),
                      let rt = Range(match.range(at: 3), in: html) else {
                    completion(.failure(.signFailed))
                    return
                }
                let sign1 = String(html[r1])
                let sign3 = String(html[r3])
                let timestamp = String(html[rt])
                let bytes = rc4(key: Array(sign3.utf8), data: Array(sign1.utf8))
                let sign = Data(bytes).base64EncodedString()
                cachedSign = (sign, timestamp, Date().addingTimeInterval(3600))
                completion(.success((sign, timestamp)))
            }
        }
    }

    // MARK: - 文件列表

    struct FileEntry: Decodable {
        let fs_id: Int64
        let server_filename: String
        let isdir: Int
        var isDirectory: Bool { isdir == 1 }
    }

    private struct ListResponse: Decodable {
        let errno: Int
        let list: [FileEntry]?
    }

    /// 列某个文件夹。返回 errno 非 0 时按网盘错误处理。
    static func list(dir: String, bduss: String, completion: @escaping (Result<[FileEntry], BaiduError>) -> Void) {
        var components = URLComponents(string: "https://pan.baidu.com/api/list")!
        components.queryItems = [
            URLQueryItem(name: "dir", value: dir),
            URLQueryItem(name: "order", value: "name"),
            URLQueryItem(name: "desc", value: "0"),
            URLQueryItem(name: "clienttype", value: "0"),
            URLQueryItem(name: "num", value: "100"),
            URLQueryItem(name: "page", value: "1"),
        ]
        var request = URLRequest(url: components.url!)
        request.setValue(bduss, forHTTPHeaderField: "Cookie")
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: request) { data, _, error in
            let done: (Result<[FileEntry], BaiduError>) -> Void = { result in
                DispatchQueue.main.async { completion(result) }
            }
            if let error = error { done(.failure(.network(error))); return }
            guard let data = data,
                  let response = try? JSONDecoder().decode(ListResponse.self, from: data) else {
                done(.failure(.badResponse)); return
            }
            guard response.errno == 0 else { done(.failure(.api(response.errno))); return }
            done(.success(response.list ?? []))
        }.resume()
    }

    // MARK: - 直链

    private struct DlinkEntry: Decodable {
        let dlink: String
        let fsId: Int64

        enum CodingKeys: String, CodingKey { case dlink, fs_id }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            dlink = try container.decode(String.self, forKey: .dlink)
            if let value = try? container.decode(Int64.self, forKey: .fs_id) {
                fsId = value
            } else if let text = try? container.decode(String.self, forKey: .fs_id),
                      let value = Int64(text) {
                fsId = value
            } else {
                throw DecodingError.dataCorruptedError(forKey: .fs_id, in: container, debugDescription: "fs_id 不是数字")
            }
        }
    }

    private struct DlinkResponse: Decodable {
        let errno: Int
        let dlink: [DlinkEntry]?
    }

    /// 一批 fs_id 一次拿直链。直链本身带签名，直接就能用。
    static func dlinks(fsIds: [Int64], bduss: String, completion: @escaping (Result<[Int64: URL], BaiduError>) -> Void) {
        signature(bduss: bduss) { result in
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let sig):
                var request = URLRequest(url: URL(string: "https://pan.baidu.com/api/download")!)
                request.httpMethod = "POST"
                request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
                request.setValue(bduss, forHTTPHeaderField: "Cookie")
                let fidlist = "[" + fsIds.map(String.init).joined(separator: ",") + "]"
                var body = URLComponents()
                body.queryItems = [
                    URLQueryItem(name: "sign", value: sig.sign),
                    URLQueryItem(name: "timestamp", value: sig.timestamp),
                    URLQueryItem(name: "fidlist", value: fidlist),
                ]
                request.httpBody = body.percentEncodedQuery?.data(using: .utf8)
                URLSession.shared.dataTask(with: request) { data, _, error in
                    let done: (Result<[Int64: URL], BaiduError>) -> Void = { result in
                        DispatchQueue.main.async { completion(result) }
                    }
                    if let error = error { done(.failure(.network(error))); return }
                    guard let data = data,
                          let response = try? JSONDecoder().decode(DlinkResponse.self, from: data) else {
                        done(.failure(.badResponse)); return
                    }
                    guard response.errno == 0 else { done(.failure(.api(response.errno))); return }
                    var map = [Int64: URL]()
                    for entry in response.dlink ?? [] {
                        // 直链有时是 http，统一改成 https，手机才能直接播
                        if var components = URLComponents(string: entry.dlink) {
                            components.scheme = "https"
                            if let url = components.url { map[entry.fsId] = url }
                        }
                    }
                    done(.success(map))
                }.resume()
            }
        }
    }

    // MARK: - 解析：文件夹里找文件 / 找全部图片

    /// 在文件夹里找一个文件（按文件名判断），返回它的直链。
    static func resolveFile(folder: String, match: @escaping (String) -> Bool, bduss: String, completion: @escaping (Result<URL, BaiduError>) -> Void) {
        list(dir: folder, bduss: bduss) { result in
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let entries):
                guard let entry = entries.first(where: { !$0.isDirectory && match($0.server_filename) }) else {
                    completion(.failure(.fileNotFound(folder))); return
                }
                dlinks(fsIds: [entry.fs_id], bduss: bduss) { result in
                    switch result {
                    case .failure(let error):
                        completion(.failure(error))
                    case .success(let map):
                        if let url = map[entry.fs_id] { completion(.success(url)) }
                        else { completion(.failure(.badResponse)) }
                    }
                }
            }
        }
    }

    // MARK: - 动态找文件夹（网盘里的名字经常带【完结】之类的前后缀，硬写名字不可靠）
    // 做法：列出父文件夹，按内容找子文件夹，而不是拼一个写死的名字。

    /// 在父文件夹里找一个子文件夹（按名字判断），返回完整路径。
    static func resolveChildFolder(parent: String, match: @escaping (String) -> Bool, bduss: String, completion: @escaping (Result<String, BaiduError>) -> Void) {
        list(dir: parent, bduss: bduss) { result in
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let entries):
                if let entry = entries.first(where: { $0.isDirectory && match($0.server_filename) }) {
                    completion(.success(parent + "/" + entry.server_filename))
                } else {
                    completion(.failure(.fileNotFound(parent)))
                }
            }
        }
    }

    /// 名字里“第”后面跟的第一个数字（“第01周”→1，“第1单元”→1）。
    static func numberAfterDi(_ name: String) -> Int? {
        guard let idx = name.firstIndex(of: "第") else { return nil }
        let digits = name[name.index(after: idx)...].prefix(while: { $0.isNumber })
        return Int(digits)
    }

    /// 从名字里提取“第N周”的 N（支持“第01周”“第1周”）。
    static func weekNumber(in name: String) -> Int? {
        guard name.contains("周"), let start = name.range(of: "第")?.upperBound,
              let end = name.range(of: "周", options: .backwards)?.lowerBound, start < end else { return nil }
        return Int(name[start..<end].filter(\.isNumber))
    }

    /// 从名字里提取“第U单元-第W周”的 (U, W)。
    static func unitWeek(in name: String) -> (unit: Int, week: Int)? {
        let parts = name.split(separator: "-")
        guard parts.count == 2,
              let unit = numberAfterDi(String(parts[0])),
              let week = numberAfterDi(String(parts[1])),
              parts[1].contains("周") else { return nil }
        return (unit, week)
    }

    /// 找某一周的文件夹：级别文件夹 →（合并命名 / 直接是周 / 单元里找周）。
    static func resolveLessonFolder(root: String, subject: Subject, level: Int, week: Int, bduss: String, completion: @escaping (Result<String, BaiduError>) -> Void) {
        let subjectPath = root + "/" + Catalog.subjectFolder(subject)
        resolveChildFolder(parent: subjectPath, match: { $0.contains("S\(level)") }, bduss: bduss) { result in
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let levelPath):
                list(dir: levelPath, bduss: bduss) { result in
                    switch result {
                    case .failure(let error):
                        completion(.failure(error))
                    case .success(let entries):
                        let dirs = entries.filter(\.isDirectory)
                        let unit = (week - 1) / 4 + 1
                        let weekInUnit = (week - 1) % 4 + 1
                        if let entry = dirs.first(where: { folder in
                            guard let uw = unitWeek(in: folder.server_filename) else { return false }
                            return uw.unit == unit && uw.week == weekInUnit
                        }) {
                            completion(.success(levelPath + "/" + entry.server_filename)); return
                        }
                        if let entry = dirs.first(where: { !$0.server_filename.contains("单元") && weekNumber(in: $0.server_filename) == week }) {
                            completion(.success(levelPath + "/" + entry.server_filename)); return
                        }
                        if let unitEntry = dirs.first(where: { $0.server_filename.contains("单元") && !$0.server_filename.contains("-") && numberAfterDi($0.server_filename) == unit }) {
                            let unitPath = levelPath + "/" + unitEntry.server_filename
                            list(dir: unitPath, bduss: bduss) { result in
                                switch result {
                                case .failure(let error):
                                    completion(.failure(error))
                                case .success(let sub):
                                    if let entry = sub.first(where: { $0.isDirectory && weekNumber(in: $0.server_filename) == weekInUnit }) {
                                        completion(.success(unitPath + "/" + entry.server_filename))
                                    } else {
                                        completion(.failure(.fileNotFound(unitPath)))
                                    }
                                }
                            }
                            return
                        }
                        completion(.failure(.fileNotFound(levelPath)))
                    }
                }
            }
        }
    }

    /// 找百科某主题的文件夹：根目录找含“斑马百科”的，再找含主题名的。
    static func resolveEncyclopediaTopicFolder(root: String, topic: String, bduss: String, completion: @escaping (Result<String, BaiduError>) -> Void) {
        resolveChildFolder(parent: root, match: { $0.contains("斑马百科") }, bduss: bduss) { result in
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let baikePath):
                let needle = topic == "mini百科" ? "mini" : topic
                resolveChildFolder(parent: baikePath, match: { $0.contains(needle) }, bduss: bduss, completion: completion)
            }
        }
    }

    /// 找单词卡某年龄组的文件夹：英语文件夹找含“单词卡”的，再找含年龄段的。
    static func resolveWordCardFolder(root: String, ageGroup: String, bduss: String, completion: @escaping (Result<String, BaiduError>) -> Void) {
        let range = ageGroup.split(separator: "岁").first.map(String.init) ?? ageGroup
        resolveChildFolder(parent: root + "/" + Catalog.subjectFolder(.english), match: { $0.contains("单词卡") }, bduss: bduss) { result in
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let cardsPath):
                resolveChildFolder(parent: cardsPath, match: { $0.contains(range) }, bduss: bduss, completion: completion)
            }
        }
    }

    /// 找思维 S1 的级别文件夹。
    static func resolveThinkingS1Folder(root: String, bduss: String, completion: @escaping (Result<String, BaiduError>) -> Void) {
        resolveChildFolder(parent: root + "/" + Catalog.subjectFolder(.thinking), match: { $0.contains("S1") }, bduss: bduss, completion: completion)
    }

    /// 找思维 S1 的配套 PDF：先在单元文件夹里找 .pdf，没有再去 S1 根目录找。
    static func resolveThinkingPDF(root: String, kind: ThinkingPDFKind, bduss: String, completion: @escaping (Result<URL, BaiduError>) -> Void) {
        resolveThinkingS1Folder(root: root, bduss: bduss) { result in
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let s1Path):
                switch kind {
                case .unit(let unit):
                    let fileName = "第\(unit)单元.pdf"
                    resolveChildFolder(parent: s1Path, match: { $0.contains("单元") && !$0.contains("-") && numberAfterDi($0) == unit }, bduss: bduss) { result in
                        switch result {
                        case .failure:
                            resolveFile(folder: s1Path, match: { $0 == fileName }, bduss: bduss, completion: completion)
                        case .success(let unitPath):
                            resolveFile(folder: unitPath, match: { $0 == fileName }, bduss: bduss) { result in
                                switch result {
                                case .success(let url):
                                    completion(.success(url))
                                case .failure:
                                    resolveFile(folder: s1Path, match: { $0 == fileName }, bduss: bduss, completion: completion)
                                }
                            }
                        }
                    }
                case .month(let month):
                    resolveFile(folder: s1Path, match: { $0 == "S1第\(month)月.pdf" }, bduss: bduss, completion: completion)
                }
            }
        }
    }

    private static func isImageFile(_ name: String) -> Bool {
        let lower = name.lowercased()
        return lower.hasSuffix(".png") || lower.hasSuffix(".jpg") || lower.hasSuffix(".jpeg")
    }

    /// 文件夹里的全部图片（下一级子文件夹里也找），按文件名排好返回直链。
    static func resolveImages(folder: String, bduss: String, completion: @escaping (Result<[URL], BaiduError>) -> Void) {
        list(dir: folder, bduss: bduss) { result in
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let entries):
                var images = entries.filter { !$0.isDirectory && isImageFile($0.server_filename) }
                let subdirs = entries.filter { $0.isDirectory }
                guard !subdirs.isEmpty else {
                    resolveDlinks(for: images, bduss: bduss, completion: completion)
                    return
                }
                let group = DispatchGroup()
                var firstError: BaiduError?
                for dir in subdirs {
                    group.enter()
                    list(dir: folder + "/" + dir.server_filename, bduss: bduss) { result in
                        switch result {
                        case .success(let sub):
                            images += sub.filter { !$0.isDirectory && isImageFile($0.server_filename) }
                        case .failure(let error):
                            if firstError == nil { firstError = error }
                        }
                        group.leave()
                    }
                }
                group.notify(queue: .main) {
                    if images.isEmpty, let error = firstError {
                        completion(.failure(error)); return
                    }
                    resolveDlinks(for: images, bduss: bduss, completion: completion)
                }
            }
        }
    }

    private static func resolveDlinks(for entries: [FileEntry], bduss: String, completion: @escaping (Result<[URL], BaiduError>) -> Void) {
        let sorted = entries.sorted { $0.server_filename < $1.server_filename }
        guard !sorted.isEmpty else { completion(.failure(.fileNotFound("这个文件夹里没有图片"))); return }
        dlinks(fsIds: sorted.map(\.fs_id), bduss: bduss) { result in
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let map):
                completion(.success(sorted.compactMap { map[$0.fs_id] }))
            }
        }
    }

    // MARK: - 用户名（登录状态显示用）

    struct UserInfo: Decodable {
        let errno: Int?
        let baidu_name: String?
        let netdisk_name: String?
        var displayName: String? { netdisk_name ?? baidu_name }
    }

    static func userInfo(bduss: String, completion: @escaping (Result<UserInfo, BaiduError>) -> Void) {
        var components = URLComponents(string: "https://pan.baidu.com/rest/2.0/xpan/nas")!
        components.queryItems = [URLQueryItem(name: "method", value: "uinfo")]
        var request = URLRequest(url: components.url!)
        request.setValue(bduss, forHTTPHeaderField: "Cookie")
        URLSession.shared.dataTask(with: request) { data, _, error in
            let done: (Result<UserInfo, BaiduError>) -> Void = { result in
                DispatchQueue.main.async { completion(result) }
            }
            if let error = error { done(.failure(.network(error))); return }
            guard let data = data,
                  let info = try? JSONDecoder().decode(UserInfo.self, from: data),
                  info.errno == 0 || info.errno == nil else {
                done(.failure(.badResponse)); return
            }
            done(.success(info))
        }.resume()
    }

    /// 检查登录状态并返回用户名；没登录返回 nil（不是错误）。
    static func refreshLogin(completion: @escaping (String?) -> Void) {
        bduss { cookie in
            guard let bduss = cookie else { completion(nil); return }
            userInfo(bduss: bduss) { result in
                switch result {
                case .success(let info):
                    if let name = info.displayName { completion(name); return }
                    fetchUsernameFromHome(bduss: bduss, completion: completion)
                case .failure:
                    fetchUsernameFromHome(bduss: bduss, completion: completion)
                }
            }
        }
    }

    private static func fetchUsernameFromHome(bduss: String, completion: @escaping (String?) -> Void) {
        fetchHomeHTML(bduss: bduss) { result in
            switch result {
            case .failure:
                completion(nil)
            case .success(let html):
                guard let regex = try? NSRegularExpression(pattern: "\"username\":\"(.*?)\""),
                      let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
                      let range = Range(match.range(at: 1), in: html) else {
                    completion(nil); return
                }
                completion(String(html[range]))
            }
        }
    }
}
