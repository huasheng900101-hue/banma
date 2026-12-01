import Foundation
import Security

/// 百度网盘：用官方开放平台的 OAuth 关联登录（access_token），
/// 调官方 xpan 接口拿文件列表和直链，不再用浏览器 cookie。
/// 关联一次后，refresh_token 会自动续期，基本不会掉登录。
/// 用法：先去百度网盘开放平台（pan.baidu.com/union）建一个应用，
/// 把 AppKey 和 SecretKey 填进“我的”里，再点“关联百度网盘”。
enum BaiduAPI {

    enum BaiduError: Error, LocalizedError {
        case notLoggedIn
        case network(Error)
        case api(Int)
        case fileNotFound(String)
        case badResponse

        var errorDescription: String? {
            switch self {
            case .notLoggedIn:
                return "还没关联百度网盘，先去“我的”里关联。"
            case .network(let error):
                return "网络不太好，点重试再试一次。（\(error.localizedDescription)）"
            case .api(let code):
                return "网盘那边打不开这个文件（错误 \(code)），请检查关联和文件夹路径。"
            case .fileNotFound(let path):
                return "网盘里没找到这个文件：\(path)"
            case .badResponse:
                return "网盘返回的数据看不懂，点重试再试一次。"
            }
        }
    }

    // MARK: - 钥匙串（存登录凭证，App 被删了才会丢）

    private enum Keychain {
        static let service = "com.dream.banma"

        static func save(_ value: String, key: String) {
            let data = Data(value.utf8)
            let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                        kSecAttrService as String: service,
                                        kSecAttrAccount as String: key]
            SecItemDelete(query as CFDictionary)
            var add = query
            add[kSecValueData as String] = data
            SecItemAdd(add as CFDictionary, nil)
        }

