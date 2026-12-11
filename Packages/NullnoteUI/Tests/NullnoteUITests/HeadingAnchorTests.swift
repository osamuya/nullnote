import Testing
@testable import NullnoteUI

@Suite("文書内リンクの行き先の見出し（#027）")
struct HeadingAnchorTests {

    let source = """
    # Nullnote

    ## Foo Bar

    本文。[飛ぶ](#はじめに)

    ## はじめに！

    ### **強調**した見出し

    ## Foo Bar

    ```
    ## コードの中は見出しではない
    ```
    """

    @Test("GitHub と同じ名前で見出しの行を返す")
    func basic() {
        #expect(HeadingAnchor.line(for: "nullnote", in: source) == 1)
        #expect(HeadingAnchor.line(for: "foo-bar", in: source) == 3)
        #expect(HeadingAnchor.line(for: "はじめに", in: source) == 7)
        #expect(HeadingAnchor.line(for: "強調した見出し", in: source) == 9)
    }

    @Test("同じ見出しの2つ目は -1")
    func duplicate() {
        #expect(HeadingAnchor.line(for: "foo-bar-1", in: source) == 11)
    }

    @Test("見出しをそのまま書いても拾う")
    func loose() {
        #expect(HeadingAnchor.line(for: "Foo Bar", in: source) == 3)
        #expect(HeadingAnchor.line(for: "はじめに！", in: source) == 7)
    }

    @Test("無い見出しとコードの中は nil")
    func missing() {
        #expect(HeadingAnchor.line(for: "おわりに", in: source) == nil)
        #expect(HeadingAnchor.line(for: "コードの中は見出しではない", in: source) == nil)
    }
}
