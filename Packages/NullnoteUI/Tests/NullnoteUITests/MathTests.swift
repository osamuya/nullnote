import AppKit
import Foundation
import Testing
@testable import NullnoteUI

@Suite("数式：書き方を読む（#031）")
struct MathSourceTests {

    @Test("`$$` だけの行で挟んだところを数式の囲みにする。行の数は変えない")
    func fences() {
        let source = "前\n\n$$\n\\frac{1}{2}\n$$\n\n後"
        let prepared = MathSource.prepare(source)
        #expect(prepared.source == "前\n\n```math\n\\frac{1}{2}\n```\n\n後")
        #expect(prepared.source.components(separatedBy: "\n").count == source.components(separatedBy: "\n").count)
        #expect(prepared.singleLine.isEmpty)
    }

    @Test("引用とリストの中の `$$` も読む")
    func containers() {
        #expect(MathSource.prepare("> $$\n> a\n> $$").source == "> ```math\n> a\n> ```")
        #expect(MathSource.prepare("- 項目\n\n  $$\n  a\n  $$").source == "- 項目\n\n  ```math\n  a\n  ```")
    }

    @Test("コードの囲みの中の `$$` と、閉じていない `$$` は書き換えない")
    func untouched() {
        let code = "```\n$$\na\n$$\n```"
        #expect(MathSource.prepare(code).source == code)
        let open = "$$\na\n\n本文"
        #expect(MathSource.prepare(open).source == open)
        #expect(MathSource.prepare("値段は $$5 と $$10").singleLine.isEmpty)
    }

    @Test("1行の `$$ … $$` は、行番号と数式を渡す")
    func singleLine() {
        let prepared = MathSource.prepare("本文\n\n$$ x^2 $$\n\n> $$\\{a\\}$$")
        #expect(prepared.singleLine == [3: "x^2", 5: "\\{a\\}"])
        #expect(prepared.source == "本文\n\n$$ x^2 $$\n\n> $$\\{a\\}$$")
    }
}

@Suite("数式：プレビュー（#031）")
struct MathPreviewTests {

    private func formulas(_ source: String, newlineStyle: NewlineStyle = .markdown) -> [String] {
        func collect(_ blocks: [PreviewBlock]) -> [String] {
            blocks.flatMap { block -> [String] in
                switch block.content {
                case .math(let tex, _): [tex]
                case .quote(let inner): collect(inner)
                case .list(let list): list.items.flatMap { collect($0.blocks) }
                default: []
                }
            }
        }
        return collect(PreviewBuilder.build(source, theme: .standard(), newlineStyle: newlineStyle))
    }

    @Test("書いたとおりの文字で数式にする。バックスラッシュも `_` `*` もそのまま")
    func raw() {
        #expect(formulas("$$\n\\{a_1 * b_2\\} \\\\ c\n$$") == ["\\{a_1 * b_2\\} \\\\ c"])
        #expect(formulas("```math\n\\sqrt{2}\n```") == ["\\sqrt{2}"])
        #expect(formulas("$$ \\{x\\} $$") == ["\\{x\\}"])
    }

    @Test("引用とリストの中でも数式にする")
    func nested() {
        #expect(formulas("> $$\n> E = mc^2\n> $$") == ["E = mc^2"])
        #expect(formulas("- 項目\n\n  $$\n  a^2\n  $$") == ["a^2"])
    }

    @Test("文の途中に書いた 1行の `$$ … $$` は数式にしない。改行で段落を分けるときはその行だけで数式")
    func singleLineInParagraph() {
        let source = "黄金比は\n$$ \\varphi $$\nである"
        #expect(formulas(source).isEmpty)
        #expect(formulas(source, newlineStyle: .paragraph) == ["\\varphi"])
    }

    @Test("数式の後ろの行番号がずれない")
    func lines() {
        let blocks = PreviewBuilder.build("$$\na\n$$\n\n# 見出し", theme: .standard())
        #expect(blocks.map(\.sourceLine) == [1, 5])
    }
}

@Suite("数式：描く（#031）")
@MainActor
struct MathRendererTests {

    @Test("MathJax で SVG にし、絵にできる", .timeLimit(.minutes(1)))
    func draws() async {
        for tex in ["\\varphi = \\frac{1 + \\sqrt{5}}{2}", "\\mathbb{R} \\mathfrak{g} \\mathcal{L}",
                    "\\begin{pmatrix} a & b \\\\ c & d \\end{pmatrix}", "\\text{面積} = \\pi r^2", "\\ce{H2O}"] {
            guard case .drawn(let math) = await MathRenderer.shared.render(tex) else {
                Issue.record("描けない: \(tex)")
                continue
            }
            #expect(math.svg.hasPrefix("<svg"))
            #expect(math.width > 0 && math.height > 0)
            #expect(MathRenderer.shared.image(of: tex) != nil)
        }
    }

    @Test("書き間違いと知らない命令は、理由を返す", .timeLimit(.minutes(1)))
    func failures() async {
        #expect(await MathRenderer.shared.render("\\frac{1}{") == .failed("Missing close brace"))
        guard case .failed(let reason) = await MathRenderer.shared.render("\\undefinedcommand x") else {
            Issue.record("知らない命令が描けてしまった")
            return
        }
        #expect(reason.contains("undefinedcommand"))
        // 書き間違いのあとも、次の数式は描ける。
        guard case .drawn = await MathRenderer.shared.render("x^2") else {
            Issue.record("書き間違いのあとで描けない")
            return
        }
    }

    @Test("同時に頼んでも、どれも描ける", .timeLimit(.minutes(1)))
    func concurrent() async {
        let tasks = (0..<30).map { index in
            Task { await MathRenderer.shared.render("\\sum_{k=1}^{\(index)} k") }
        }
        var outcomes: [MathRenderer.Outcome] = []
        for task in tasks { outcomes.append(await task.value) }
        #expect(outcomes.count == 30)
        #expect(outcomes.allSatisfy { if case .drawn = $0 { true } else { false } })
    }
}

@Suite("数式：HTML の書き出し（#031）")
@MainActor
struct MathExportTests {

    @Test("数式を絵にして埋め込み、描けないものはコードのまま残す", .timeLimit(.minutes(1)))
    func embedded() async {
        let result = await HTMLExporter.make(
            source: "$$\n\\frac{a}{b}\n$$\n\n$$ x^2 $$\n\n```math\n\\frac{1}{\n```\n",
            documentURL: nil,
            newlineStyle: .markdown
        )
        #expect(result.failedMath == 1)
        #expect(result.html.components(separatedBy: "<figure class=\"math\"><img src=\"data:image/svg+xml;base64,").count == 3)
        #expect(result.html.contains("alt=\"\\frac{a}{b}\""))
        #expect(result.html.contains("alt=\"x^2\""))
        #expect(result.html.contains("<code class=\"language-math\">\\frac{1}{</code>"))
    }

    @Test("別ファイルのときは math1.svg から置く。色は本文の色", .timeLimit(.minutes(1)))
    func separate() async throws {
        let result = await HTMLExporter.make(
            source: "```math\na\n```\n\n```math\nb\n```\n\n```math\na\n```\n",
            documentURL: nil,
            newlineStyle: .markdown,
            assetFolder: "doc"
        )
        #expect(result.files.map(\.name) == ["math1.svg", "math2.svg"])
        #expect(result.html.contains("src=\"doc/math1.svg\""))
        let svg = try #require(result.files.first.flatMap { String(data: $0.data, encoding: .utf8) })
        #expect(!svg.contains("currentColor"))
        #expect(HTMLExporter.hasAssets(in: "$$ a $$", documentURL: nil))
    }
}
