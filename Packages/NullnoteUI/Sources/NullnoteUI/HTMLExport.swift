import Foundation
import Markdown
import MarkdownCore

// 文書を1つの HTML ファイルに書き出す（#027。判断の記録は D-84）。
//
// このファイルは**画面にも OS にも頼らない**部分。Markdown を HTML の文字に直し、
// 見た目の指定（CSS）を添えて1枚の頁にする。図の絵と画像の中身は、
// 呼ぶ側（`HTMLExporter`）が用意して渡す。
//
// swift-markdown の `HTMLFormatter` は使わない。本文の `<` や `&` を
// そのまま出してしまい（エスケープしない）、見出しに名前（id）も付かないため。

/// Markdown を HTML の本文（`<body>` の中身）に直す。
struct HTMLRenderer {

    /// 普通の改行をどう読むか。プレビューと同じ設定を使う（D-33・D-74）。
    var newlineStyle: NewlineStyle = .markdown
    /// 見出しの行（1 始まり）と、付ける名前（`HeadingSlug`）。
    var headingIDs: [Int: String] = [:]
    /// 画像に書かれた場所を、`src` に入れる値に直す。埋め込めたら `data:` の URL。
    var imageSource: (String) -> String = { $0 }
    /// mermaid の図の中身から、図として置く HTML を返す。描けなかったら `nil`（コードのまま出す）。
    var diagram: (String) -> String? = { _ in nil }
    /// 数式から、絵として置く HTML を返す。描けなかったら `nil`（コードのまま出す。#031）。
    var math: (String) -> String? = { _ in nil }
    /// 1行で `$$ … $$` と書いた行（1 始まり）と、その数式（`MathSource`）。
    var singleLineMath: [Int: String] = [:]

    func render(_ document: Document) -> String {
        var html = ""
        for child in document.children {
            if let paragraph = child as? Paragraph, newlineStyle == .paragraph {
                // 「改行で段落を分ける」は文書の一番外だけ（D-74）。
                html += paragraphSplittingLines(paragraph)
            } else {
                html += block(child)
            }
        }
        return html
    }

    // MARK: - ブロック

    private func block(_ markup: Markup) -> String {
        switch markup {
        case let paragraph as Paragraph:
            if let range = paragraph.range, range.lowerBound.line == range.upperBound.line,
               let figure = mathFigure(onLineOf: Array(paragraph.children)) {
                return figure
            }
            return self.paragraph(Array(paragraph.children))

        case let heading as Heading:
            let level = min(max(heading.level, 1), 6)
            let id = heading.range.flatMap { headingIDs[$0.lowerBound.line] }
                .map { " id=\"\(Self.attribute($0))\"" } ?? ""
            return "<h\(level)\(id)>\(inlines(heading.children))</h\(level)>\n"

        case let quote as BlockQuote:
            return "<blockquote>\n\(quote.children.map(block).joined())</blockquote>\n"

        case let list as UnorderedList:
            return "<ul>\n\(Array(list.listItems).map(listItem).joined())</ul>\n"

        case let list as OrderedList:
            let start = list.startIndex == 1 ? "" : " start=\"\(list.startIndex)\""
            return "<ol\(start)>\n\(Array(list.listItems).map(listItem).joined())</ol>\n"

        case let code as CodeBlock:
            return codeBlock(code)

        case let html as HTMLBlock:
            // コメントは出さない。プレビューと同じく、下書きのメモが外へ出ないようにする。
            // それ以外の HTML は**書いたとおりに効かせる**（書き出しの意味がそこにある）。
            return Self.isComment(html.rawHTML) ? "" : html.rawHTML

        case is ThematicBreak:
            return "<hr>\n"

        case let table as Markdown.Table:
            return self.table(table)

        default:
            return markup.children.map(block).joined()
        }
    }

    private func listItem(_ item: ListItem) -> String {
        let body = item.children.map(block).joined()
        guard let checkbox = item.checkbox else { return "<li>\(body)</li>\n" }
        let checked = checkbox == .checked ? " checked" : ""
        return "<li class=\"task\"><input type=\"checkbox\" disabled\(checked)> \(body)</li>\n"
    }

    /// 段落。プレビューと同じく、画像だけのかたまりは絵の並びとして別に置く（D-76）。
    private func paragraph(_ children: [Markup]) -> String {
        PreviewBuilder.pieces(of: children).map { piece -> String in
            switch piece {
            case let .text(markups):
                return "<p>\(inlines(markups))</p>\n"
            case let .images(images):
                let tags = images.map { image(image: $0.image, layout: $0.layout) }
                return "<p class=\"images\">\(tags.joined(separator: "\n"))</p>\n"
            }
        }.joined()
    }

