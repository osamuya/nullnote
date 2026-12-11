#if canImport(AppKit)
import AppKit
import Markdown
import UniformTypeIdentifiers
import WebKit

/// 文書を1つの HTML ファイルの中身にする（#027。判断の記録は D-84）。
///
/// 文字の変換は `HTMLRenderer`。ここでは、図を絵（SVG）にし、手元の画像を読み、
/// テーマの色をライトとダークの両方で解いて、1枚の頁にまとめる。
@MainActor
public enum HTMLExporter {

    /// 書き出した結果。
    public struct Result: Sendable {
        /// 頁の中身（UTF-8 の HTML）。
        public let html: String
        /// 埋め込めなかった手元の画像の数。書いたとおりの場所を指したまま残っている。
        public let missingImages: Int
        /// 絵にできなかった図の数。コードのまま残っている。
        public let failedDiagrams: Int
    }

    /// - Parameters:
    ///   - source: 文書の本文。
    ///   - documentURL: 文書のファイル。画像の相対パスの基準と、頁の題の代わりに使う。
    ///   - newlineStyle: 普通の改行の読み方。プレビューと同じ設定を渡す。
    ///   - mermaidThemes: 図のテーマ。ライトとダークの両方で描く。
    ///   - requestAccess: 画像のあるフォルダの閲覧を頼む手立て。読めなかったときに一度だけ呼ぶ。
    public static func make(
        source: String,
        documentURL: URL?,
        newlineStyle: NewlineStyle,
        mermaidThemes: MermaidThemes = MermaidThemes(),
        requestAccess: ImageAccessRequester? = nil
    ) async -> Result {
        let document = Document(parsing: source)
        let theme = MarkdownTheme.standard()
        let light = palette(theme, in: NSAppearance(named: .aqua))
        let dark = palette(theme, in: NSAppearance(named: .darkAqua))

        // 図を先に全部描いておく。変換の途中では待てないため。
        var diagrams: [String: String] = [:]
        var failedDiagrams = 0
        let codes = mermaidCodes(in: document)
        if !codes.isEmpty {
            let renderer = DiagramSVGRenderer()
            for code in codes where diagrams[code] == nil {
                let lightSVG = await renderer.svg(code, theme: mermaidThemes.light.rawValue, background: light.background)
                let darkSVG = await renderer.svg(code, theme: mermaidThemes.dark.rawValue, background: dark.background)
                if let lightSVG, let darkSVG {
                    diagrams[code] = HTMLExportPage.diagram(
                        lightSVG: lightSVG, darkSVG: darkSVG, alt: String(localized: "図", bundle: .module)
                    )
                } else {
                    failedDiagrams += codes.filter { $0 == code }.count
                    diagrams[code] = ""
                }
            }
        }

        // 手元の画像を読む。読めなければ一度だけフォルダの閲覧を頼み、もう一度読む。
        var images: [String: String] = [:]
        var missingImages = 0
        var askedFolders: Set<URL> = []
        for written in imageSources(in: document) where images[written] == nil {
            guard case let .local(url)? = ImageSourceResolver.resolve(written, relativeTo: documentURL) else { continue }
            var data = try? Data(contentsOf: url)
            let folder = url.deletingLastPathComponent()
            if data == nil, let requestAccess, !askedFolders.contains(folder) {
                askedFolders.insert(folder)
                if await requestAccess.request(folder) { data = try? Data(contentsOf: url) }
            }
            if let data {
                let mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
                images[written] = HTMLExportPage.dataURL(data, mimeType: mime)
            } else {
                Trace.log("HTML 書き出し: 画像を読めない \(url.path)")
                missingImages += 1
            }
        }

        let renderer = HTMLRenderer(
            newlineStyle: newlineStyle,
            headingIDs: HTMLExportPage.headingIDs(in: source),
            imageSource: { images[$0] ?? $0 },
            diagram: { code in diagrams[code].flatMap { $0.isEmpty ? nil : $0 } }
        )
        let fallbackTitle = documentURL?.deletingPathExtension().lastPathComponent
            ?? String(localized: "名称未設定", bundle: .module)
        let html = HTMLExportPage.document(
            title: HTMLExportPage.title(of: source, fallback: fallbackTitle),
            body: renderer.render(document),
            light: light,
            dark: dark
        )
        Trace.log("HTML 書き出し: \(html.utf8.count) バイト、図 \(diagrams.count) 個（失敗 \(failedDiagrams)）、画像を読めない \(missingImages) 個")
        return Result(html: html, missingImages: missingImages, failedDiagrams: failedDiagrams)
    }

    /// 書き出すファイルの名前。元のファイルの拡張子を `.html` に替える。
    public static func fileName(for documentURL: URL?) -> String {
        let base = documentURL?.deletingPathExtension().lastPathComponent
            ?? String(localized: "名称未設定", bundle: .module)
        return base + ".html"
    }

    // MARK: - 集める

