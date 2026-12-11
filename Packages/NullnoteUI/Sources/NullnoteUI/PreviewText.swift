import SwiftUI

#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

/// プレビューの本文を描くビュー。
///
/// macOS では `NSTextView` を使う。SwiftUI の `Text` はリンク単位のホバーも
/// カーソルの変更も扱えないため（`docs/02-decision-log.md` の D-13）。
/// iOS では従来どおり `Text` で描く。ホバーという概念が無いので不足しない。
struct PreviewText: View {

    let text: AttributedString
    let theme: MarkdownTheme
    /// 見出しなど、本文と違う字面で描きたいときに渡す。
    var font: PlatformFont
    var color: PlatformColor
    var alignment: TextAlignment = .leading

    #if canImport(AppKit)
    /// 編集画面で選ばれたところ（本文の位置）。重なる文字に色を付ける（#M0045）。
    @Environment(\.previewSelectionMarks) private var selectionMarks
    /// ここで選ばれたら、本文の位置に直して知らせる先。
    @Environment(\.previewSelectionHandler) private var selectionHandler
    /// リンクがクリックされたとき。手元のファイルを開く（#013）。
    @Environment(\.previewLinkAction) private var linkAction
    /// 段落をまたぐ選択をまとめるもの（#020）。
    @Environment(\.previewSelectionGroup) private var selectionGroup
    #endif

    init(
        _ text: AttributedString,
        theme: MarkdownTheme,
        font: PlatformFont? = nil,
        color: PlatformColor? = nil,
        alignment: TextAlignment = .leading
    ) {
        self.text = text
        self.theme = theme
        self.font = font ?? .editorBody(size: theme.fontSize)
        self.color = color ?? theme.text
        self.alignment = alignment
    }

    var body: some View {
        #if canImport(AppKit)
        // 属性の変換はここでは行わない。`body` は再描画のたびに評価されるため、
        // ウインドウのリサイズ中は毎フレーム全ブロックを作り直すことになる。
        // 実際に中身が変わったときだけ変換する（`updateNSView` を参照）。
        PreviewTextRepresentable(
            text: text, theme: theme, baseFont: font, baseColor: color,
            alignment: alignment.textAlignment,
            selectionMarks: selectionMarks, selectionHandler: selectionHandler,
            linkAction: linkAction, selectionGroup: selectionGroup
        )
        // AppKit のビューはベースラインを持たない。教えないと
        // `HStack(alignment: .firstTextBaseline)` で並べたときにずれる。
        .alignmentGuide(.firstTextBaseline) { [ascender = font.ascender] _ in ascender }
        #else
        Text(text)
            .font(.system(size: font.pointSize))
            .foregroundStyle(Color(platform: color))
            .frame(maxWidth: .infinity, alignment: alignment == .center ? .center : (alignment == .trailing ? .trailing : .leading))
        #endif
    }
}

// MARK: - 編集画面との選択の行き来（#M0045）

/// プレビューで選ばれたことを知らせる先。範囲は本文の位置。`nil` は選択が無くなったとき。
public struct PreviewSelectionHandler: Sendable {
    let report: @MainActor @Sendable (NSRange?) -> Void

    public init(_ report: @escaping @MainActor @Sendable (NSRange?) -> Void) {
        self.report = report
    }
}

private struct PreviewSelectionMarksKey: EnvironmentKey {
    static let defaultValue: [NSRange] = []
}

private struct PreviewSelectionHandlerKey: EnvironmentKey {
    static let defaultValue: PreviewSelectionHandler? = nil
}

extension EnvironmentValues {
    /// 編集画面で選ばれたところ。プレビューの文字に色を付ける。
    var previewSelectionMarks: [NSRange] {
        get { self[PreviewSelectionMarksKey.self] }
        set { self[PreviewSelectionMarksKey.self] = newValue }
    }

    /// プレビューで選ばれたことを知らせる先。
    var previewSelectionHandler: PreviewSelectionHandler? {
        get { self[PreviewSelectionHandlerKey.self] }
        set { self[PreviewSelectionHandlerKey.self] = newValue }
    }
}

// MARK: - 属性の変換

/// コードブロックの文字の色分け（キーワード・文字列など）。テキストビューに落とすときに色にする（#020）。
enum PreviewCodeSyntaxAttribute: AttributedStringKey {
    typealias Value = CodeSyntax.Kind
    static let name = "NullnoteCodeSyntax"
}

extension MarkdownTheme {
    /// コードの色分けの色。編集画面と同じ規則。
    func codeSyntaxColor(_ kind: CodeSyntax.Kind) -> PlatformColor {
        switch kind {
        case .keyword: codeKeyword
        case .string: codeString
        case .comment: codeComment
        case .number: codeNumber
        }
    }
}

/// `AttributedString`（意味づけ）を AppKit の属性へ落とす。
///
/// `PreviewModel` は装飾を `inlinePresentationIntent` に載せている。
/// SwiftUI 用に焼き込んだフォントや色は無視して、ここで作り直す。
/// **意味づけを1か所に置き、描画側が解釈する**という形を保つため。
enum PreviewAttributes {

