#if canImport(AppKit)
import AppKit
import MarkdownCore
import Testing
@testable import NullnoteUI

/// 本文とプレビューの文字の対応（#M0045）。
///
/// プレビューで選んだところを本文の範囲に、本文で選んだところをプレビューの範囲に
/// 写せるかを確かめる。範囲は文字で書いて、文字で確かめる。
@Suite("本文とプレビューの文字の対応")
@MainActor
struct SourceMapTests {

    let theme = MarkdownTheme.standard()

    /// 本文を組み、`blockIndex` 番目のブロックの文字（テキストビューに載るもの）を返す。
    func preview(_ source: String, block blockIndex: Int = 0) -> NSAttributedString {
        let blocks = PreviewBuilder.build(source, theme: theme)
        guard blockIndex < blocks.count else { return NSAttributedString() }
        let text: AttributedString
        switch blocks[blockIndex].content {
        case .paragraph(let value), .heading(_, let value): text = value
        default: return NSAttributedString()
        }
        return PreviewAttributes.make(from: text, theme: theme, baseFont: theme.bodyFont, baseColor: theme.text)
    }

    /// プレビューで `selected` を選んだとき、本文のどこになるか。
    func sourceText(selecting selected: String, in source: String, block: Int = 0) -> String? {
        let shown = preview(source, block: block)
        let range = (shown.string as NSString).range(of: selected)
        guard range.location != NSNotFound,
              let mapped = PreviewSourceIndex(shown).sourceRange(forPreview: range)
        else { return nil }
        return (source as NSString).substring(with: mapped)
    }

    /// 本文で `selected` を選んだとき、プレビューのどこに色が付くか。
    func previewText(selecting selected: String, in source: String, block: Int = 0) -> [String] {
        let shown = preview(source, block: block)
        let range = (source as NSString).range(of: selected)
        return PreviewSourceIndex(shown).previewRanges(forSource: [range]).map {
            (shown.string as NSString).substring(with: $0)
                .replacingOccurrences(of: PreviewAttributes.leadingSpacer, with: "")
        }
    }

    // MARK: - プレビュー → 本文

    @Test("ただの文字は、そのまま本文の同じ文字になる")
    func plain() {
        #expect(sourceText(selecting: "表示回数", in: "従来の表示回数に近い") == "表示回数")
    }

    @Test("太字の中を選ぶと、記号の内側だけになる")
    func insideStrong() {
        #expect(sourceText(selecting: "大雑把な", in: "かつての**大雑把な**アクセス数") == "大雑把な")
    }

    @Test("記号をまたいで選ぶと、本文では記号も含めて一続きになる")
    func acrossMarkers() {
        #expect(sourceText(selecting: "通太", in: "普通**太字**です") == "通**太")
    }

    @Test("インラインコードは、頭の幅ゼロの文字を数えない")
    func inlineCode() {
        #expect(sourceText(selecting: "_ga", in: "Cookie には `_ga` という値") == "_ga")
    }

    @Test("リンクは見えている文字だけが対応する")
    func link() {
        #expect(sourceText(selecting: "公式", in: "詳しくは[公式の説明](https://example.com)へ") == "公式")
    }

    @Test("見出しは # を数えない。前の行が日本語でもずれない")
    func headingAfterJapanese() {
        let source = "かつての大雑把なアクセス数\n\n## では、どのように解釈するのか？\n"
        #expect(sourceText(selecting: "どのように", in: source, block: 1) == "どのように")
    }

    @Test("絵文字（UTF-16 で2つ分）のあとでもずれない")
    func afterSurrogatePair() {
        #expect(sourceText(selecting: "あいう", in: "😀 と **あいう** と") == "あいう")
    }

    @Test("逃がし文字の前後は、1文字ずつ対応する（#010）")
    func aroundEscape() {
        // `\*` は本文で2文字、プレビューで1文字。違うのは `\` だけ。
        #expect(sourceText(selecting: "b", in: "a\\*b") == "b")
        #expect(sourceText(selecting: "*1", in: "神道指令[\\*1]でこの体制") == "*1")
        #expect(sourceText(selecting: "体制", in: "神道指令[\\*1]でこの体制") == "体制")
    }

    @Test("改行の記法（行末の空白2つ）の前の行も、1文字ずつ対応する（#010）")
    func beforeHardBreak() {
        // 本文の範囲には行末の空白が入るが、プレビューの文字には入らない。
        let source = "四柱推命に興味を持ったのです。  \n次の行"
        #expect(sourceText(selecting: "興味", in: source) == "興味")
        #expect(previewText(selecting: "興味", in: source) == ["興味"])
    }

