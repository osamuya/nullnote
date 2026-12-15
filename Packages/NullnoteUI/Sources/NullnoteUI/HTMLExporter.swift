#if canImport(AppKit)
import AppKit
import Markdown
import UniformTypeIdentifiers
import WebKit

/// 文書を HTML ファイルの中身にする（#027。判断の記録は D-84・D-85）。
///
/// 文字の変換は `HTMLRenderer`。ここでは、図を絵（SVG）にし、手元の画像を読み、
/// テーマの色をライトで解いて、1枚の頁にまとめる。画像と図は、頁の中に埋めるか、
/// 横に置くフォルダのファイルにする。**ファイルには書かない。** 書くのは呼ぶ側。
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
        /// 描けなかった数式の数。コードのまま残っている（#031）。
        public let failedMath: Int
        /// 頁の横のフォルダに置くファイル（画像と図）。埋め込むときは空。
        public let files: [File]
        /// 見出しの名前（id）と題。文書の順。
        public let headings: [HeadingTarget]
    }

    /// 文書内リンクの行き先になる見出し。
    public typealias HeadingTarget = HTMLHeadingTarget

    /// 頁の横のフォルダに置く1つのファイル。
    public struct File: Sendable, Equatable {
        /// フォルダの中での名前。
        public let name: String
        public let data: Data
    }

    /// - Parameters:
    ///   - source: 文書の本文。
    ///   - documentURL: 文書のファイル。画像の相対パスの基準と、頁の題の代わりに使う。
    ///   - newlineStyle: 普通の改行の読み方。プレビューと同じ設定を渡す。
    ///   - mermaidThemes: 図のテーマ。ライトのテーマで描く。
    ///   - requestAccess: 画像のあるフォルダの閲覧を頼む手立て。読めなかったときに一度だけ呼ぶ。
    ///   - assetFolder: 画像と図を置くフォルダの名前（頁から見た相対の場所）。
    ///     `nil` なら頁の中に埋める。
    public static func make(
        source: String,
        documentURL: URL?,
        newlineStyle: NewlineStyle,
        mermaidThemes: MermaidThemes = MermaidThemes(),
        requestAccess: ImageAccessRequester? = nil,
        assetFolder: String? = nil
    ) async -> Result {
        // `$$` の囲みを数式の囲みに書き換えてから読む（行の数は変わらない。#031）。
        let prepared = MathSource.prepare(source)
        let document = Document(parsing: prepared.source)
        let theme = MarkdownTheme.standard()
        // **いつもライトで、地は白。** 開いた人の外観に合わせると、夕方に開いたら
        // ダークになる。人に渡す資料は、相手の設定で見た目が変わらないほうがよい。
        let colors = palette(theme, in: NSAppearance(named: .aqua))

        // 横のフォルダに置くファイル。名前が重ならないように振る。
        var files: [File] = []
        var names = HTMLExportPage.AssetNames()
        /// ファイルにして、頁から指す場所を返す。
        func place(_ data: Data, named name: String, in folder: String) -> String {
            let unique = names.claim(name)
            files.append(File(name: unique, data: data))
            return HTMLExportPage.assetPath(folder: folder, file: unique)
        }

        // 図を先に全部描いておく。変換の途中では待てないため。
        var diagrams: [String: String] = [:]
        var failedDiagrams = 0
        let codes = mermaidCodes(in: document)
        if !codes.isEmpty {
            let renderer = DiagramSVGRenderer()
            for code in codes where diagrams[code] == nil {
                if let svg = await renderer.svg(code, theme: mermaidThemes.light.rawValue, background: colors.background) {
                    let src = if let assetFolder {
                        place(Data(svg.utf8), named: "diagram\(diagrams.count + 1).svg", in: assetFolder)
                    } else {
                        HTMLExportPage.dataURL(svg: svg)
                    }
                    diagrams[code] = HTMLExportPage.diagram(src: src, alt: String(localized: "図", bundle: .module))
                } else {
                    failedDiagrams += codes.filter { $0 == code }.count
                    diagrams[code] = ""
                }
            }
        }

        // 数式を描いておく。色は本文の色に決めてから置く（絵の中では色を継げないため）。
        var formulas: [String: String] = [:]
        var failedMath = 0
        let texts = mathTexts(in: document, singleLine: prepared.singleLine, newlineStyle: newlineStyle)
        for tex in texts where formulas[tex] == nil {
            guard case .drawn(let math) = await MathRenderer.shared.render(tex) else {
                failedMath += texts.filter { $0 == tex }.count
                formulas[tex] = ""
                continue
            }
            let svg = math.colored(colors.text)
            let src = if let assetFolder {
                place(Data(svg.utf8), named: "math\(formulas.count + 1).svg", in: assetFolder)
            } else {
                HTMLExportPage.dataURL(svg: svg)
            }
            formulas[tex] = HTMLExportPage.math(src: src, tex: tex, width: math.width)
        }

        // 手元の画像を読む。読めなければ一度だけフォルダの閲覧を頼み、もう一度読む。
        var images: [String: String] = [:]
        var missingImages = 0
        var askedFolders: Set<URL> = []
        // 書き方が違っても同じファイルなら、フォルダには1つだけ置く。
        var placed: [URL: String] = [:]
        for written in imageSources(in: document) where images[written] == nil {
            guard case let .local(url)? = ImageSourceResolver.resolve(written, relativeTo: documentURL) else { continue }
            if let src = placed[url.standardizedFileURL] {
                images[written] = src
                continue
            }
            var data = try? Data(contentsOf: url)
            let folder = url.deletingLastPathComponent()
            if data == nil, let requestAccess, !askedFolders.contains(folder) {
                askedFolders.insert(folder)
                if await requestAccess.request(folder) { data = try? Data(contentsOf: url) }
            }
            if let data, let assetFolder {
                let src = place(data, named: url.lastPathComponent, in: assetFolder)
                placed[url.standardizedFileURL] = src
                images[written] = src
            } else if let data {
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
            diagram: { code in diagrams[code].flatMap { $0.isEmpty ? nil : $0 } },
            math: { tex in formulas[tex].flatMap { $0.isEmpty ? nil : $0 } },
            singleLineMath: prepared.singleLine
        )
        let fallbackTitle = documentURL?.deletingPathExtension().lastPathComponent
            ?? String(localized: "名称未設定", bundle: .module)
        let html = HTMLExportPage.document(
            title: HTMLExportPage.title(of: source, fallback: fallbackTitle),
            body: renderer.render(document),
            palette: colors
        )
        Trace.log("HTML 書き出し: \(html.utf8.count) バイト、図 \(diagrams.count) 個（失敗 \(failedDiagrams)）、数式 \(formulas.count) 個（失敗 \(failedMath)）、画像を読めない \(missingImages) 個、横に置く \(files.count) 個")
        return Result(
            html: html, missingImages: missingImages, failedDiagrams: failedDiagrams, failedMath: failedMath,
            files: files,
            headings: HTMLExportPage.headings(in: source).map(\.target)
        )
    }

    /// 画像と図を置くフォルダの名前。書き出すファイルの名前から拡張子を除いたもの。
    ///
    /// 拡張子が無いと、ファイルとフォルダが同じ名前になって置けないので、後ろに足す。
    public static func assetFolderName(for destination: URL) -> String {
        let base = destination.deletingPathExtension().lastPathComponent
        return base == destination.lastPathComponent ? base + "_files" : base
    }

    /// 横のフォルダに置くもの（手元の画像か図）が文書にあるか。
    ///
    /// 無ければフォルダを作らないので、書き込みの許可も頼まずに済む。
    public static func hasAssets(in source: String, documentURL: URL?) -> Bool {
        let prepared = MathSource.prepare(source)
        let document = Document(parsing: prepared.source)
        if !mermaidCodes(in: document).isEmpty { return true }
        if !prepared.singleLine.isEmpty || !mathTexts(in: document, singleLine: [:], newlineStyle: .markdown).isEmpty {
            return true
        }
        return imageSources(in: document).contains { written in
            if case .local? = ImageSourceResolver.resolve(written, relativeTo: documentURL) { return true }
            return false
        }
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

    /// 文書の中の数式。```` ```math ```` の囲みと、1行で `$$ … $$` と書いた段落。
    ///
    /// 1行の数式は、その行だけで段落になっているときに数える（変換の側と同じ決まり）。
    static func mathTexts(in markup: Markup, singleLine: [Int: String], newlineStyle: NewlineStyle) -> [String] {
        var texts: [String] = []
        if let code = markup as? CodeBlock, MathSource.isMath(language: code.language) {
            let tex = code.code.trimmingCharacters(in: .whitespacesAndNewlines)
            if !tex.isEmpty { texts.append(tex) }
        }
        if let paragraph = markup as? Paragraph, let range = paragraph.range {
            let lines = range.lowerBound.line...range.upperBound.line
            // 「改行で段落を分ける」ときは、文書の一番外の段落を行ごとに見る（D-74）。
            let splits = newlineStyle == .paragraph && paragraph.parent is Document
            if lines.count == 1 || splits {
                texts += lines.compactMap { singleLine[$0] }
            }
            return texts
        }
        for child in markup.children { texts += mathTexts(in: child, singleLine: singleLine, newlineStyle: newlineStyle) }
        return texts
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

    /// テーマの色を、その外観で解いて `#rrggbb` にする。地は白。
    static func palette(_ theme: MarkdownTheme, in appearance: NSAppearance?) -> HTMLExportPalette {
        let paper = NSColor.white
        let appearance = appearance ?? NSAppearance.currentDrawing()
        func hex(_ color: PlatformColor) -> String { color.resolvedHex(in: appearance) }
        // 半透明の色は、地の色に重ねた結果を使う。
        func blended(_ color: PlatformColor) -> String {
            var result = "#000000"
            appearance.performAsCurrentDrawingAppearance {
                guard let top = color.usingColorSpace(.sRGB),
                      let bottom = paper.usingColorSpace(.sRGB)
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
            background: hex(paper),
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