    static func make(
        from text: AttributedString,
        theme: MarkdownTheme,
        baseFont: PlatformFont,
        baseColor: PlatformColor,
        alignment: NSTextAlignment = .natural
    ) -> NSAttributedString {
        // **測定用には必ず `.natural` を渡すこと。**
        // 中央・右揃えにするとグリフがコンテナ幅いっぱいに配置され、
        // 測った幅が実際の文字幅より広くなる。表示用にだけ揃えを入れる。
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = theme.fontSize * 0.22
        paragraph.alignment = alignment

        let result = NSMutableAttributedString()
        /// インラインコードの範囲。あとで前後に隙間を作るために覚えておく。
        var codeRanges: [NSRange] = []

        for run in text.runs {
            var piece = String(text[run.range].characters)
            guard !piece.isEmpty else { continue }

            let intent = run.inlinePresentationIntent ?? []
            var font = baseFont
            var color = baseColor
            var attributes: [NSAttributedString.Key: Any] = [.paragraphStyle: paragraph]
            /// 頭に足した、本文に無い文字の数。
            var extra = 0

            if intent.contains(.code) {
                font = .editorMonospaced(size: baseFont.pointSize)
                color = theme.inlineCodeText
                // 角丸の札は `InlineCodeLayoutManager` が描く。
                // ここは「背景色が付いている」ことだけ伝える。
                attributes[.backgroundColor] = theme.inlineCodeBackground
                // 左の余白を作るための、幅ゼロの文字を頭に足す（後述）。
                piece = Self.leadingSpacer + piece
                extra = (Self.leadingSpacer as NSString).length
                codeRanges.append(NSRange(location: result.length, length: (piece as NSString).length))
            }
            if let kind = run[PreviewCodeSyntaxAttribute.self] {
                color = theme.codeSyntaxColor(kind)
            }
            // 本文のどこから来たか。選択を編集画面と行き来させるのに使う（#M0045）。
            if let span = run[PreviewSourceAttribute.self] {
                attributes[.previewSource] = PreviewSourceRun(span: span, extra: extra)
            }
            font = font.addingTraits(
                bold: intent.contains(.stronglyEmphasized),
                italic: intent.contains(.emphasized)
            )
            // 取り消した文字は、線を太くしたうえで文字自体も沈ませる。
            // 細い線を1本引くだけだと、ぱっと見でふつうの文字と区別が付かない。
            if intent.contains(.strikethrough) {
                color = theme.struckText
                attributes[.strikethroughStyle] = NSUnderlineStyle.thick.rawValue
                attributes[.strikethroughColor] = theme.struckText
            }

            // リンクは色・下線・カーソルを NSTextView に任せる（linkTextAttributes）。
            if let url = run.link {
                attributes[.link] = url
            }

            attributes[.font] = font
            attributes[.foregroundColor] = color
            result.append(NSAttributedString(string: piece, attributes: attributes))
        }
        addSpacing(around: codeRanges, in: result, padding: theme.inlineCodePadding)
        return result
    }

    /// 札の左の余白を作るための、幅ゼロの文字。
    ///
    /// **U+2060（WORD JOINER）を使う。** 同じ幅ゼロでも U+200B（ZERO WIDTH SPACE）は
    /// 改行してよい位置として扱われ、札の頭だけが行末に取り残されることがある。
    static let leadingSpacer = "\u{2060}"

    /// インラインコードの前後に余白と隙間を作る。
    ///
    /// **札の矩形を左右に広げる形にはできない。** 文字の位置は変わらないので隣の字にかぶるし、
    /// 行やマスの先頭では左に広げる余地が無く、余白が 0 に潰れる（実際に潰れていた）。
    /// 余白も隙間も、字送りを広げて**実体のある空き**として作る。
    ///
    /// `kern` は「その文字の**後ろ**」に空きを足す。置き場所は3つ。
    ///
    /// ```
    /// あ    ⁠[  code  ]    い
    ///   ↑   ↑        ↑
    ///   隙間 左の余白  右の余白＋隙間
    ///   直前 幅ゼロの   最後の文字（半分は札に、半分は隙間に）
    ///   の字 文字
    /// ```
    ///
    /// 先頭の空きは札の中（幅ゼロの文字）に置くので、**行頭でも潰れない。**
    ///
    /// 測定用の文字列にも同じ処理が入る。入れないと、札のぶんだけ幅が足りなくなる。
    private static func addSpacing(around ranges: [NSRange], in string: NSMutableAttributedString, padding: CGFloat) {
        for range in ranges where range.length > 1 {
            // 直前の字との隙間。
            if range.location > 0 {
                string.addAttribute(.kern, value: padding, range: NSRange(location: range.location - 1, length: 1))
            }
            // 札の中の、左の余白。
            string.addAttribute(.kern, value: padding, range: NSRange(location: range.location, length: 1))
            // 札の中の右の余白と、次の字との隙間。描く側で半分だけ札に取り込む。
            string.addAttribute(.kern, value: padding * 2, range: NSRange(location: NSMaxRange(range) - 1, length: 1))
        }
    }
}

