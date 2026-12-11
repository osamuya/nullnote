import Testing
@testable import MarkdownCore

@Suite("見出しの名前（#027・GitHub と同じ決まり）")
struct HeadingSlugTests {

    @Test("英字は小文字、空白は -")
    func basic() {
        #expect(HeadingSlug.slug("foobar") == "foobar")
        #expect(HeadingSlug.slug("Foo Bar") == "foo-bar")
        #expect(HeadingSlug.slug("API v2.0") == "api-v20")
    }

    @Test("記号は消し、空白はまとめない")
    func symbols() {
        #expect(HeadingSlug.slug("A & B") == "a--b")
        #expect(HeadingSlug.slug("What's new?") == "whats-new")
        #expect(HeadingSlug.slug("snake_case-name") == "snake_case-name")
    }

    @Test("日本語は残し、全角の記号と全角空白は消す")
    func japanese() {
        #expect(HeadingSlug.slug("はじめに！") == "はじめに")
        #expect(HeadingSlug.slug("「株」の話。") == "株の話")
        #expect(HeadingSlug.slug("第1章　概要") == "第1章概要")
        #expect(HeadingSlug.slug("ＡＢＣ") == "ａｂｃ")
    }

    @Test("絵文字は消す")
    func emoji() {
        #expect(HeadingSlug.slug("🚀 Launch") == "-launch")
    }

    @Test("同じ名前には -1・-2 を付ける")
    func duplicates() {
        var slugger = HeadingSlug.Slugger()
        #expect(slugger.slug("Foo") == "foo")
        #expect(slugger.slug("foo") == "foo-1")
        #expect(slugger.slug("FOO") == "foo-2")
        #expect(slugger.slug("Bar") == "bar")
    }

    @Test("付けた名前が後の見出しとぶつかっても数を進める")
    func collision() {
        var slugger = HeadingSlug.Slugger()
        #expect(slugger.slug("a") == "a")
        #expect(slugger.slug("a") == "a-1")
        #expect(slugger.slug("a-1") == "a-1-1")
    }
}