        static func read(key: String) -> String? {
            let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                        kSecAttrService as String: service,
                                        kSecAttrAccount as String: key,
                                        kSecReturnData as String: true,
                                        kSecMatchLimit as String: kSecMatchLimitOne]
            var result: AnyObject?
            guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
                  let data = result as? Data else { return nil }
            return String(data: data, encoding: .utf8)
        }

        static func delete(key: String) {
            let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                        kSecAttrService as String: service,
                                        kSecAttrAccount as String: key]
            SecItemDelete(query as CFDictionary)
        }
    }

    // MARK: - 关联登录（OAuth 2.0，百度网盘开放平台）

    /// 开放平台应用的 AppKey（存在手机本地设置里）。
    static var appKey: String {
        get { UserDefaults.standard.string(forKey: "banma.baiduAppKey") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "banma.baiduAppKey") }
    }

    /// 开放平台应用的 SecretKey（存在手机本地设置里）。
    static var appSecret: String {
        get { UserDefaults.standard.string(forKey: "banma.baiduSecret") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "banma.baiduSecret") }
    }

    /// 百度授权页（oob 模式：用户在页面上看到授权码，复制回来粘贴）。
    static func authorizeURL(appKey: String) -> URL? {
        var components = URLComponents(string: "https://openapi.baidu.com/oauth/2.0/authorize")!
        components.queryItems = [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: appKey),
            URLQueryItem(name: "redirect_uri", value: "oob"),
            URLQueryItem(name: "scope", value: "basic,netdisk"),
        ]
        return components.url
    }

    private struct TokenResponse: Decodable {
        let access_token: String?
        let expires_in: Int?
        let refresh_token: String?
    }

    private static let accessTokenKey = "banma.accessToken"
    private static let refreshTokenKey = "banma.refreshToken"
    private static let tokenExpiryKey = "banma.tokenExpiry"

    private static func saveTokens(_ response: TokenResponse) {
        if let access = response.access_token { Keychain.save(access, key: accessTokenKey) }
        if let refresh = response.refresh_token { Keychain.save(refresh, key: refreshTokenKey) }
        if let expires = response.expires_in {
            Keychain.save(String(Date().addingTimeInterval(TimeInterval(expires)).timeIntervalSince1970), key: tokenExpiryKey)
        }
    }

    /// 拿授权码换 access_token + refresh_token。成功返回 true。
    static func exchangeCode(_ code: String, completion: @escaping (Bool) -> Void) {
        var components = URLComponents()
        components.queryItems = [
            URLQueryItem(name: "grant_type", value: "authorization_code"),
            URLQueryItem(name: "code", value: code),
            URLQueryItem(name: "client_id", value: appKey),
            URLQueryItem(name: "client_secret", value: appSecret),
            URLQueryItem(name: "redirect_uri", value: "oob"),
        ]
        var request = URLRequest(url: URL(string: "https://openapi.baidu.com/oauth/2.0/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = components.percentEncodedQuery?.data(using: .utf8)
        dataTask(request: request) { data, _, error in
            let done: (Bool) -> Void = { ok in DispatchQueue.main.async { completion(ok) } }
            guard error == nil, let data = data,
                  let response = try? JSONDecoder().decode(TokenResponse.self, from: data),
                  let access = response.access_token, !access.isEmpty else {
                done(false); return
            }
            saveTokens(response)
            done(true)
        }
    }

    /// 用 refresh_token 换新的 access_token。成功返回新 token，失败返回 nil。
    private static func refreshAccessToken(completion: @escaping (String?) -> Void) {
        guard let refresh = Keychain.read(key: refreshTokenKey), !refresh.isEmpty else {
            DispatchQueue.main.async { completion(nil) }; return
        }
        var components = URLComponents()
        components.queryItems = [
            URLQueryItem(name: "grant_type", value: "refresh_token"),
            URLQueryItem(name: "refresh_token", value: refresh),
            URLQueryItem(name: "client_id", value: appKey),
            URLQueryItem(name: "client_secret", value: appSecret),
        ]
        var request = URLRequest(url: URL(string: "https://openapi.baidu.com/oauth/2.0/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = components.percentEncodedQuery?.data(using: .utf8)
        dataTask(request: request) { data, _, error in
            let done: (String?) -> Void = { token in DispatchQueue.main.async { completion(token) } }
            guard error == nil, let data = data,
                  let response = try? JSONDecoder().decode(TokenResponse.self, from: data),
                  let access = response.access_token, !access.isEmpty else {
                done(nil); return
            }
            saveTokens(response)
            done(access)
        }
    }

    /// 拿一个能用的 access_token：没过期直接用，快过期或过期了就自动续期。
    /// 没关联过返回 nil。
    static func validAccessToken(completion: @escaping (String?) -> Void) {
        if let access = Keychain.read(key: accessTokenKey), !access.isEmpty,
           let expiryText = Keychain.read(key: tokenExpiryKey),
           let expiry = TimeInterval(expiryText),
           Date(timeIntervalSince1970: expiry) > Date().addingTimeInterval(86400) {
            DispatchQueue.main.async { completion(access) }
            return
        }
        refreshAccessToken(completion: completion)
    }

    /// 取消关联：清掉存的凭证。
    static func logout(completion: @escaping () -> Void) {
        Keychain.delete(key: accessTokenKey)
        Keychain.delete(key: refreshTokenKey)
        Keychain.delete(key: tokenExpiryKey)
        DispatchQueue.main.async { completion() }
    }

    // MARK: - 带重试的请求（百度在美国连过去本来就不稳，抖一下就断）

    /// 超时放宽一点的请求会话。
    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 120
        return URLSession(configuration: config)
    }()

    /// 发请求，网络层出错时自动再试（最多 2 次，隔 1 秒）。只重试网络失败，
    /// 服务器返回的错误不重试。
    private static func dataTask(request: URLRequest, retries: Int = 2, completion: @escaping (Data?, URLResponse?, Error?) -> Void) {
        session.dataTask(with: request) { data, response, error in
            if error != nil, retries > 0 {
                DispatchQueue.global().asyncAfter(deadline: .now() + 1) {
                    dataTask(request: request, retries: retries - 1, completion: completion)
                }
                return
            }
            completion(data, response, error)
        }.resume()
    }

    // MARK: - 文件列表（官方 xpan 接口）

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
    static func list(dir: String, token: String, completion: @escaping (Result<[FileEntry], BaiduError>) -> Void) {
        var components = URLComponents(string: "https://pan.baidu.com/rest/2.0/xpan/file")!
        components.queryItems = [
            URLQueryItem(name: "method", value: "list"),
            URLQueryItem(name: "dir", value: dir),
            URLQueryItem(name: "order", value: "name"),
            URLQueryItem(name: "desc", value: "0"),
            URLQueryItem(name: "limit", value: "1000"),
            URLQueryItem(name: "access_token", value: token),
        ]
        let request = URLRequest(url: components.url!)
        dataTask(request: request) { data, _, error in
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
        }
    }

    // MARK: - 直链（官方 filemetas 接口）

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

    private struct FilemetasResponse: Decodable {
        let errno: Int
        let list: [DlinkEntry]?
    }

    /// 一批 fs_id 一次拿直链。直链后面拼上 access_token 才能播、才能看。
    static func dlinks(fsIds: [Int64], token: String, completion: @escaping (Result<[Int64: URL], BaiduError>) -> Void) {
        var components = URLComponents(string: "https://pan.baidu.com/rest/2.0/xpan/multimedia")!
        let fidlist = "[" + fsIds.map(String.init).joined(separator: ",") + "]"
        components.queryItems = [
            URLQueryItem(name: "method", value: "filemetas"),
            URLQueryItem(name: "fsids", value: fidlist),
            URLQueryItem(name: "dlink", value: "1"),
            URLQueryItem(name: "access_token", value: token),
        ]
        let request = URLRequest(url: components.url!)
        dataTask(request: request) { data, _, error in
            let done: (Result<[Int64: URL], BaiduError>) -> Void = { result in
                DispatchQueue.main.async { completion(result) }
            }
            if let error = error { done(.failure(.network(error))); return }
            guard let data = data,
                  let response = try? JSONDecoder().decode(FilemetasResponse.self, from: data) else {
                done(.failure(.badResponse)); return
            }
            guard response.errno == 0 else { done(.failure(.api(response.errno))); return }
            var map = [Int64: URL]()
            for entry in response.list ?? [] {
                // 直链本身带签名，不能用 URLComponents 解析再拼回去——
                // 解析时会把签名里的 %2F 这类转义改写掉，签名就失效了，播出来就是黑屏。
                // 所以直接拼字符串，原样保留链接，只改协议头、再拼上 access_token。
                var link = entry.dlink
                if link.hasPrefix("http://") {
                    link = "https://" + link.dropFirst("http://".count)
                }
                link += (link.contains("?") ? "&" : "?") + "access_token=" + token
                if let url = URL(string: link) { map[entry.fsId] = url }
            }
            done(.success(map))
        }
    }

    // MARK: - 解析：文件夹里找文件 / 找全部图片

    /// 在文件夹里找一个文件（按文件名判断），返回它的直链。
    static func resolveFile(folder: String, match: @escaping (String) -> Bool, token: String, completion: @escaping (Result<URL, BaiduError>) -> Void) {
        list(dir: folder, token: token) { result in
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let entries):
                guard let entry = entries.first(where: { !$0.isDirectory && match($0.server_filename) }) else {
                    completion(.failure(.fileNotFound(folder))); return
                }
                dlinks(fsIds: [entry.fs_id], token: token) { result in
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
    static func resolveChildFolder(parent: String, match: @escaping (String) -> Bool, token: String, completion: @escaping (Result<String, BaiduError>) -> Void) {
        list(dir: parent, token: token) { result in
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
    static func resolveLessonFolder(root: String, subject: Subject, level: Int, week: Int, token: String, completion: @escaping (Result<String, BaiduError>) -> Void) {
        let subjectPath = root + "/" + Catalog.subjectFolder(subject)
        resolveChildFolder(parent: subjectPath, match: { $0.contains("S\(level)") }, token: token) { result in
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let levelPath):
                list(dir: levelPath, token: token) { result in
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
                            list(dir: unitPath, token: token) { result in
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
    static func resolveEncyclopediaTopicFolder(root: String, topic: String, token: String, completion: @escaping (Result<String, BaiduError>) -> Void) {
        resolveChildFolder(parent: root, match: { $0.contains("斑马百科") }, token: token) { result in
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let baikePath):
                let needle = topic == "mini百科" ? "mini" : topic
                resolveChildFolder(parent: baikePath, match: { $0.contains(needle) }, token: token, completion: completion)
            }
        }
    }

    /// 找单词卡某年龄组的文件夹：英语文件夹找含“单词卡”的，再找含年龄段的。
    static func resolveWordCardFolder(root: String, ageGroup: String, token: String, completion: @escaping (Result<String, BaiduError>) -> Void) {
        let range = ageGroup.split(separator: "岁").first.map(String.init) ?? ageGroup
        resolveChildFolder(parent: root + "/" + Catalog.subjectFolder(.english), match: { $0.contains("单词卡") }, token: token) { result in
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let cardsPath):
                resolveChildFolder(parent: cardsPath, match: { $0.contains(range) }, token: token, completion: completion)
            }
        }
    }

    /// 找思维 S1 的级别文件夹。
    static func resolveThinkingS1Folder(root: String, token: String, completion: @escaping (Result<String, BaiduError>) -> Void) {
        resolveChildFolder(parent: root + "/" + Catalog.subjectFolder(.thinking), match: { $0.contains("S1") }, token: token, completion: completion)
    }

    /// 找思维 S1 的配套 PDF：先在单元文件夹里找 .pdf，没有再去 S1 根目录找。
    static func resolveThinkingPDF(root: String, kind: ThinkingPDFKind, token: String, completion: @escaping (Result<URL, BaiduError>) -> Void) {
        resolveThinkingS1Folder(root: root, token: token) { result in
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let s1Path):
                switch kind {
                case .unit(let unit):
                    let fileName = "第\(unit)单元.pdf"
                    resolveChildFolder(parent: s1Path, match: { $0.contains("单元") && !$0.contains("-") && numberAfterDi($0) == unit }, token: token) { result in
                        switch result {
                        case .failure:
                            resolveFile(folder: s1Path, match: { $0 == fileName }, token: token, completion: completion)
                        case .success(let unitPath):
                            resolveFile(folder: unitPath, match: { $0 == fileName }, token: token) { result in
                                switch result {
                                case .success(let url):
                                    completion(.success(url))
                                case .failure:
                                    resolveFile(folder: s1Path, match: { $0 == fileName }, token: token, completion: completion)
                                }
                            }
                        }
                    }
                case .month(let month):
                    resolveFile(folder: s1Path, match: { $0 == "S1第\(month)月.pdf" }, token: token, completion: completion)
                }
            }
        }
    }

    private static func isImageFile(_ name: String) -> Bool {
        let lower = name.lowercased()
        return lower.hasSuffix(".png") || lower.hasSuffix(".jpg") || lower.hasSuffix(".jpeg")
    }

    /// 文件夹里的全部图片（下一级子文件夹里也找），按文件名排好返回直链。
    static func resolveImages(folder: String, token: String, completion: @escaping (Result<[URL], BaiduError>) -> Void) {
        list(dir: folder, token: token) { result in
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let entries):
                var images = entries.filter { !$0.isDirectory && isImageFile($0.server_filename) }
                let subdirs = entries.filter { $0.isDirectory }
                guard !subdirs.isEmpty else {
                    resolveDlinks(for: images, token: token, completion: completion)
                    return
                }
                let group = DispatchGroup()
                var firstError: BaiduError?
                for dir in subdirs {
                    group.enter()
                    list(dir: folder + "/" + dir.server_filename, token: token) { result in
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
                    resolveDlinks(for: images, token: token, completion: completion)
                }
            }
        }
    }

    private static func resolveDlinks(for entries: [FileEntry], token: String, completion: @escaping (Result<[URL], BaiduError>) -> Void) {
        let sorted = entries.sorted { $0.server_filename < $1.server_filename }
        guard !sorted.isEmpty else { completion(.failure(.fileNotFound("这个文件夹里没有图片"))); return }
        dlinks(fsIds: sorted.map(\.fs_id), token: token) { result in
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let map):
                completion(.success(sorted.compactMap { map[$0.fs_id] }))
            }
        }
    }

    // MARK: - 用户名（关联状态显示用）

    struct UserInfo: Decodable {
        let errno: Int?
        let baidu_name: String?
        let netdisk_name: String?
        var displayName: String? { netdisk_name ?? baidu_name }
    }

    static func userInfo(token: String, completion: @escaping (Result<UserInfo, BaiduError>) -> Void) {
        var components = URLComponents(string: "https://pan.baidu.com/rest/2.0/xpan/nas")!
        components.queryItems = [
            URLQueryItem(name: "method", value: "uinfo"),
            URLQueryItem(name: "access_token", value: token),
        ]
        let request = URLRequest(url: components.url!)
        dataTask(request: request) { data, _, error in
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
        }
    }

    /// 检查关联状态并返回用户名；没关联返回 nil（不是错误）。
    static func refreshLogin(completion: @escaping (String?) -> Void) {
        validAccessToken { token in
            guard let token = token else { completion(nil); return }
            userInfo(token: token) { result in
                switch result {
                case .success(let info):
                    completion(info.displayName)
                case .failure:
                    completion(nil)
                }
            }
        }
    }
}