    /// 「改行で段落を分ける」とき、行ごとに段落にする。画像だけの段落は分けない（D-27）。
    private func paragraphSplittingLines(_ paragraph: Paragraph) -> String {
        let children = Array(paragraph.children)
        if PreviewBuilder.isImagesOnly(children) { return self.paragraph(children) }
        var lines: [[Markup]] = [[]]
        for child in children {
            if child is SoftBreak || child is LineBreak {
                lines.append([])
            } else {
                lines[lines.count - 1].append(child)
            }
        }
        return lines.filter { !$0.isEmpty }.map { mathFigure(onLineOf: $0) ?? self.paragraph($0) }.joined()
    }

    /// 1行ぶんのノードが `$$ … $$` の行なら、数式の絵。
    private func mathFigure(onLineOf nodes: [Markup]) -> String? {
        guard let line = nodes.first?.range?.lowerBound.line, let tex = singleLineMath[line] else { return nil }
        return math(tex) ?? "<pre><code class=\"language-math\">\(Self.escaped(tex))</code></pre>\n"
    }

    private func codeBlock(_ code: CodeBlock) -> String {
        let language = code.language?
            .split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true).first
            .map(String.init)
        let text = code.code.hasSuffix("\n") ? String(code.code.dropLast()) : code.code
        if language?.lowercased() == "mermaid", let figure = diagram(text) {
            return figure
        }
        if MathSource.isMath(language: language),
           let figure = math(text.trimmingCharacters(in: .whitespacesAndNewlines)) {
            return figure
        }
        let className = language.map { " class=\"language-\(Self.attribute($0))\"" } ?? ""
        return "<pre><code\(className)>\(Self.highlighted(text, language: language))</code></pre>\n"
    }

    private func table(_ table: Markdown.Table) -> String {
        let alignments = table.columnAlignments
        func cells(_ row: Markup, tag: String) -> String {
            row.children.enumerated().map { index, cell -> String in
                guard let cell = cell as? Markdown.Table.Cell, cell.colspan > 0, cell.rowspan > 0 else { return "" }
                var attributes = ""
                if index < alignments.count, let alignment = alignments[index] {
                    let value: String = switch alignment {
                    case .left: "left"
                    case .center: "center"
                    case .right: "right"
                    }
                    attributes += " style=\"text-align: \(value)\""
                }
                if cell.colspan > 1 { attributes += " colspan=\"\(cell.colspan)\"" }
                if cell.rowspan > 1 { attributes += " rowspan=\"\(cell.rowspan)\"" }
                return "<\(tag)\(attributes)>\(inlines(cell.children))</\(tag)>"
            }.joined()
        }
        var html = "<table>\n<thead>\n<tr>\(cells(table.head, tag: "th"))</tr>\n</thead>\n"
        let rows = Array(table.body.rows)
        if !rows.isEmpty {
            html += "<tbody>\n"
            html += rows.map { "<tr>\(cells($0, tag: "td"))</tr>\n" }.joined()
            html += "</tbody>\n"
        }
        return html + "</table>\n"
    }

    // MARK: - インライン

    private func inlines<S: Sequence>(_ children: S) -> String where S.Element == Markup {
        children.map(inline).joined()
    }

    private func inline(_ markup: Markup) -> String {
        switch markup {
        case let text as Markdown.Text:
            return Self.escaped(text.string)
        case let emphasis as Emphasis:
            return "<em>\(inlines(emphasis.children))</em>"
        case let strong as Strong:
            return "<strong>\(inlines(strong.children))</strong>"
        case let strike as Strikethrough:
            return "<del>\(inlines(strike.children))</del>"
        case let code as InlineCode:
            return "<code>\(Self.escaped(code.code))</code>"
        case let link as Markdown.Link:
            let href = link.destination.map { " href=\"\(Self.attribute($0))\"" } ?? ""
            let title = link.title.map { " title=\"\(Self.attribute($0))\"" } ?? ""
            return "<a\(href)\(title)>\(inlines(link.children))</a>"
        case let image as Markdown.Image:
            return self.image(image: image, layout: .normal)
        case let html as InlineHTML:
            return Self.isComment(html.rawHTML) ? "" : html.rawHTML
        case is SoftBreak:
            // 「Markdown どおり」は前の行につなげる。ほかの2つは段落の中で折り返す。
            return newlineStyle == .markdown ? "\n" : "<br>\n"
        case is LineBreak:
            return "<br>\n"
        default:
            return markup.childCount > 0 ? inlines(markup.children) : Self.escaped(markup.format())
        }
    }

    private func image(image: Markdown.Image, layout: PreviewImageLayout) -> String {
        var html = "<img"
        if let source = image.source, !source.isEmpty {
            html += " src=\"\(Self.attribute(imageSource(source)))\""
        }
        html += " alt=\"\(Self.attribute(image.plainText))\""
        if let title = image.title, !title.isEmpty {
            html += " title=\"\(Self.attribute(title))\""
        }
        switch layout {
        case .center: html += " class=\"center\""
        case .thumbnail: html += " class=\"thumbnail\""
        case .normal, .fitted: break
        }
        return html + ">"
    }

    // MARK: - 文字の扱い

    /// 本文の文字。`&` `<` `>` を文字として見せる。
    static func escaped(_ text: String) -> String {
        var result = ""
        result.reserveCapacity(text.utf8.count)
        for character in text {
            switch character {
            case "&": result += "&amp;"
            case "<": result += "&lt;"
            case ">": result += "&gt;"
            default: result.append(character)
            }
        }
        return result
    }

    /// 属性の値（`"…"` の中）。
    static func attribute(_ text: String) -> String {
        escaped(text).replacingOccurrences(of: "\"", with: "&quot;")
    }

    static func isComment(_ rawHTML: String) -> Bool {
        let trimmed = rawHTML.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.hasPrefix("<!--") && trimmed.hasSuffix("-->")
    }

    /// コードの色分け。プレビューと同じ `CodeSyntax` で、種類ごとに `<span class>` で包む。
    static func highlighted(_ code: String, language: String?) -> String {
        guard let syntax = CodeSyntax.language(named: language) else { return escaped(code) }
        var html = ""
        var state = CodeSyntax.State()
        var lineStart = code.startIndex
        while true {
            let lineEnd = code[lineStart...].firstIndex(of: "\n") ?? code.endIndex
            let result = CodeSyntax.tokenize(code, range: lineStart..<lineEnd, language: syntax, state: state)
            state = result.stateAfter
            var cursor = lineStart
            for token in result.tokens.sorted(by: { $0.range.lowerBound < $1.range.lowerBound })
            where token.range.lowerBound >= cursor {
                html += escaped(String(code[cursor..<token.range.lowerBound]))
                let className: String = switch token.kind {
                case .keyword: "kw"
                case .string: "str"
                case .comment: "com"
                case .number: "num"
                }
                html += "<span class=\"\(className)\">\(escaped(String(code[token.range])))</span>"
                cursor = token.range.upperBound
            }
            html += escaped(String(code[cursor..<lineEnd]))
            guard lineEnd < code.endIndex else { break }
            html += "\n"
            lineStart = code.index(after: lineEnd)
        }
        return html
    }
}

