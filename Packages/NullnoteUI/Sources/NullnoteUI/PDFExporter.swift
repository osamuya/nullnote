#if canImport(AppKit)
import AppKit
import PDFKit
import WebKit

/// HTML の頁を、用紙ごとに分けた PDF にする（#028。判断の記録は D-86）。
///
/// 頁は `HTMLExporter` が作ったもの（画像と図は埋め込み）をそのまま使う。
/// 見えない WebView に読ませ、macOS の印刷の仕組みでファイルに保存する。
/// `WKWebView.createPDF` は1枚の長い頁にしかならないので使わない。
@MainActor
public enum PDFExporter {

    public enum Failure: LocalizedError {
        /// 頁を読み込めなかった。
        case loading(Error)
        /// 印刷の仕組みが PDF を作らなかった。
        case printing

        public var errorDescription: String? {
            switch self {
            case let .loading(error):
                String(localized: "PDF にする頁を読み込めませんでした。（\(error.localizedDescription)）", bundle: .module)
            case .printing:
                String(localized: "PDF を作れませんでした。", bundle: .module)
            }
        }
    }

    /// 書き出すファイルの名前。元のファイルの拡張子を `.pdf` に替える。
    public static func fileName(for documentURL: URL?) -> String {
        let base = documentURL?.deletingPathExtension().lastPathComponent
            ?? String(localized: "名称未設定", bundle: .module)
        return base + ".pdf"
    }

    /// 用紙の余白（pt）。上下左右とも同じ。
    static let margin: CGFloat = 48

    /// `html` を PDF にして `destination` に書く。
    ///
    /// - Parameters:
    ///   - headings: 文書内リンクの行き先になる見出し（`HTMLExporter.Result.headings`）。
    ///   - paperSize: 用紙の大きさ（pt）。省略すると、Mac の印刷の設定の用紙（日本なら A4）。
    public static func write(
        html: String,
        headings: [HTMLExporter.HeadingTarget] = [],
        to destination: URL,
        paperSize: CGSize? = nil
    ) async throws {
        let printInfo = NSPrintInfo.shared.copy() as! NSPrintInfo
        if let paperSize { printInfo.paperSize = paperSize }
        printInfo.orientation = .portrait
        printInfo.topMargin = margin
        printInfo.bottomMargin = margin
        printInfo.leftMargin = margin
        printInfo.rightMargin = margin
        // 横は用紙の幅に収め、縦は頁ごとに分ける。
        printInfo.horizontalPagination = .fit
        printInfo.verticalPagination = .automatic
        printInfo.isHorizontallyCentered = false
        printInfo.isVerticallyCentered = false
        printInfo.jobDisposition = .save
        printInfo.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = destination

        // 頁の幅を、余白を除いた用紙の幅にしておく。折り返しが用紙の幅で決まる。
        let width = printInfo.paperSize.width - margin * 2
        let loader = PageLoader(width: width)
        try await loader.load(html)

        let operation = loader.webView.printOperation(with: printInfo)
        operation.showsPrintPanel = false
        operation.showsProgressPanel = false
        // `run()` だと WebView が描き終える前に頁が出され、白紙になる。
        // 窓に載せて `runModal` で回すと、描き終えるのを待ってくれる。
        operation.view?.frame = loader.webView.bounds
        let succeeded = await withCheckedContinuation { continuation in
            let delegate = PrintDelegate { continuation.resume(returning: $0) }
            operation.runModal(
                for: loader.window, delegate: delegate,
                didRun: #selector(PrintDelegate.printOperationDidRun(_:success:contextInfo:)),
                contextInfo: Unmanaged.passRetained(delegate).toOpaque()
            )
        }
        loader.close()
        guard succeeded, let printed = try? Data(contentsOf: destination) else {
            throw Failure.printing
        }
        if let relinked = relinkingHeadings(in: printed, headings: headings) {
            try relinked.write(to: destination, options: .atomic)
        }
        Trace.log("PDF 書き出し: \(destination.path)")
    }

    // MARK: - 文書内リンク

    /// PDF の中のリンク。
    struct Link: Equatable {
        enum Target: Equatable {
            /// 外へのリンク。
            case url(URL)
            /// 文書の中の見出し（名前付きの行き先）。
            case heading(String)
        }

        let pageIndex: Int
        let rect: CGRect
        let target: Target
    }