// MARK: - macOS の実装

#if canImport(AppKit)

/// インラインコードを、角丸の札として描くレイアウトマネージャ。
///
/// `NSAttributedString` の `.backgroundColor` は**角の無い矩形**をそのまま塗る。
/// 余白も付かないので、記法文字（バッククォート）が消えたプレビューでは
/// ただの色付きの文字にしか見えない。塗るところだけ差し替える。
///
/// `fillBackgroundRectArray` は AppKit が背景色の続く範囲ごとに呼ぶ。
/// **行をまたぐと矩形が複数渡る**ので、受け取った数だけ描く。
///
/// プレビューで `.backgroundColor` を使うのはインラインコードだけ
/// （コードブロックと表の見出しは SwiftUI 側で敷いている）。
/// ここが増えたら、色で見分けるのではなく専用の属性を足すこと。
/// 編集画面との選択の行き来の色は一時属性で付けるので、そちらで見分ける。
final class InlineCodeLayoutManager: NSLayoutManager {

    /// 角丸と余白の寸法を決めるために持つ。設定されるまでは既定の描き方に任せる。
    var theme: MarkdownTheme?

    /// `fillBackgroundRectArray` に渡る矩形は、この分だけずらされている。
    /// 行の実寸（レイアウトの座標）と突き合わせるために控える。
    private var backgroundOrigin: NSPoint = .zero

    override func drawBackground(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        backgroundOrigin = origin
        super.drawBackground(forGlyphRange: glyphsToShow, at: origin)
    }

    /// 段落をまたいで選んでいる最中（#020）。
    ///
    /// 焦点を持たないビューの選択は、macOS が灰色で描く。またいで選ぶと、焦点のある段落だけ青く
    /// ほかが灰色になり、一続きに見えない。窓が前面にあるあいだは、選択の色で塗る。
    var drawsSelectionAsActive = false {
        didSet {
            if drawsSelectionAsActive != oldValue { firstTextView?.needsDisplay = true }
        }
    }

    override func fillBackgroundRectArray(
        _ rectArray: UnsafePointer<NSRect>,
        count: Int,
        forCharacterRange charRange: NSRange,
        color: NSColor
    ) {
        if drawsSelectionAsActive, isSelection(charRange, color: color) {
            // **引数の色では塗られない。** AppKit は呼ぶ前に塗りの色を設定済みで、
            // `color` は知らせでしかない。塗りの色そのものを替える（実測で灰色のままだった）。
            let selection = NSColor.selectedTextBackgroundColor
            selection.setFill()
            return super.fillBackgroundRectArray(
                rectArray, count: count, forCharacterRange: charRange, color: selection
            )
        }
        guard let theme, isInlineCode(charRange, color: color) else {
            return super.fillBackgroundRectArray(rectArray, count: count, forCharacterRange: charRange, color: color)
        }

        let padding = theme.inlineCodePadding
        let radius = theme.inlineCodeCornerRadius
        color.setFill()
        theme.inlineCodeBorder.setStroke()

        // 行ごとの「文字が実際に使っている右端」。
        let lines = usedRects(forCharacterRange: charRange)

        for index in 0..<count {
            var rect = rectArray[index]

            // **折り返した行では、渡される矩形が行の端まで伸びている。**
            // 札が次の行へ続くとき、AppKit は残りの余白まで背景として渡してくる。
            // 空白の部分にまで枠が出るのはこれ（#M0031）。行の実寸まで詰める。
            if let limit = usedMaxX(at: rect.midY, in: lines) {
                rect.size.width = max(0, min(rect.maxX, limit) - rect.minX)
            }

            // 左の余白は札の中（幅ゼロの文字）に入っているので、ここでは触らない。
            // 右端に付けた空き（padding * 2）だけ、半分を隣との隙間として残す。
            //
            // **削るのは最後の矩形だけ。** その空きは札の**最後の文字**に付けてあり、
            // 折り返した途中の行には無い。そこで削ると本文が欠ける。
            if index == count - 1 {
                rect.size.width = max(0, rect.width - padding)
            }

            // 高さは行の高さではなく文字の大きさから決める。行間まで塗ると
            // 札が縦に伸びて、行が詰まって見える。
            let height = min(rect.height, theme.inlineCodeHeight)
            rect.origin.y += ((rect.height - height) / 2).rounded()
            rect.size.height = height

            // 詰めた結果、枠を描く幅が残っていない行は飛ばす。
            guard rect.width > 1 else { continue }

            let path = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: radius, yRadius: radius)
            path.fill()
            path.lineWidth = 1
            path.stroke()
        }
    }

    /// 塗ろうとしているのが、インラインコードの背景か。
    ///
    /// **札にするのは、文字そのものに付いた背景色を塗るときだけ。**
    /// AppKit はテキストの選択の色もここを通して塗る。札として描くと、選択に枠線が付き、
    /// 右端が余白の分だけ削られて最後の文字が欠けて見えた（#017）。
    /// 編集画面との選択の行き来の色（一時属性。#M0045）も札にしない。
    func isInlineCode(_ charRange: NSRange, color: NSColor) -> Bool {
        guard let storage = textStorage, charRange.location < storage.length else { return false }
        let isSelectionMark = temporaryAttribute(
            .backgroundColor, atCharacterIndex: charRange.location, effectiveRange: nil
        ) != nil
        guard !isSelectionMark else { return false }
        let own = storage.attribute(.backgroundColor, at: charRange.location, effectiveRange: nil) as? NSColor
        return own == color
    }

    /// 塗ろうとしているのが、選択か。インラインコードの背景は除く。
    private func isSelection(_ charRange: NSRange, color: NSColor) -> Bool {
        guard let textView = firstTextView, textView.window?.isKeyWindow == true,
              NSIntersectionRange(textView.selectedRange(), charRange).length > 0
        else { return false }
        return !isInlineCode(charRange, color: color)
    }

    /// 札がまたぐ行それぞれの、**文字が実際に使っている範囲**。
    ///
    /// 札が次の行へ続く行では、渡される背景の矩形が行の端まで伸びる。
    /// 詰める先をここで持つ。座標はレイアウトのもの（`backgroundOrigin` を足す前）。
    private func usedRects(forCharacterRange charRange: NSRange) -> [NSRect] {
        let glyphRange = glyphRange(forCharacterRange: charRange, actualCharacterRange: nil)
        var rects: [NSRect] = []
        enumerateLineFragments(forGlyphRange: glyphRange) { _, usedRect, _, _, _ in
            rects.append(usedRect)
        }
        return rects
    }

    /// 描こうとしている矩形の高さに当たる行の、文字が使っている右端。
    ///
    /// 渡された矩形は `backgroundOrigin` の分だけずれているので、
    /// 突き合わせるときに戻し、返すときに足し直す。
    private func usedMaxX(at midY: CGFloat, in lines: [NSRect]) -> CGFloat? {
        let y = midY - backgroundOrigin.y
        guard let line = lines.first(where: { $0.minY <= y && y < $0.maxY }) else { return nil }
        return line.maxX + backgroundOrigin.x
    }
}