// MARK: - 頁

/// 文書内リンクの行き先になる見出し（`HTMLExporter.HeadingTarget`）。
public struct HTMLHeadingTarget: Sendable, Equatable {
    /// 見出しに付けた名前。`[…](#名前)` で指す。
    public let id: String
    /// 見出しの文字。
    public let title: String
}

/// 書き出す頁の配色。どれも `#rrggbb`。
struct HTMLExportPalette: Equatable, Sendable {
    var background: String
    var text: String
    var heading: String
    var marker: String
    var link: String
    var quote: String
    var codeBackground: String
    var codeKeyword: String
    var codeString: String
    var codeComment: String
    var codeNumber: String
    var inlineCodeText: String
    var inlineCodeBackground: String
    var inlineCodeBorder: String
    var tableBorder: String
    var tableHeaderBackground: String
}

enum HTMLExportPage {

    /// 見出しの行と名前。**目次と同じ拾い方・リンクと同じ名前**にする（`HeadingAnchor` と揃える）。
    static func headingIDs(in source: String) -> [Int: String] {
        Dictionary(uniqueKeysWithValues: headings(in: source).map { ($0.line, $0.target.id) })
    }

    /// 見出しを文書の順に、行・名前・題で。PDF で文書内リンクの行き先を探すのにも使う（D-86）。
    static func headings(in source: String) -> [(line: Int, target: HTMLHeadingTarget)] {
        var slugger = HeadingSlug.Slugger()
        return DocumentOutline.build(from: source).flattened
            .sorted { $0.line < $1.line }
            .map { item in
                (item.line, HTMLHeadingTarget(id: slugger.slug(item.title), title: item.title))
            }
    }

