import Foundation
import Testing
@testable import NullnoteUI

/// プレビューで段落をまたいで選んだところを、⌘C で写す文字（#020）。
///
/// 範囲は本文の文字で書く。「ここからここまで」を本文で選び、写る文字を確かめる。
@Suite("段落をまたいだ選択のコピー")
@MainActor
struct PreviewCopyTextTests {

    let theme = MarkdownTheme.standard()

    /// 本文の `from` の頭から `to` の終わりまでを選んだときに写る文字。
    func copied(_ source: String, from: String, to: String) -> String {
        let blocks = PreviewBuilder.build(source, theme: theme)
        let ns = source as NSString
        let start = ns.range(of: from).location
        let end = NSMaxRange(ns.range(of: to, options: .backwards))
        return PreviewCopyText.text(of: NSRange(location: start, length: end - start), in: blocks, source: source)
    }

    @Test("段落のあいだは空行1つ。記法の記号は入らない")
    func paragraphs() {
        let source = "一つ目の**段落**です。\n\n二つ目の段落です。\n"
        #expect(copied(source, from: "の**段", to: "二つ目") == "の段落です。\n\n二つ目")
    }

    @Test("リストの項目は改行1つで、頭に印が付く")
    func bulletList() {
        let source = "前の段落\n\n- りんご\n- みかん\n- ぶどう\n"
        #expect(copied(source, from: "りんご", to: "ぶどう") == "• りんご\n• みかん\n• ぶどう")
    }

    @Test("項目の途中から選んだら、その項目には印を付けない")
    func listFromMiddle() {
        let source = "- りんご\n- みかん\n"
        #expect(copied(source, from: "んご", to: "みかん") == "んご\n• みかん")
    }

    @Test("番号付きのリストは番号、チェックの付いた項目は箱")
    func orderedAndTasks() {
        #expect(copied("3. 一\n4. 二\n", from: "一", to: "二") == "3. 一\n4. 二")
        #expect(copied("- [ ] まだ\n- [x] 済み\n", from: "まだ", to: "済み") == "☐ まだ\n☑ 済み")
    }

    @Test("入れ子のリストは1段ごとに空白4つ下げる")
    func nestedList() {
        let source = "- 親\n    - 子\n- 次\n"
        #expect(copied(source, from: "親", to: "次") == "• 親\n    • 子\n• 次")
    }

    @Test("段落からリストへ。リストの前は空行1つ")
    func paragraphToList() {
        let source = "はじめに\n\n- 項目\n"
        #expect(copied(source, from: "はじめに", to: "項目") == "はじめに\n\n• 項目")
    }

    @Test("表はマスをタブ、行を改行でつなぐ")
    func table() {
        let source = "| 名前 | 値 |\n| --- | --- |\n| 甲 | 1 |\n| 乙 | 2 |\n"
        #expect(copied(source, from: "名前", to: "2") == "名前\t値\n甲\t1\n乙\t2")
    }

    @Test("範囲に入ったコードブロックは中身を丸ごと入れる")
    func codeBlock() {
        let source = "前\n\n```swift\nlet a = 1\n```\n\n後\n"
        #expect(copied(source, from: "前", to: "後") == "前\n\nlet a = 1\n\n後")
    }

    @Test("見出しから本文へ")
    func heading() {
        let source = "# 見出し\n\n本文\n"
        #expect(copied(source, from: "見出し", to: "本文") == "見出し\n\n本文")
    }
}