    @Test("... が … になっても、前後は1文字ずつ対応する（#010）")
    func aroundEllipsis() {
        let source = "西洋でいうところのA, B, C...に近いもの"
        #expect(previewText(selecting: "近い", in: source) == ["近い"])
        #expect(sourceText(selecting: "ところ", in: source) == "ところ")
    }

    // MARK: - 本文 → プレビュー

    @Test("本文で記号ごと選んでも、プレビューでは文字だけに色が付く")
    func strongToPreview() {
        #expect(previewText(selecting: "**大雑把な**", in: "かつての**大雑把な**アクセス数") == ["大雑把な"])
    }

    @Test("記号をまたいだ選択は、プレビューで一続きに色が付く")
    func acrossToPreview() {
        #expect(previewText(selecting: "通**太", in: "普通**太字**です") == ["通太"])
    }

    @Test("インラインコードの中を選ぶと、プレビューの同じ文字に色が付く")
    func codeToPreview() {
        #expect(previewText(selecting: "_ga", in: "Cookie には `_ga` という値") == ["_ga"])
    }

    @Test("ほかの段落を選んでも、この段落には色が付かない")
    func otherBlock() {
        let source = "一つ目の段落\n\n二つ目の段落\n"
        #expect(previewText(selecting: "二つ目", in: source, block: 0).isEmpty)
        #expect(previewText(selecting: "二つ目", in: source, block: 1) == ["二つ目"])
    }

    @Test("段落をまたいだ選択は、それぞれの段落の中だけに色が付く")
    func acrossBlocks() {
        let source = "一つ目の段落\n\n二つ目の段落\n"
        #expect(previewText(selecting: "段落\n\n二つ目", in: source, block: 0) == ["段落"])
        #expect(previewText(selecting: "段落\n\n二つ目", in: source, block: 1) == ["二つ目"])
    }

    @Test("合流の印のあとの段落も、本文の位置でずれない")
    func afterConflictMarkers() {
        let source = """
        前
        \(ThreeWayMerge.ourMarker)
        こちら
        \(ThreeWayMerge.separator)
        あちら
        \(ThreeWayMerge.theirMarker)
        印のあとの段落
        """
        let blocks = PreviewBuilder.build(source, theme: theme)
        guard let last = blocks.last, case .paragraph(let text) = last.content else {
            Issue.record("最後の段落が無い"); return
        }
        let shown = PreviewAttributes.make(from: text, theme: theme, baseFont: theme.bodyFont, baseColor: theme.text)
        let range = (shown.string as NSString).range(of: "あとの")
        let mapped = PreviewSourceIndex(shown).sourceRange(forPreview: range)
        #expect(mapped.map { (source as NSString).substring(with: $0) } == "あとの")
    }

    // MARK: - 突き合わせ

    @Test("分けた文字をつなげると、プレビューの文字に戻る")
    func piecesRebuildRendered() {
        let cases = [("a\\*b", "a*b"), ("あ...い  ", "あ…い"), ("&amp;x", "&x"), ("全然違う", "xyz")]
        for (source, rendered) in cases {
            let pieces = SourceAlignment.pieces(source: source, start: 10, rendered: rendered)
            #expect(pieces.map(\.rendered).joined() == rendered)
            for piece in pieces {
                #expect(piece.span.start >= 10 && piece.span.end <= 10 + source.utf16.count)
                #expect(piece.span.end > piece.span.start)
            }
        }
    }

    // MARK: - 行と列

    @Test("列は UTF-8 のバイト数で数えられている")
    func utf8Columns() {
        let converter = SourcePositionConverter("あいう\nかきく")
        // 「き」は2行目の4バイト目から（「か」が3バイト）。
        #expect(converter.offset(line: 2, column: 4) == 5)
        #expect(converter.offset(line: 1, column: 1) == 0)
        #expect(converter.offset(line: 3, column: 1) == nil)
    }

    @Test("文字のあいだの位置を本文の位置に直す。インラインコードの頭の幅ゼロの文字は本文の始まりに寄せる（#020）")
    func previewLocationToSource() {
        let source = "前の **太字** と `code` まで"
        let shown = preview(source)
        let index = PreviewSourceIndex(shown)
        let ns = source as NSString
        let text = shown.string as NSString
        // 太字の「字」の前。
        #expect(index.sourceOffset(forPreviewLocation: text.range(of: "字").location) == ns.range(of: "字").location)
        // 札の頭（幅ゼロの文字の前）は、本文の `code` の始まり。
        let badge = text.range(of: "code").location - 1
        #expect(index.sourceOffset(forPreviewLocation: badge) == ns.range(of: "code").location)
        // 文字の終わり。
        #expect(index.sourceOffset(forPreviewLocation: text.length) == ns.length)
    }
}
#endif