private struct PreviewTextRepresentable: NSViewRepresentable {

    let text: AttributedString
    let theme: MarkdownTheme
    let baseFont: PlatformFont
    let baseColor: PlatformColor
    /// 表の列の揃え。**表示にだけ効かせる。** 測定は常に `.natural` で行う。
    let alignment: NSTextAlignment
    /// 編集画面で選ばれたところ（本文の位置）。
    let selectionMarks: [NSRange]
    let selectionHandler: PreviewSelectionHandler?
    let linkAction: PreviewLinkAction?
    let selectionGroup: PreviewSelectionGroup?

    /// 変換結果と、大きさを測るための道具を持つ。
    ///
    /// **測定は表示用のレイアウトとは別立てにする。**
    /// 同じレイアウトを測定にも使うと、測るたびにコンテナの幅を書き換えることになり、
    /// 表示側の折り返し幅が測定時の値に引きずられる。
    /// 表示側は `widthTracksTextView` に任せ、AppKit が自分で幅を追従させる。
    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate, PreviewSelectionMember {
        var appliedText: AttributedString?
        var appliedFontSize: CGFloat = 0
        /// 解決したあとの外観で比べる。`.system` のままでも OS 側が変われば貼り直す。
        var appliedAppearanceName: NSAppearance.Name?
        var appliedAlignment: NSTextAlignment = .natural

        let measuringStorage = NSTextStorage()
        let measuringLayout = NSLayoutManager()
        let measuringContainer = NSTextContainer(
            size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))

        // MARK: 編集画面との選択の行き来（#M0045）

        weak var textView: LinkHoverTextView?
        /// この文字が本文のどこから来たか。文字を貼り直すたびに作り直す。
        var sourceIndex = PreviewSourceIndex(runs: [])
        /// いま色を付けてある範囲（このビューの中の位置）。
        var paintedRanges: [NSRange] = []
        var selectionHandler: PreviewSelectionHandler?
        /// 文字を貼り直している最中。このときの選択の変化は利用者の操作ではない。
        var isApplyingText = false
        private let selectionReporter = Coalescer(delay: 0.05)
        var linkAction: PreviewLinkAction?
        /// 段落をまたぐ選択をまとめるもの（#020）。
        weak var selectionGroup: PreviewSelectionGroup?

        var selectableView: LinkHoverTextView? { textView }