    /// 見出しの位置。名前付きの行き先として置く。
    struct Anchor: Equatable {
        let id: String
        let pageIndex: Int
        let point: CGPoint
    }

    /// 文書内リンク（`#見出し`）を、PDF の中の見出しへ飛ぶリンクに付け替える。
    ///
    /// WebKit の印刷は、見出しの名前が日本語の文書内リンクを `about:blank#名前` という
    /// 外へのリンクにしてしまう。押すとブラウザーで空の頁が開くので、そのままにはしない。
    /// 名前が英数字だけのリンクは、WebKit が PDF の中へ飛ぶリンクとして正しく作る（実測）。
    /// 頁を写し直すときに落とさないよう、その行き先も読み取って付け直す。
    ///
    /// **付け替えは PDFKit ではせず、頁を新しい PDF に写して付け直す。** WebKit が作った PDF を
    /// PDFKit で書き直すと、どう付けても行き先の頁が壊れた形で保存された（実測）。
    ///
    /// - Returns: 付け替えた PDF。文書内リンクが無ければ `nil`（WebKit の PDF をそのまま使う）。
    static func relinkingHeadings(in data: Data, headings: [HTMLExporter.HeadingTarget]) -> Data? {
        guard let pdf = PDFDocument(data: data) else { return nil }
        var links: [Link] = []
        var hasInternal = false
        // WebKit が正しく作った文書内リンクの行き先。写し直すときに名前を付けて置き直す。
        var kept: [Anchor] = []
        for index in 0..<pdf.pageCount {
            guard let page = pdf.page(at: index) else { continue }
            for annotation in page.annotations {
                guard let url = annotation.url else {
                    let destination = annotation.destination ?? (annotation.action as? PDFActionGoTo)?.destination
                    guard let destination, let target = destination.page else { continue }
                    let id = "nullnote-link-\(kept.count + 1)"
                    kept.append(Anchor(id: id, pageIndex: pdf.index(for: target), point: destination.point))
                    links.append(Link(pageIndex: index, rect: annotation.bounds, target: .heading(id)))
                    continue
                }
                if url.scheme == "about" {
                    hasInternal = true
                    guard let fragment = URLComponents(url: url, resolvingAgainstBaseURL: false)?.fragment else { continue }
                    links.append(Link(pageIndex: index, rect: annotation.bounds, target: .heading(fragment)))
                } else {
                    links.append(Link(pageIndex: index, rect: annotation.bounds, target: .url(url)))
                }
            }
        }
        guard hasInternal else { return nil }

        let anchors = self.anchors(in: pdf, headings: headings) + kept
        let known = Set(anchors.map(\.id))
        links = links.filter { link in
            guard case let .heading(id) = link.target, !known.contains(id) else { return true }
            Trace.log("PDF 書き出し: 行き先の見出しが見つからないリンクを外した #\(id)")
            return false
        }
        return redraw(data, links: links, anchors: anchors)
    }

    /// 見出しの位置を PDF の文字から探す。**1行がその見出しの文字だけ**のところを、文書の順に当てる。
    static func anchors(in pdf: PDFDocument, headings: [HTMLExporter.HeadingTarget]) -> [Anchor] {
        var anchors: [Anchor] = []
        var found: [String: [PDFSelection]] = [:]
        var used: [String: Int] = [:]
        for heading in headings {
            if found[heading.title] == nil {
                found[heading.title] = pdf.findString(heading.title, withOptions: []).filter { selection in
                    guard let line = selection.copy() as? PDFSelection else { return false }
                    line.extendForLineBoundaries()
                    return line.string?.trimmingCharacters(in: .whitespacesAndNewlines) == heading.title
                }
            }
            // 同じ題の見出しが2つあれば、2つめの見出しには2つめの場所を当てる。
            let index = used[heading.title, default: 0]
            used[heading.title] = index + 1
            guard let candidates = found[heading.title], index < candidates.count,
                  let page = candidates[index].pages.first
            else { continue }
            let bounds = candidates[index].bounds(for: page)
            // 見出しの少し上を行き先にする。ぴったりだと上端が欠けて見える。
            anchors.append(Anchor(id: heading.id, pageIndex: pdf.index(for: page), point: CGPoint(x: 0, y: bounds.maxY + 8)))
        }
        return anchors
    }