    /// 頁の題。最初の大見出し（`#`）。無ければ `fallback`（ファイル名など）。
    static func title(of source: String, fallback: String) -> String {
        let first = DocumentOutline.build(from: source).flattened
            .sorted { $0.line < $1.line }
            .first { $0.level == 1 }
        return first.map(\.title).flatMap { $0.isEmpty ? nil : $0 } ?? fallback
    }

    /// 1枚の頁にする。**いつもライト。** 開いた人の外観では切り替えない。
    static func document(title: String, body: String, palette: HTMLExportPalette) -> String {
        """
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <meta name="color-scheme" content="light">
        <meta name="generator" content="Nullnote">
        <title>\(HTMLRenderer.escaped(title))</title>
        <style>
        \(style(palette))
        </style>
        </head>
        <body>
        <main>
        \(body)</main>
        </body>
        </html>

        """
    }

    /// 見た目の指定。大きさの比率はプレビューと同じ（`MarkdownTheme.headingFontSize`）。
    static func style(_ palette: HTMLExportPalette) -> String {
        func variables(_ palette: HTMLExportPalette) -> String {
            """
              --background: \(palette.background);
              --text: \(palette.text);
              --heading: \(palette.heading);
              --marker: \(palette.marker);
              --link: \(palette.link);
              --quote: \(palette.quote);
              --code-background: \(palette.codeBackground);
              --code-keyword: \(palette.codeKeyword);
              --code-string: \(palette.codeString);
              --code-comment: \(palette.codeComment);
              --code-number: \(palette.codeNumber);
              --inline-code-text: \(palette.inlineCodeText);
              --inline-code-background: \(palette.inlineCodeBackground);
              --inline-code-border: \(palette.inlineCodeBorder);
              --table-border: \(palette.tableBorder);
              --table-header-background: \(palette.tableHeaderBackground);
            """
        }
        return """
        :root {
        \(variables(palette))
        }
        * { box-sizing: border-box; }
        html { background: var(--background); }
        body {
          margin: 0;
          color: var(--text);
          background: var(--background);
          font-family: -apple-system, BlinkMacSystemFont, "Hiragino Sans", "Hiragino Kaku Gothic ProN", "Yu Gothic", "Helvetica Neue", "Segoe UI", sans-serif;
          font-size: 16px;
          line-height: 1.7;
          -webkit-text-size-adjust: 100%;
        }
        main { max-width: 820px; margin: 0 auto; padding: 40px 24px 80px; }
        h1, h2, h3, h4, h5, h6 { color: var(--heading); line-height: 1.35; margin: 1.6em 0 0.6em; }
        h1 { font-size: 1.6em; }
        h2 { font-size: 1.4em; }
        h3 { font-size: 1.25em; }
        h4 { font-size: 1.15em; }
        h5 { font-size: 1.08em; }
        h6 { font-size: 1em; }
        main > :first-child { margin-top: 0; }
        p { margin: 0 0 1em; }
        a { color: var(--link); }
        hr { border: none; border-top: 1px solid var(--marker); margin: 2em 0; }
        blockquote { margin: 0 0 1em; padding: 0 0 0 1em; border-left: 3px solid var(--marker); color: var(--quote); }
        ul, ol { margin: 0 0 1em; padding-left: 1.6em; }
        li > p { margin: 0; }
        li > ul, li > ol { margin-bottom: 0; }
        li.task { list-style: none; }
        li.task > input { margin: 0 0.4em 0 -1.4em; }
        del { color: var(--quote); }
        code, pre { font-family: ui-monospace, SFMono-Regular, Menlo, Consolas, monospace; font-size: 0.9em; }
        :not(pre) > code {
          color: var(--inline-code-text);
          background: var(--inline-code-background);
          border: 1px solid var(--inline-code-border);
          border-radius: 0.2em;
          padding: 0.05em 0.3em;
        }
        pre { background: var(--code-background); border-radius: 6px; padding: 12px 16px; overflow-x: auto; line-height: 1.5; margin: 0 0 1em; }
        pre > code { font-size: 1em; }
        .kw { color: var(--code-keyword); }
        .str { color: var(--code-string); }
        .com { color: var(--code-comment); }
        .num { color: var(--code-number); }
        table { border-collapse: collapse; margin: 0 0 1em; display: block; overflow-x: auto; }
        th, td { border: 1px solid var(--table-border); padding: 6px 12px; }
        th { background: var(--table-header-background); }
        img { max-width: 100%; height: auto; }
        p.images img { display: inline-block; vertical-align: top; margin: 0 8px 8px 0; }
        img.center { display: block; width: 100%; margin: 0 auto 8px; }
        img.thumbnail { width: 120px; height: 120px; object-fit: cover; }
        figure.diagram { margin: 0 0 1em; }
        figure.diagram img { display: block; max-width: 100%; height: auto; }
        figure.math { margin: 0 0 1em; text-align: center; }
        figure.math img { max-width: 100%; height: auto; vertical-align: middle; }
        \(printStyle)
        """
    }

