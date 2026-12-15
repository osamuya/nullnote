import CoreGraphics
import Foundation
import WebKit
#if canImport(AppKit)
import AppKit
#else
import UIKit
#endif

/// 数式を SVG にする（#031。仕様は docs/14-math.md）。
///
/// 見えない WebView を1枚だけ持ち、同梱の MathJax に1つずつ描かせる。
/// mermaid と違い、数式ごとに WebView を置かない。数式は1つの文書に数が多くなりやすく、
/// WebView は1枚で数十 MB を使う（D-65 の実測で、8枚で 1.3GB）。
///
/// 描いた結果は覚えておき、同じ数式は描き直さない。打ち直したところだけが描かれる。
@MainActor
final class MathRenderer: NSObject, WKNavigationDelegate {

    static let shared = MathRenderer()

    /// 描いた結果。
    enum Outcome: Equatable, Sendable {
        case drawn(MathSVG)
        /// 書き間違い。理由は MathJax の文のまま（例: `Missing close brace`）。
        case failed(String)
    }

    private var webView: WKWebView?
    /// 器を読み終えたか。`nil` は読んでいる途中。
    private var loaded: Bool?
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var cache: [String: Outcome] = [:]
    private var running: [String: Task<Outcome, Never>] = [:]
    private var images: [String: PlatformImage] = [:]

    /// 覚えておく数。超えたら全部忘れる（打ち直しの途中の数式がたまるため）。
    private static let cacheLimit = 1000

    static var hostURL: URL? {
        Bundle.module.url(forResource: "Math/host", withExtension: "html")
    }

    /// 覚えている結果。描いていなければ `nil`。
    func cached(_ tex: String) -> Outcome? { cache[tex] }

    /// 数式を1つ描く。
    func render(_ tex: String) async -> Outcome {
        if let outcome = cache[tex] { return outcome }
        if let task = running[tex] { return await task.value }
        let task = Task { await draw(tex) }
        running[tex] = task
        let outcome = await task.value
        running[tex] = nil
        if cache.count >= Self.cacheLimit {
            cache.removeAll()
            images.removeAll()
        }
        cache[tex] = outcome
        return outcome
    }

    /// 描いた数式の絵。色は型紙（`template`）なので、置く側で付ける。
    ///
    /// SVG を読めない OS では `nil`（書いたとおりの文字で見せる）。
    func image(of tex: String) -> PlatformImage? {
        if let image = images[tex] { return image }
        guard case .drawn(let math)? = cache[tex] else { return nil }
        let data = Data(math.svg.utf8)
        #if canImport(AppKit)
        guard let image = NSImage(data: data) else { return nil }
        // 大きめに持たせておく。縮めて置くので、どの大きさでも粗くならない。
        image.size = CGSize(width: math.width * 100, height: math.height * 100)
        image.isTemplate = true
        #else
        guard let image = UIImage(data: data)?.withRenderingMode(.alwaysTemplate) else { return nil }
        #endif
        images[tex] = image
        return image
    }

    private func draw(_ tex: String) async -> Outcome {
        await load()
        guard loaded == true, let webView else {
            return .failed(String(localized: "数式を描く部品を読み込めませんでした", bundle: .module))
        }
        do {
            let result = try await webView.callAsyncJavaScript(
                "return await renderMath(tex);",
                arguments: ["tex": tex],
                contentWorld: .page
            ) as? [String: Any]
            if result?["ok"] as? Bool == true, let svg = result?["svg"] as? String, let math = MathSVG(svg) {
                return .drawn(math)
            }
            let reason = result?["error"] as? String ?? "?"
            Trace.log("数式: 描けない \(reason)")
            return .failed(reason)
        } catch {
            Trace.log("数式: 描けない \(error)")
            return .failed(error.localizedDescription)
        }
    }

    // MARK: 器

    private func load() async {
        if loaded != nil { return }
        if webView == nil {
            guard let host = Self.hostURL else {
                Trace.log("数式: host.html が Bundle.module に無い")
                loaded = false
                return
            }
            let configuration = WKWebViewConfiguration()
            configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
            let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 800, height: 600), configuration: configuration)
            view.navigationDelegate = self
            webView = view
            view.loadFileURL(host, allowingReadAccessTo: host.deletingLastPathComponent())
        }
        await withCheckedContinuation { waiting.append($0) }
    }

    private func finishLoading(_ success: Bool) {
        loaded = success
        let continuations = waiting
        waiting = []
        continuations.forEach { $0.resume() }
    }

    nonisolated func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
    ) {
        MainActor.assumeIsolated {
            // 器そのもの（同梱したファイル）だけを通す。
            decisionHandler(navigationAction.request.url?.isFileURL == true ? .allow : .cancel)
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        MainActor.assumeIsolated { finishLoading(true) }
    }

    nonisolated func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        MainActor.assumeIsolated {
            Trace.log("数式: 器を読めない \(error)")
            finishLoading(false)
        }
    }

    nonisolated func webView(
        _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error
    ) {
        MainActor.assumeIsolated {
            Trace.log("数式: 器を読めない \(error)")
            finishLoading(false)
        }
    }

    /// 中身が落ちたら、次に描くときに読み直す。
    nonisolated func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        MainActor.assumeIsolated {
            Trace.log("数式: 器が落ちた")
            self.webView = nil
            loaded = nil
        }
    }
}

/// MathJax が描いた数式の SVG。
struct MathSVG: Equatable, Sendable {
    /// `<svg>` の文字。色は `currentColor`。
    let svg: String
    /// 大きさ。単位は文字の大きさ（em）。
    let width: CGFloat
    let height: CGFloat

    /// MathJax は1文字の大きさを 1000 として `viewBox` を書く。そこから em に直す。
    init?(_ svg: String) {
        guard let start = svg.range(of: "viewBox=\"")?.upperBound,
              let end = svg[start...].firstIndex(of: "\"")
        else { return nil }
        let numbers = svg[start..<end].split(separator: " ").compactMap { Double($0) }
        guard numbers.count == 4, numbers[2] > 0, numbers[3] > 0 else { return nil }
        self.svg = svg.hasPrefix("<svg") && !svg.contains("xmlns=")
            ? svg.replacingOccurrences(of: "<svg", with: "<svg xmlns=\"http://www.w3.org/2000/svg\"", options: .anchored)
            : svg
        width = numbers[2] / 1000
        height = numbers[3] / 1000
    }

    /// 色を決めた SVG。書き出しで、頁の中に絵として置くときに使う。
    func colored(_ hex: String) -> String {
        svg.replacingOccurrences(of: "currentColor", with: hex)
    }
}