    /// 頁を新しい PDF に写し、リンクと行き先を付ける。文字は文字のまま、図も粗くならずに写る。
    private static func redraw(_ data: Data, links: [Link], anchors: [Anchor]) -> Data? {
        guard let provider = CGDataProvider(data: data as CFData),
              let source = CGPDFDocument(provider)
        else { return nil }
        let output = NSMutableData()
        // 題などの情報は元の PDF から引き継ぐ。
        let info = source.info.flatMap { dictionary -> CFDictionary? in
            var title: CGPDFStringRef?
            guard CGPDFDictionaryGetString(dictionary, "Title", &title), let title,
                  let text = CGPDFStringCopyTextString(title)
            else { return nil }
            return [kCGPDFContextTitle: text] as CFDictionary
        }
        guard let consumer = CGDataConsumer(data: output as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: nil, info)
        else { return nil }
        for number in 1...max(source.numberOfPages, 1) {
            guard let page = source.page(at: number) else { continue }
            var box = page.getBoxRect(.mediaBox)
            let boxData = Data(bytes: &box, count: MemoryLayout<CGRect>.size) as CFData
            context.beginPDFPage([kCGPDFContextMediaBox: boxData] as CFDictionary)
            context.drawPDFPage(page)
            for anchor in anchors where anchor.pageIndex == number - 1 {
                context.addDestination(anchor.id as CFString, at: anchor.point)
            }
            for link in links where link.pageIndex == number - 1 {
                switch link.target {
                case let .url(url): context.setURL(url as CFURL, for: link.rect)
                case let .heading(id): context.setDestination(id as CFString, for: link.rect)
                }
            }
            context.endPDFPage()
        }
        context.closePDF()
        return output as Data
    }
}

/// 印刷が終わったことを受け取る。
private final class PrintDelegate: NSObject {
    private let completion: (Bool) -> Void

    init(completion: @escaping (Bool) -> Void) {
        self.completion = completion
    }

    @objc func printOperationDidRun(
        _ operation: NSPrintOperation, success: Bool, contextInfo: UnsafeMutableRawPointer?
    ) {
        // `runModal` に渡すときに握らせた分をここで手放す。
        if let contextInfo { Unmanaged<PrintDelegate>.fromOpaque(contextInfo).release() }
        completion(success)
    }
}

/// 見えない窓に WebView を載せ、頁を読み終えるまで待つ。
@MainActor
private final class PageLoader: NSObject, WKNavigationDelegate {

    let webView: WKWebView
    let window: NSWindow
    private var continuation: CheckedContinuation<Void, Error>?

    init(width: CGFloat) {
        let frame = CGRect(x: 0, y: 0, width: width, height: 800)
        webView = WKWebView(frame: frame, configuration: WKWebViewConfiguration())
        // 画面の外に置く。見せないが、窓に載っていないと印刷で描かれない。
        window = NSWindow(
            contentRect: frame.offsetBy(dx: -10_000, dy: -10_000),
            styleMask: [.borderless], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        // 頁は**いつもライト**（D-84）。窓の外観も合わせ、ダークの地が透けないようにする。
        window.appearance = NSAppearance(named: .aqua)
        webView.appearance = NSAppearance(named: .aqua)
        window.contentView = webView
        super.init()
        webView.navigationDelegate = self
    }

    func load(_ html: String) async throws {
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            webView.loadHTMLString(html, baseURL: nil)
        }
        // 埋め込んだ画像の読み込みが終わるのを待つ。`didFinish` の時点では途中のことがある。
        _ = try? await webView.callAsyncJavaScript(
            """
            await Promise.all(Array.from(document.images).map(img =>
              img.complete ? null : new Promise(done => { img.onload = img.onerror = done; })));
            await document.fonts.ready;
            """,
            contentWorld: .page
        )
    }

    func close() {
        window.contentView = nil
        window.close()
    }

    private func finish(_ error: Error?) {
        guard let continuation else { return }
        self.continuation = nil
        if let error {
            continuation.resume(throwing: PDFExporter.Failure.loading(error))
        } else {
            continuation.resume()
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        MainActor.assumeIsolated { finish(nil) }
    }

    nonisolated func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        MainActor.assumeIsolated { finish(error) }
    }

    nonisolated func webView(
        _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error
    ) {
        MainActor.assumeIsolated { finish(error) }
    }
}
#endif
