import SwiftUI
import WebKit

/// 内嵌百度网盘网页：打开某一周的文件夹，尽量自动点开当节课的视频，
/// 并在视频播完时通知 Swift（若播放器在 iframe 里够不着，
/// 就由“看完了”按钮接手，所以按钮永远保留）。
struct BaiduWebView: UIViewRepresentable {
    let url: URL
    let autoOpenFileName: String?
    var onVideoEnded: (() -> Void)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> WKWebView {
        let contentController = WKUserContentController()
        contentController.add(context.coordinator, name: "banmaVideoEnded")
        contentController.addUserScript(
            WKUserScript(source: Self.videoWatchJS, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
        )
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.userContentController = contentController
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        if context.coordinator.loadedURL == nil {
            context.coordinator.loadedURL = url
            webView.load(URLRequest(url: url))
        }
    }

    // MARK: - JS

    /// 给页面里所有 <video> 挂 ended 监听（包括后加载出来的）。
    static let videoWatchJS = """
    (function() {
      function watchVideos() {
        var videos = document.querySelectorAll('video');
        for (var i = 0; i < videos.length; i++) {
          var v = videos[i];
          if (v.dataset.banmaWatched) continue;
          v.dataset.banmaWatched = '1';
          v.addEventListener('ended', function() {
            window.webkit.messageHandlers.banmaVideoEnded.postMessage('ended');
          });
        }
      }
      if (document.body) {
        new MutationObserver(watchVideos).observe(document.body, { childList: true, subtree: true });
      }
      watchVideos();
    })();
    """

    /// 在文件列表里找到叫 name 的文件并点开（尽力而为，找不到就等用户自己点）。
    static func autoOpenJS(fileName: String) -> String {
        let escaped = fileName.replacingOccurrences(of: "'", with: "\\'")
        return """
        (function() {
          var name = '\(escaped)';
          var tries = 0;
          function attempt() {
            var els = document.querySelectorAll('span, div, a');
            for (var i = 0; i < els.length; i++) {
              var el = els[i];
              if (el.children.length === 0 && el.textContent.trim() === name) {
                var target = el;
                for (var d = 0; d < 6 && target; d++) {
                  if (target.tagName === 'A') break;
                  target = target.parentElement;
                }
                (target || el).click();
                return;
              }
            }
            if (++tries < 8) setTimeout(attempt, 1500);
          }
          attempt();
        })();
        """
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        let parent: BaiduWebView
        var loadedURL: URL?

        init(parent: BaiduWebView) {
            self.parent = parent
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            if let fileName = parent.autoOpenFileName {
                webView.evaluateJavaScript(BaiduWebView.autoOpenJS(fileName: fileName), completionHandler: nil)
            }
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            if message.name == "banmaVideoEnded" {
                DispatchQueue.main.async { [weak self] in
                    self?.parent.onVideoEnded?()
                }
            }
        }
    }
}