        /// リンクのクリック。`false` を返すと `NSTextView` が OS に渡す。
        ///
        /// **相対パスを OS に渡さない。** 基準が無いので「アプリケーションを開けません。-50」になる（#013）。
        func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
            let url = (link as? URL) ?? (link as? String).flatMap { URL(string: $0) }
            Trace.log("プレビュー: リンクが押された \(url?.absoluteString ?? "（読めない）")"
                + (linkAction == nil ? "（受け手が無いので OS に任せる）" : ""))
            guard let url, let linkAction else { return false }
            return linkAction.handle(url)
        }

        /// 編集画面で選ばれたところのうち、この文字に重なる部分に色を付ける。
        func paint(_ marks: [NSRange]) {
            guard let textView, let layoutManager = textView.layoutManager,
                  let length = textView.textStorage?.length else { return }
            var ranges: [NSRange] = []
            if let bounds = sourceIndex.sourceBounds {
                let relevant = marks.filter { NSIntersectionRange($0, bounds).length > 0 }
                if !relevant.isEmpty {
                    ranges = sourceIndex.previewRanges(forSource: relevant)
                        .filter { NSMaxRange($0) <= length }
                }
            }
            guard ranges != paintedRanges else { return }
            layoutManager.removeTemporaryAttribute(
                .backgroundColor, forCharacterRange: NSRange(location: 0, length: length)
            )
            for range in ranges {
                // 選択と同じ色。選んだ側と同じ印だと分かるようにする。
                layoutManager.addTemporaryAttribute(
                    .backgroundColor, value: NSColor.selectedTextBackgroundColor, forCharacterRange: range
                )
            }
            paintedRanges = ranges
        }

        /// 選択が変わったら、少し間引いてから本文の位置に直して知らせる。
        func textViewDidChangeSelection(_ notification: Notification) {
            guard !isApplyingText, selectionGroup?.isApplying != true else { return }
            // ダブルクリックなどで `NSTextView` 自身が選んだ。またいだ選択は外す。
            selectionGroup?.nativeSelectionChanged(in: self)
            guard selectionHandler != nil else { return }
            selectionReporter.schedule { [weak self] in self?.reportSelection() }
        }

        private func reportSelection() {
            // **利用者が選んだときだけ。** 入力の焦点が無いのに選択が動くのは、
            // 文字の貼り直しなど、こちらの都合による変化。
            guard let textView, let selectionHandler,
                  textView.window?.firstResponder === textView
            else { return }
            let range = textView.selectedRange()
            selectionHandler.report(range.length > 0 ? sourceIndex.sourceRange(forPreview: range) : nil)
        }

        override init() {
            super.init()
            measuringContainer.widthTracksTextView = false
            measuringContainer.lineFragmentPadding = 0
            // 遅延レイアウトだと測定時に推定値が返ることがある。
            measuringLayout.allowsNonContiguousLayout = false
            measuringStorage.addLayoutManager(measuringLayout)
            measuringLayout.addTextContainer(measuringContainer)
        }

        /// 測った結果。**同じ幅で何度も組み直さない。**
        /// `Grid` は列幅を決めるのに各マスへ何度も大きさを尋ねる。
        /// そのたびに TextKit で組み直すと、マスの数×問い合わせの回数だけ組版が走る。
        private var heights: [CGFloat: CGFloat] = [:]
        private var natural: CGFloat?

        /// 本文が変わったら測り直す。
        func invalidateMeasurements() {
            heights.removeAll(keepingCapacity: true)
            natural = nil
        }

        /// 与えられた幅で組んだときの高さ。
        func height(fitting width: CGFloat) -> CGFloat {
            if let known = heights[width] { return known }
            measuringContainer.containerSize =
                NSSize(width: width, height: CGFloat.greatestFiniteMagnitude)
            measuringLayout.ensureLayout(for: measuringContainer)
            let height = ceil(measuringLayout.usedRect(for: measuringContainer).height)
            heights[width] = height
            return height
        }

        /// 折り返さずに1行で並べたときの幅。
        ///
        /// **`NSAttributedString.size()` は使わない。** 実際に組んだときの幅と
        /// 食い違うことがある（インラインコードの頭に入れた幅ゼロの文字の
        /// 字送りが数えられず、表の列が1文字ぶん足りなくなった）。
        /// 高さと同じレイアウトで測れば、必ず表示と一致する。
        var naturalWidth: CGFloat {
            if let natural { return natural }
            measuringContainer.containerSize =
                NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
            measuringLayout.ensureLayout(for: measuringContainer)
            let width = ceil(measuringLayout.usedRect(for: measuringContainer).width)
            natural = width
            return width
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    /// 画面に出す方。揃えが入る。
    private var attributed: NSAttributedString {
        PreviewAttributes.make(
            from: text, theme: theme, baseFont: baseFont, baseColor: baseColor, alignment: alignment
        )
    }

    /// 幅と高さを測る方。揃えを入れない。
    private var measuring: NSAttributedString {
        PreviewAttributes.make(from: text, theme: theme, baseFont: baseFont, baseColor: baseColor)
    }

    /// 作り直しが要るか。
    private func needsRebuild(_ coordinator: Coordinator) -> Bool {
        coordinator.appliedText != text || styleChanged(coordinator)
    }

    private func styleChanged(_ coordinator: Coordinator) -> Bool {
        coordinator.appliedFontSize != theme.fontSize
            || coordinator.appliedAppearanceName != theme.appearance.platformAppearance.name
            || coordinator.appliedAlignment != alignment
    }

    /// 違うのは本文の位置だけか。
    ///
    /// **このときは貼り直さない。** 文書の頭で1文字打つと、それより後ろのブロックは
    /// どれも位置だけがずれる。貼り直すと、見えているブロックが全部組み直しになる
    /// （#M0045 で位置を持たせる前は、中身が同じブロックは何もしていなかった）。
    private func onlySourceMoved(_ coordinator: Coordinator) -> Bool {
        guard let applied = coordinator.appliedText, !styleChanged(coordinator) else { return false }
        return Self.withoutSource(applied) == Self.withoutSource(text)
    }

    private static func withoutSource(_ text: AttributedString) -> AttributedString {
        var copy = text
        copy[PreviewSourceAttribute.self] = nil
        return copy
    }

    private func remember(in coordinator: Coordinator) {
        coordinator.appliedText = text
        coordinator.appliedFontSize = theme.fontSize
        coordinator.appliedAppearanceName = theme.appearance.platformAppearance.name
        coordinator.appliedAlignment = alignment
    }

    func makeNSView(context: Context) -> LinkHoverTextView {
        // レイアウトの寸法を測るため、TextKit 1 で組み立てる。
        // `NSTextView(frame:)` だけだと TextKit 2 になり、`layoutManager` が nil になる。
        let storage = NSTextStorage()
        let layoutManager = InlineCodeLayoutManager()
        layoutManager.theme = theme
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        container.lineFragmentPadding = 0
        storage.addLayoutManager(layoutManager)
        layoutManager.addTextContainer(container)

        let textView = LinkHoverTextView(frame: .zero, textContainer: container)
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 0, height: 0)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [NSView.AutoresizingMask.width]
        apply(theme, to: textView)
        let coordinator = context.coordinator
        textView.delegate = coordinator
        coordinator.textView = textView
        // 外をクリックして選択を外したら、すぐに知らせる（間引かない）。
        // 間引くと、続けてほかの段落で選んだ知らせより後に届き、そちらの色を消してしまう。
        textView.onSelectionDismissed = { [weak coordinator] in
            coordinator?.selectionHandler?.report(nil)
        }
        coordinator.selectionHandler = selectionHandler
        coordinator.linkAction = linkAction
        connect(selectionGroup, textView: textView, coordinator: coordinator)
        setText(on: textView, coordinator: coordinator)
        coordinator.measuringStorage.setAttributedString(measuring)
        coordinator.invalidateMeasurements()
        remember(in: coordinator)
        coordinator.paint(selectionMarks)
        selectionGroup?.register(coordinator)
        return textView
    }

    func updateNSView(_ textView: LinkHoverTextView, context: Context) {
        let coordinator = context.coordinator
        coordinator.selectionHandler = selectionHandler
        coordinator.linkAction = linkAction
        if coordinator.selectionGroup !== selectionGroup {
            connect(selectionGroup, textView: textView, coordinator: coordinator)
            selectionGroup?.register(coordinator)
        }
        guard needsRebuild(coordinator) else {
            coordinator.paint(selectionMarks)
            return
        }
        if onlySourceMoved(coordinator) {
            coordinator.appliedText = text
            coordinator.sourceIndex = PreviewSourceIndex(attributed)
            coordinator.paint(selectionMarks)
            selectionGroup?.refresh(coordinator)
            return
        }
        // 文字サイズが変わると角丸と余白の寸法も変わる。渡し直す。
        (textView.layoutManager as? InlineCodeLayoutManager)?.theme = theme
        apply(theme, to: textView)
        setText(on: textView, coordinator: coordinator)
        coordinator.measuringStorage.setAttributedString(measuring)
        coordinator.invalidateMeasurements()
        remember(in: coordinator)
        coordinator.paint(selectionMarks)
        selectionGroup?.refresh(coordinator)
    }

    /// 段落をまたぐ選択に加える（#020）。
    private func connect(_ group: PreviewSelectionGroup?, textView: LinkHoverTextView, coordinator: Coordinator) {
        coordinator.selectionGroup = group
        textView.selectionGroup = group
        textView.selectionMember = coordinator
    }

    /// 文字を貼る。本文との対応表も作り直す。
    private func setText(on textView: LinkHoverTextView, coordinator: Coordinator) {
        let string = attributed
        coordinator.isApplyingText = true
        textView.textStorage?.setAttributedString(string)
        coordinator.isApplyingText = false
        coordinator.sourceIndex = PreviewSourceIndex(string)
        // 前の文字に付けた色は、位置が合わなくなるので剥がしてから塗り直させる。
        textView.layoutManager?.removeTemporaryAttribute(
            .backgroundColor, forCharacterRange: NSRange(location: 0, length: string.length)
        )
        coordinator.paintedRanges = []
    }

    /// 本文の量に合わせて大きさを返す。
    ///
    /// 測定は表示用とは別のレイアウトで行う。表示側のコンテナ幅には一切触らない。
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: LinkHoverTextView, context: Context) -> CGSize? {
        let coordinator = context.coordinator

        // 折り返す幅が決まっているとき。
        if let proposed = proposal.width, proposed > 0, proposed.isFinite {
            return CGSize(width: proposed, height: coordinator.height(fitting: proposed))
        }

        // 幅が決まっていないとき（Grid の列幅を決める段階など）は、
        // 折り返さない自然な幅を返す。
        let natural = coordinator.naturalWidth
        return CGSize(width: natural, height: coordinator.height(fitting: natural))
    }

    private func apply(_ theme: MarkdownTheme, to textView: LinkHoverTextView) {
        textView.appearance = theme.appearance.platformAppearance
        textView.linkColor = theme.link
        // 既定の見た目。リンクだと分かるよう、常に下線を引く。
        textView.linkTextAttributes = [
            .foregroundColor: theme.link,
            .underlineStyle: NSUnderlineStyle.single.rawValue,
            .cursor: NSCursor.pointingHand,
        ]
    }
}

