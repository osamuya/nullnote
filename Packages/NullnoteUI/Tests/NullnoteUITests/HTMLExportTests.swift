import AppKit
import Foundation
import Markdown
import Testing
@testable import NullnoteUI

@Suite("HTML の書き出し（#027）")
struct HTMLExportTests {

    func render(_ source: String, newlineStyle: NewlineStyle = .markdown) -> String {
        HTMLRenderer(newlineStyle: newlineStyle, headingIDs: HTMLExportPage.headingIDs(in: source))
            .render(Document(parsing: source))
    }

    @Test("見出しに GitHub と同じ名前を付け、文書内リンクがそのまま飛べる")
    func headingIDs() {
        let html = render("""
        # はじめに！

        [飛ぶ](#foo-bar)

        ## Foo Bar

        ## Foo Bar
        """)
        #expect(html.contains("<h1 id=\"はじめに\">はじめに！</h1>"))
        #expect(html.contains("<a href=\"#foo-bar\">飛ぶ</a>"))
        #expect(html.contains("<h2 id=\"foo-bar\">Foo Bar</h2>"))
        #expect(html.contains("<h2 id=\"foo-bar-1\">Foo Bar</h2>"))
    }

    @Test("見出しの中の強調は残す")
    func headingInline() {
        #expect(render("## **強調**した見出し").contains("<h2 id=\"強調した見出し\"><strong>強調</strong>した見出し</h2>"))
    }

    @Test("本文の < & は文字として出す")
    func escaping() {
        let html = render("a < b & c > d\n\n`<div>`\n\n```\nif a < b {}\n```")
        #expect(html.contains("<p>a &lt; b &amp; c &gt; d</p>"))
        #expect(html.contains("<code>&lt;div&gt;</code>"))
        #expect(html.contains("if a &lt; b {}"))
    }

    @Test("書いた HTML はそのまま効かせ、コメントは出さない")
    func rawHTML() {
        let html = render("<div class=\"note\">メモ</div>\n\n<!-- 下書きのメモ -->\n\n本文<!-- 途中 -->です<br>")
        #expect(html.contains("<div class=\"note\">メモ</div>"))
        #expect(!html.contains("下書きのメモ"))
        #expect(!html.contains("途中"))
        #expect(html.contains("本文です<br>"))
    }

    @Test("改行の読み方はプレビューと同じ設定に従う")
    func newlines() {
        let source = "1行目\n2行目"
        #expect(render(source, newlineStyle: .markdown).contains("<p>1行目\n2行目</p>"))
        #expect(render(source, newlineStyle: .lineBreak).contains("<p>1行目<br>\n2行目</p>"))
        let split = render(source, newlineStyle: .paragraph)
        #expect(split.contains("<p>1行目</p>"))
        #expect(split.contains("<p>2行目</p>"))
        // リストの中は段落に分けず、折り返す（D-74）。
        #expect(render("- a\n  b", newlineStyle: .paragraph).contains("a<br>\nb"))
    }

    @Test("画像は渡された場所に差し替え、置き方の指定は class にする")
    func images() {
        let renderer = HTMLRenderer(imageSource: { "data:image/png;base64,AA==#\($0)" })
        let html = renderer.render(Document(parsing: "![猫](cat.png){.center}\n\n文の中の![犬](dog.png)"))
        #expect(html.contains("<p class=\"images\"><img src=\"data:image/png;base64,AA==#cat.png\" alt=\"猫\" class=\"center\"></p>"))
        #expect(!html.contains("{.center}"))
        #expect(html.contains("<img src=\"data:image/png;base64,AA==#dog.png\" alt=\"犬\">"))
    }

    @Test("図は渡された絵に差し替え、描けなかったらコードのまま出す")
    func diagrams() {
        let source = "```mermaid\ngraph TD\nA-->B\n```"
        let drawn = HTMLRenderer(diagram: { $0 == "graph TD\nA-->B" ? "<figure>図</figure>\n" : nil })
            .render(Document(parsing: source))
        #expect(drawn == "<figure>図</figure>\n")
        let failed = HTMLRenderer().render(Document(parsing: source))
        #expect(failed.contains("<pre><code class=\"language-mermaid\">graph TD\nA--&gt;B</code></pre>"))
    }

