import AppKit
import Foundation
import PDFKit
import Testing
@testable import NullnoteUI

@Suite("PDF の書き出し（#028）")
@MainActor
struct PDFExportTests {

    @Test("用紙ごとに頁を分け、文字は文字のまま入る", .timeLimit(.minutes(1)))
    func paginated() async throws {
        let paragraphs = (1...120).map { "段落 \($0) の本文です。" }.joined(separator: "\n\n")
        let result = await HTMLExporter.make(
            source: "# PDF の見本\n\n[外のリンク](https://example.com/)\n\n\(paragraphs)\n\n```mermaid\ngraph TD\nA-->B\n```\n",
            documentURL: nil,
            newlineStyle: .markdown
        )
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        defer { try? FileManager.default.removeItem(at: url) }

        let a4 = CGSize(width: 595, height: 842)
        try await PDFExporter.write(html: result.html, to: url, paperSize: a4)

        let pdf = try #require(PDFDocument(url: url))
        #expect(pdf.pageCount > 1)
        let page = try #require(pdf.page(at: 0))
        let size = page.bounds(for: .mediaBox).size
        #expect(abs(size.width - a4.width) < 1 && abs(size.height - a4.height) < 1)
        let text = pdf.string ?? ""
        #expect(text.contains("PDF の見本"))
        #expect(text.contains("段落 120 の本文です。"))
        // リンクは押せる形で残る。
        let links = page.annotations.compactMap { $0.url?.absoluteString }
        #expect(links.contains("https://example.com/"))
    }

    @Test("見出しだけが頁の終わりに残らない。コードは頁の幅で折り返す", .timeLimit(.minutes(1)))
    func keepsHeadingWithNext() async throws {
        // 1行の段落を1〜3個ずつ置き、頁の切れ目が見出しの直後に来る形をいくつも作る。
        // 見出しの印刷用の指定を外すと、ここで失敗する（確かめ済み）。
        let sections = (1...80).map { index in
            "## 見出し\(index)\n\n本文\(index)" + String(repeating: "\n\n本文", count: index % 3)
        }.joined(separator: "\n\n")
        let longLine = "let value = " + String(repeating: "abcdefghij", count: 30)
        let result = await HTMLExporter.make(
            source: sections + "\n\n```swift\n\(longLine)\n```\n",
            documentURL: nil,
            newlineStyle: .markdown
        )
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        try await PDFExporter.write(html: result.html, to: url, paperSize: CGSize(width: 595, height: 842))

        let pdf = try #require(PDFDocument(url: url))
        #expect(pdf.pageCount > 1)
        for index in 0..<pdf.pageCount {
            let lines = (pdf.page(at: index)?.string ?? "")
                .split(whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            #expect(lines.last?.hasPrefix("見出し") != true, "\(index + 1) 頁目が見出しで終わっている")
        }
        // 長い行は切れずに、終わりの文字まで入っている。
        let text = (pdf.string ?? "").replacingOccurrences(of: "\n", with: "")
        #expect(text.contains(String(repeating: "abcdefghij", count: 30)))
    }

    @Test("文書内リンクは PDF の中の見出しへ飛ぶ。行き先が無ければ外す", .timeLimit(.minutes(1)))
    func headingLinks() async throws {
        let body = (1...60).map { "段落\($0)" }.joined(separator: "\n\n")
        let source = "[終わりへ](#終わり) [二つめへ](#まとめ-1) [無い](#無い見出し) [外](https://example.com/) [英数字へ](#ending)\n\n## まとめ\n\n\(body)\n\n## 終わり\n\n本文\n\n## まとめ\n\n本文\n\n## Ending\n\n本文"
        let result = await HTMLExporter.make(source: source, documentURL: nil, newlineStyle: .markdown)
        #expect(result.headings.map(\.id) == ["まとめ", "終わり", "まとめ-1", "ending"])
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        try await PDFExporter.write(html: result.html, headings: result.headings, to: url, paperSize: CGSize(width: 595, height: 842))

        let pdf = try #require(PDFDocument(url: url))
        #expect(pdf.pageCount > 1)
        let annotations = try #require(pdf.page(at: 0)).annotations
        // 空の頁を開くリンクは残らない。
        #expect(!annotations.contains { $0.url?.scheme == "about" })
        let targets = annotations.compactMap { $0.destination?.page ?? ($0.action as? PDFActionGoTo)?.destination.page }.map { pdf.index(for: $0) }
        // 3つとも最後の頁の見出しへ飛ぶ（同じ題の2つめの見出しは、2つめの場所を指す）。
        // 英数字の見出しへのリンクは WebKit が正しく作ったもので、写し直しても落ちない。
        #expect(targets == [pdf.pageCount - 1, pdf.pageCount - 1, pdf.pageCount - 1])
        // 頁を写し直しても、外へのリンクと文字は残る。
        #expect(annotations.compactMap { $0.url?.absoluteString } == ["https://example.com/"])
        #expect((pdf.string ?? "").contains("段落60"))
    }

    /// 見た目を目で確かめるための書き出し。`NULLNOTE_PDF_PREVIEW` に置き場所を入れたときだけ動く。
    @Test("見本を PDF にして頁の絵を書き出す", .timeLimit(.minutes(1)))
    func preview() async throws {
        guard let folder = ProcessInfo.processInfo.environment["NULLNOTE_PDF_PREVIEW"] else { return }
        let sample = URL(fileURLWithPath: folder).appendingPathComponent("sample.md")
        let source = try String(contentsOf: sample, encoding: .utf8)
        let result = await HTMLExporter.make(source: source, documentURL: sample, newlineStyle: .markdown)
        let url = URL(fileURLWithPath: folder).appendingPathComponent("out.pdf")
        try await PDFExporter.write(html: result.html, to: url, paperSize: CGSize(width: 595, height: 842))
        let pdf = try #require(PDFDocument(url: url))
        for index in 0..<pdf.pageCount {
            let image = pdf.page(at: index)!.thumbnail(of: CGSize(width: 900, height: 1270), for: .mediaBox)
            let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
            try rep.representation(using: .png, properties: [:])!
                .write(to: URL(fileURLWithPath: folder).appendingPathComponent("page\(index + 1).png"))
        }
    }
}