    /// 印刷のときだけ効く指定。PDF の書き出し（D-86）と、HTML をブラウザーで印刷したときに効く。
    ///
    /// - 用紙の余白は印刷の側で取る。画面用の余白を足すと、1頁目の上が空きすぎ、
    ///   下の余白だけで白紙の頁が1枚できる
    /// - 地の色（コードと表の見出し）を落とさない
    /// - 見出しだけが頁の終わりに残らないようにする。WebKit の印刷は `break-after: avoid` を
    ///   見ないので（実測）、見出しの下に見えない高さ（3em）を付けて、それごと切らせない。
    ///   下に本文の数行分の空きが無ければ、見出しは次の頁へ送られる
    /// - 画像・図・表の行・チェックリストの項目は、頁の途中で切らない
    /// - 紙では横に送れないので、コードは折り返し、表は横に送る形をやめる
    static let printStyle = """
        @media print {
          main { max-width: none; padding: 0; }
          main > :last-child { margin-bottom: 0; }
          * { -webkit-print-color-adjust: exact; print-color-adjust: exact; }
          h1, h2, h3, h4, h5, h6 { break-inside: avoid; page-break-inside: avoid; }
          h1::after, h2::after, h3::after, h4::after, h5::after, h6::after {
            content: ""; display: block; height: 3em; margin-bottom: -3em;
          }
          img, figure, tr, li.task { break-inside: avoid; page-break-inside: avoid; }
          pre { white-space: pre-wrap; overflow-wrap: anywhere; overflow: visible; }
          table { display: table; overflow: visible; }
        }
        """

    /// 図を置く。`src` は埋めた絵（`data:`）か、横のフォルダのファイル。
    /// 数式の絵。幅は数式の素の大きさ（em）で決める。本文の文字の大きさに合う。
    static func math(src: String, tex: String, width: Double) -> String {
        let em = String(format: "%.3f", width)
        return "<figure class=\"math\"><img src=\"\(HTMLRenderer.attribute(src))\" alt=\"\(HTMLRenderer.attribute(tex))\" style=\"width: \(em)em\"></figure>\n"
    }

    static func diagram(src: String, alt: String) -> String {
        "<figure class=\"diagram\"><img src=\"\(HTMLRenderer.attribute(src))\" alt=\"\(HTMLRenderer.attribute(alt))\"></figure>\n"
    }

    /// 頁から横のフォルダのファイルを指す場所。空白や日本語の名前でも指せるように符号にする。
    static func assetPath(folder: String, file: String) -> String {
        [folder, file].map { component in
            // `urlPathAllowed` は `/` を通すので、名前の中の `/` も符号にする。
            var allowed = CharacterSet.urlPathAllowed
            allowed.remove("/")
            return component.addingPercentEncoding(withAllowedCharacters: allowed) ?? component
        }.joined(separator: "/")
    }

    /// 横のフォルダに置くファイルの名前を、重ならないように振る。
    ///
    /// 違うフォルダの同じ名前の画像は `photo.png` `photo-2.png` のように分ける。
    /// Mac のディスクは大文字と小文字を区別しないことが多いので、区別せずに比べる。
    struct AssetNames {
        private var taken: Set<String> = []

        mutating func claim(_ wanted: String) -> String {
            let name = wanted.isEmpty ? "image" : wanted
            let stem = (name as NSString).deletingPathExtension
            let ext = (name as NSString).pathExtension
            var candidate = name
            var number = 2
            while taken.contains(candidate.lowercased()) {
                candidate = ext.isEmpty ? "\(stem)-\(number)" : "\(stem)-\(number).\(ext)"
                number += 1
            }
            taken.insert(candidate.lowercased())
            return candidate
        }
    }

    /// 絵を頁の中に埋める形にする。`<img>` に入れると、図ごとの CSS が混ざらない。
    static func dataURL(svg: String) -> String {
        "data:image/svg+xml;base64," + Data(svg.utf8).base64EncodedString()
    }

    static func dataURL(_ data: Data, mimeType: String) -> String {
        "data:\(mimeType);base64," + data.base64EncodedString()
    }
}