    @Test("コードはプレビューと同じ色分けで包む")
    func codeHighlight() {
        let html = render("```swift\nlet a = \"x\" // c\n```")
        #expect(html.contains("<span class=\"kw\">let</span>"))
        #expect(html.contains("<span class=\"str\">&quot;x&quot;</span>") || html.contains("<span class=\"str\">\"x\"</span>"))
        #expect(html.contains("<span class=\"com\">// c</span>"))
    }

    @Test("表・チェックリスト・番号付きリスト")
    func blocks() {
        let html = render("""
        | a | b |
        |:-:|--:|
        | 1 | 2 |

        - [x] 済み
        - [ ] まだ

        3. 三
        """)
        #expect(html.contains("<th style=\"text-align: center\">a</th><th style=\"text-align: right\">b</th>"))
        #expect(html.contains("<td style=\"text-align: center\">1</td>"))
        #expect(html.contains("<li class=\"task\"><input type=\"checkbox\" disabled checked> <p>済み</p>\n</li>"))
        #expect(html.contains("<li class=\"task\"><input type=\"checkbox\" disabled> <p>まだ</p>\n</li>"))
        #expect(html.contains("<ol start=\"3\">"))
    }

    @Test("頁の題は最初の大見出し。無ければ代わりの名前")
    func title() {
        #expect(HTMLExportPage.title(of: "前書き\n\n## 小\n\n# 大きな題", fallback: "f") == "大きな題")
        #expect(HTMLExportPage.title(of: "## 小だけ", fallback: "ファイル名") == "ファイル名")
    }

    @Test("頁はいつもライト。開いた人の外観では切り替えない")
    func page() {
        let html = HTMLExportPage.document(title: "a < b", body: "<p>x</p>\n", palette: .sample)
        #expect(html.hasPrefix("<!DOCTYPE html>"))
        #expect(html.contains("<title>a &lt; b</title>"))
        #expect(html.contains("--background: #ffffff;"))
        #expect(html.contains("<meta name=\"color-scheme\" content=\"light\">"))
        #expect(!html.contains("prefers-color-scheme"))
    }

    @Test("書き出しの地は白、文字はテーマの黒")
    @MainActor
    func paletteIsLightOnWhite() {
        let palette = HTMLExporter.palette(.standard(appearance: .dark), in: NSAppearance(named: .aqua))
        #expect(palette.background == "#ffffff")
        #expect(palette.text == "#1c1c1e")
    }

    @Test("書き出すファイルの名前は、拡張子を .html に替えたもの")
    @MainActor
    func fileName() {
        #expect(HTMLExporter.fileName(for: URL(fileURLWithPath: "/tmp/メモ.md")) == "メモ.html")
    }
}

@Suite("HTML の書き出し：図と画像（#027）")
@MainActor
struct HTMLExporterTests {

    @Test("図を絵にして埋め込む", .timeLimit(.minutes(1)))
    func diagram() async {
        let result = await HTMLExporter.make(
            source: "# 図\n\n```mermaid\ngraph TD\nA-->B\n```\n",
            documentURL: nil,
            newlineStyle: .markdown
        )
        #expect(result.failedDiagrams == 0)
        #expect(result.html.contains("<figure class=\"diagram\"><img src=\"data:image/svg+xml;base64,"))
        #expect(!result.html.contains("prefers-color-scheme"))
        #expect(!result.html.contains("language-mermaid"))
    }