/// リンクにマウスが乗ったとき、下線を太くして反応を返す。
///
/// `NSTextView` は `.link` 属性があれば、指マークのカーソルとクリックでの
/// URL 起動を自前で面倒みてくれる。ホバーの見た目だけは自分で書く。
final class LinkHoverTextView: NSTextView {

    var linkColor: PlatformColor = .linkColor

    /// いま下線を太くしている範囲。
    private var hoveredRange: NSRange?

    // MARK: 外をクリックしたら選択を外す（#017）

    /// 自分の外をクリックして、選択を外したときに呼ぶ。編集画面に付けた色を消すのに使う。
    var onSelectionDismissed: (() -> Void)?
    private var outsideClickMonitor: Any?

    // MARK: 段落をまたいで選ぶ（#020）

    weak var selectionGroup: PreviewSelectionGroup?
    weak var selectionMember: (any PreviewSelectionMember)?

    /// ふつうのクリックとドラッグは、段落をまたげるようにこちらで追う。
    ///
    /// `NSTextView` に任せると、ドラッグはそのビューの中で止まる。
    /// リンクの上、ダブルクリック、修飾キーを押したクリックは今までどおり任せる。
    override func mouseDown(with event: NSEvent) {
        Trace.log("プレビュー: クリック リンクの上=\(isOnLink(convert(event.locationInWindow, from: nil))) 窓が前面=\(window?.isKeyWindow ?? false)")
        guard let window, let group = selectionGroup, let member = selectionMember,
              event.clickCount == 1,
              event.modifierFlags.intersection([.shift, .command, .option, .control]).isEmpty,
              !isOnLink(convert(event.locationInWindow, from: nil))
        else { return super.mouseDown(with: event) }

        window.makeFirstResponder(self)
        guard group.beginTracking(in: member, at: event.locationInWindow) else {
            return super.mouseDown(with: event)
        }
        trackSelection(from: event, in: window, group: group)
    }