    /// 文書の中の mermaid の図。引用やリストの中も拾う。
    static func mermaidCodes(in markup: Markup) -> [String] {
        var codes: [String] = []
        if let code = markup as? CodeBlock,
           code.language?.split(separator: " ").first?.lowercased() == "mermaid" {
            codes.append(code.code.hasSuffix("\n") ? String(code.code.dropLast()) : code.code)
        }
        for child in markup.children { codes += mermaidCodes(in: child) }
        return codes
    }

    /// 文書の中の画像に書かれた場所。
    static func imageSources(in markup: Markup) -> [String] {
        var sources: [String] = []
        if let image = markup as? Markdown.Image, let source = image.source, !source.isEmpty {
            sources.append(source)
        }
        for child in markup.children { sources += imageSources(in: child) }
        return sources
    }

    // MARK: - 色

    /// テーマの色を、その外観で解いて `#rrggbb` にする。
    static func palette(_ theme: MarkdownTheme, in appearance: NSAppearance?) -> HTMLExportPalette {
        let appearance = appearance ?? NSAppearance.currentDrawing()
        func hex(_ color: PlatformColor) -> String { color.resolvedHex(in: appearance) }
        // 半透明の色は、地の色に重ねた結果を使う。
        func blended(_ color: PlatformColor) -> String {
            var result = "#000000"
            appearance.performAsCurrentDrawingAppearance {
                guard let top = color.usingColorSpace(.sRGB),
                      let bottom = theme.background.usingColorSpace(.sRGB)
                else { return }
                let alpha = top.alphaComponent
                let mixed = NSColor(
                    srgbRed: top.redComponent * alpha + bottom.redComponent * (1 - alpha),
                    green: top.greenComponent * alpha + bottom.greenComponent * (1 - alpha),
                    blue: top.blueComponent * alpha + bottom.blueComponent * (1 - alpha),
                    alpha: 1
                )
                result = mixed.hexString
            }
            return result
        }
        return HTMLExportPalette(
            background: hex(theme.background),
            text: hex(theme.text),
            heading: hex(theme.heading),
            marker: hex(theme.marker),
            link: hex(theme.link),
            quote: hex(theme.quote),
            codeBackground: hex(theme.codeBackground),
            codeKeyword: hex(theme.codeKeyword),
            codeString: hex(theme.codeString),
            codeComment: hex(theme.codeComment),
            codeNumber: hex(theme.codeNumber),
            inlineCodeText: hex(theme.inlineCodeText),
            inlineCodeBackground: hex(theme.inlineCodeBackground),
            inlineCodeBorder: blended(theme.inlineCodeBorder),
            tableBorder: blended(theme.tableBorder),
            tableHeaderBackground: hex(theme.tableHeaderBackground)
        )
    }
}

// MARK: - 図を絵にする

/// 見えないところで図を描き、SVG を受け取る。
///
/// プレビューや拡大窓と同じ器（`host.html`）を使う。描かせる手順も同じ
/// （`renderDiagram` → `exportDiagram`。D-69）。
@MainActor
final class DiagramSVGRenderer: NSObject, WKNavigationDelegate {

    private let webView: WKWebView
    /// 器を読み終えたか。読み終えるまで描かせない。
    private var loaded: Bool?
    private var waiting: [CheckedContinuation<Void, Never>] = []

    override init() {
        let configuration = WKWebViewConfiguration()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 1200, height: 800), configuration: configuration)
        super.init()
        webView.navigationDelegate = self
        if let host = MermaidCoordinator.hostURL {
            webView.loadFileURL(host, allowingReadAccessTo: host.deletingLastPathComponent())
        } else {
            loaded = false
        }
    }

    /// 1つの図を描いて SVG にする。描けなければ `nil`。
    func svg(_ code: String, theme: String, background: String) async -> String? {
        await waitUntilLoaded()
        guard loaded == true else { return nil }
        do {
            let drawn = try await webView.callAsyncJavaScript(
                "return await renderDiagram(code, theme);",
                arguments: ["code": code, "theme": theme],
                contentWorld: .page
            )
            guard (drawn as? [String: Any])?["ok"] as? Bool == true else {
                Trace.log("HTML 書き出し: 図を描けない \((drawn as? [String: Any])?["reason"] ?? "?")")
                return nil
            }
            let data = try await DiagramExporter.data(.svg, from: webView, background: background)
            return String(data: data, encoding: .utf8)
        } catch {
            Trace.log("HTML 書き出し: 図を絵にできない \(error)")
            return nil
        }
    }

    private func waitUntilLoaded() async {
        guard loaded == nil else { return }
        await withCheckedContinuation { waiting.append($0) }
    }

    private func finishLoading(_ success: Bool) {
        loaded = success
        let continuations = waiting
        waiting = []
        continuations.forEach { $0.resume() }
    }

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        MainActor.assumeIsolated { finishLoading(true) }
    }

    nonisolated func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        MainActor.assumeIsolated {
            Trace.log("HTML 書き出し: 図の器を読めない \(error)")
            finishLoading(false)
        }
    }

    nonisolated func webView(
        _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error
    ) {
        MainActor.assumeIsolated {
            Trace.log("HTML 書き出し: 図の器を読めない \(error)")
            finishLoading(false)
        }
    }
}
#endif