    @Test("手元の画像を読んで埋め込む。読めなければ書いた場所のまま残す")
    func images() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: folder.appendingPathComponent("a.png"))
        let document = folder.appendingPathComponent("doc.md")

        let result = await HTMLExporter.make(
            source: "![a](a.png)\n\n![b](missing.png)\n\n![c](https://example.com/c.png)",
            documentURL: document,
            newlineStyle: .markdown
        )
        #expect(result.html.contains("src=\"data:image/png;base64,iVBORw==\""))
        #expect(result.html.contains("src=\"missing.png\""))
        #expect(result.html.contains("src=\"https://example.com/c.png\""))
        #expect(result.missingImages == 1)
        #expect(result.files.isEmpty)
    }

    @Test("別ファイルで保存するときは、画像と図を横のフォルダのファイルにして指す", .timeLimit(.minutes(1)))
    func separateFiles() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let sub = folder.appendingPathComponent("sub")
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let png = Data([0x89, 0x50, 0x4E, 0x47])
        try png.write(to: folder.appendingPathComponent("a.png"))
        try Data([1]).write(to: sub.appendingPathComponent("A.png"))
        try Data([2]).write(to: folder.appendingPathComponent("写真 1.jpg"))
        let document = folder.appendingPathComponent("doc.md")

        let result = await HTMLExporter.make(
            source: """
            ![a](a.png) ![again](./a.png)

            ![other](sub/A.png)

            ![jp](<写真 1.jpg>)

            ![b](missing.png) ![c](https://example.com/c.png)

            ```mermaid
            graph TD
            A-->B
            ```
            """,
            documentURL: document,
            newlineStyle: .markdown,
            assetFolder: "レポート 1"
        )
        #expect(result.files.map(\.name) == ["diagram1.svg", "a.png", "A-2.png", "写真 1.jpg"])
        #expect(result.files.first { $0.name == "a.png" }?.data == png)
        let folderPath = "%E3%83%AC%E3%83%9D%E3%83%BC%E3%83%88%201"
        #expect(result.html.contains("<figure class=\"diagram\"><img src=\"\(folderPath)/diagram1.svg\""))
        // 同じファイルは書き方が違っても1つだけ置き、どちらもそれを指す。
        #expect(result.html.components(separatedBy: "src=\"\(folderPath)/a.png\"").count == 3)
        #expect(result.html.contains("src=\"\(folderPath)/A-2.png\""))
        #expect(result.html.contains("src=\"\(folderPath)/%E5%86%99%E7%9C%9F%201.jpg\""))
        #expect(result.html.contains("src=\"missing.png\""))
        #expect(result.html.contains("src=\"https://example.com/c.png\""))
        #expect(!result.html.contains("data:"))
        #expect(result.missingImages == 1)
        #expect(result.failedDiagrams == 0)
    }

    @Test("横のフォルダに置くものがあるか。https の画像だけなら無い")
    func hasAssets() {
        let document = URL(fileURLWithPath: "/tmp/doc.md")
        #expect(HTMLExporter.hasAssets(in: "![a](a.png)", documentURL: document))
        #expect(HTMLExporter.hasAssets(in: "```mermaid\ngraph TD\nA-->B\n```", documentURL: nil))
        #expect(!HTMLExporter.hasAssets(in: "![c](https://example.com/c.png)\n\n本文", documentURL: document))
    }

    @Test("フォルダの名前は、書き出すファイルの名前から拡張子を除いたもの")
    func assetFolderName() {
        #expect(HTMLExporter.assetFolderName(for: URL(fileURLWithPath: "/tmp/メモ.html")) == "メモ")
        #expect(HTMLExporter.assetFolderName(for: URL(fileURLWithPath: "/tmp/メモ")) == "メモ_files")
    }
}

@Suite("HTML の書き出し：横に置くファイルの名前（D-85）")
struct HTMLExportAssetNameTests {

    @Test("重なる名前は番号を足して分ける。大文字と小文字は区別しない")
    func unique() {
        var names = HTMLExportPage.AssetNames()
        #expect(names.claim("a.png") == "a.png")
        #expect(names.claim("A.PNG") == "A-2.PNG")
        #expect(names.claim("a.png") == "a-3.png")
        #expect(names.claim("README") == "README")
        #expect(names.claim("readme") == "readme-2")
        #expect(names.claim("") == "image")
    }

    @Test("頁から指す場所は、名前を符号にしてつなぐ")
    func path() {
        #expect(HTMLExportPage.assetPath(folder: "doc", file: "a b#?.png") == "doc/a%20b%23%3F.png")
    }
}

extension HTMLExportPalette {
    static let sample = HTMLExportPalette(
        background: "#ffffff", text: "#000000", heading: "#000000", marker: "#888888",
        link: "#0000ff", quote: "#666666", codeBackground: "#eeeeee",
        codeKeyword: "#800080", codeString: "#a52a2a", codeComment: "#008000", codeNumber: "#008080",
        inlineCodeText: "#000000", inlineCodeBackground: "#eeeeee", inlineCodeBorder: "#cccccc",
        tableBorder: "#cccccc", tableHeaderBackground: "#eeeeee"
    )
}