    /// マウスを離すまで追う。プレビューの外へ出たら送る。
    ///
    /// マウスを止めていても送り続けるよう、一定の間隔の合図も受ける。
    private func trackSelection(from event: NSEvent, in window: NSWindow, group: PreviewSelectionGroup) {
        var lastDrag: NSEvent?
        NSEvent.startPeriodicEvents(afterDelay: 0.1, withPeriod: 0.05)
        defer { NSEvent.stopPeriodicEvents() }
        while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp, .periodic]) {
            switch next.type {
            case .leftMouseDragged:
                lastDrag = next
                autoscrollPreview(with: next)
                group.extendTracking(to: next.locationInWindow, in: window)
            case .periodic:
                guard let lastDrag else { continue }
                autoscrollPreview(with: lastDrag)
                group.extendTracking(to: window.mouseLocationOutsideOfEventStream, in: window)
            default:
                group.endTracking()
                return
            }
        }
    }

    /// プレビュー全体を送る。**いちばん外側のスクロールで送る。**
    /// 表は横に送るスクロールの中にあり、近いほうで送ると表が横に動くだけになる。
    private func autoscrollPreview(with event: NSEvent) {
        var outer = enclosingScrollView
        while let next = outer?.superview?.enclosingScrollView { outer = next }
        outer?.contentView.autoscroll(with: event)
    }

    /// その点がリンクの文字の上か。
    private func isOnLink(_ point: NSPoint) -> Bool {
        guard let index = characterIndex(onGlyphAt: point), let storage = textStorage else { return false }
        return storage.attribute(.link, at: index, effectiveRange: nil) != nil
    }

    /// その点に**実際に字があれば**、その字の位置。余白や行の右の空きなら `nil`。
    ///
    /// - Parameter point: このビューの座標。
    private func characterIndex(onGlyphAt point: NSPoint) -> Int? {
        guard let storage = textStorage, storage.length > 0, let layoutManager, let container = textContainer
        else { return nil }
        // **並べ終えてから聞く。** 並べ方が後回しのあいだは字の枠が見積もりで、
        // 開いた直後はリンクの上を押しても外れていた（#027 の確認。何か触ると効くようになる）。
        layoutManager.ensureLayout(for: container)
        // 字の枠は入れ物の座標。点（ビューの座標）から余白の分を引いて揃える。
        let origin = textContainerOrigin
        let inContainer = NSPoint(x: point.x - origin.x, y: point.y - origin.y)
        let glyph = layoutManager.glyphIndex(for: inContainer, in: container)
        let rect = layoutManager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container)
        guard rect.contains(inContainer) else { return nil }
        let index = layoutManager.characterIndexForGlyph(at: glyph)
        return index < storage.length ? index : nil
    }

    /// 段落をまたいで選んでいれば、選んだところをまとめて写す。
    override func copy(_ sender: Any?) {
        guard let text = selectionGroup?.copyText() else { return super.copy(sender) }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    /// ⌘A はプレビュー全体を選ぶ。
    override func selectAll(_ sender: Any?) {
        guard let group = selectionGroup, let member = selectionMember else { return super.selectAll(sender) }
        group.selectAll(from: member)
    }

    /// 自分の分が空でも、ほかの段落を選んでいればコピーできる。
    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(copy(_:)), selectionGroup?.hasSelection == true { return true }
        return super.validateUserInterfaceItem(item)
    }

    /// **プレビューは段落ごとに別のテキストビュー。** 余白やほかの段落をクリックしても、
    /// 選んだ段落のビューには何も届かず、選択が灰色で残り続けた。
    /// 焦点を持っているあいだだけ、窓に届くクリックを見張る。
    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became, outsideClickMonitor == nil {
            outsideClickMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
                MainActor.assumeIsolated {
                    self?.handleMouseDown(at: event.locationInWindow, in: event.window)
                }
                return event
            }
        }
        return became
    }

    /// 焦点がほかへ移ったら（編集画面やほかの段落を押した）、選択を外す。
    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned {
            stopWatchingOutsideClicks()
            dismissSelection()
        }
        return resigned
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { stopWatchingOutsideClicks() }
        super.viewWillMove(toWindow: newWindow)
    }

    private func stopWatchingOutsideClicks() {
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        outsideClickMonitor = nil
    }

    /// 窓のどこかが押された。自分の外なら選択を外す。
    ///
    /// **スクロールバーは外に数えない。** 選んだまま送って読むことがある（編集画面も外れない）。
    func handleMouseDown(at windowPoint: NSPoint, in eventWindow: NSWindow?) {
        guard let window, eventWindow === window else { return }
        // **`visibleRect` では見ない。** SwiftUI の中に置いたビューでは、自分の枠より広い範囲を返す。
        if bounds.contains(convert(windowPoint, from: nil)) { return }
        if window.contentView?.hitTest(windowPoint) is NSScroller { return }
        dismissSelection()
    }

    /// 選択を外し、外したことを知らせる。選んでいなければ何もしない。
    private func dismissSelection() {
        // 段落をまたいで選んでいれば、まとめて外す。知らせもそちらが出す。
        if let selectionGroup, selectionGroup.isActive {
            selectionGroup.clear()
            return
        }
        let selected = selectedRange()
        guard selected.length > 0 else { return }
        setSelectedRange(NSRange(location: selected.location, length: 0))
        onSelectionDismissed?()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self
        ))
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        let point = convert(event.locationInWindow, from: nil)
        updateHover(at: point)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        clearHover()
    }

    private func updateHover(at point: CGPoint) {
        guard let storage = textStorage, storage.length > 0 else { return }

        // 文字が無い余白ではリンクの見た目にしない。実際にその字の上にいるかを確かめる。
        guard let index = characterIndex(onGlyphAt: point) else { return clearHover() }

        var effective = NSRange()
        guard storage.attribute(.link, at: index, effectiveRange: &effective) != nil else {
            return clearHover()
        }
        guard effective != hoveredRange else { return }

        clearHover()
        storage.addAttribute(.underlineStyle, value: NSUnderlineStyle.thick.rawValue, range: effective)
        hoveredRange = effective
    }

    private func clearHover() {
        guard let hoveredRange, let storage = textStorage else { return }
        if NSMaxRange(hoveredRange) <= storage.length {
            storage.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: hoveredRange)
        }
        self.hoveredRange = nil
    }
}

#endif

#if canImport(AppKit)
extension TextAlignment {
    /// AppKit の行揃えへ。
    var textAlignment: NSTextAlignment {
        switch self {
        case .leading: .natural
        case .center: .center
        case .trailing: .right
        }
    }
}
#endif
