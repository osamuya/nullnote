import Foundation

/// プレビューで段落をまたいで選んだところを、⌘C で写す文字にする（#020・D-81）。
///
/// **画面のテキストビューからは集めない。** 長い文書では見えていない段落のビューが
/// 作られていない（`LazyVStack`）。組んだ結果（`PreviewBlock`）から、本文の位置で切り出す。
///
/// 区切りは、段落のあいだが空行1つ、リストの項目と表の行のあいだが改行1つ、表のマスのあいだがタブ。
/// リストの頭には「• 」「1. 」「☐ 」「☑ 」を付ける。入れ子は1段ごとに空白4つ下げる。
/// コードブロックは段落と同じく本文の位置で切り出す。位置が分からなければ、始まりの行が範囲に入っていれば丸ごと入れる。
/// 図・画像・横線は入れない。
enum PreviewCopyText {

    static func text(of range: NSRange, in blocks: [PreviewBlock], source: String) -> String {
        guard range.length > 0 else { return "" }
        let context = Context(range: range, lineStarts: lineStarts(of: source))
        var chunks: [Chunk] = []
        collect(blocks, context: context, depth: 0, joiner: "\n\n", into: &chunks)
        guard var result = chunks.first?.text else { return "" }
        for chunk in chunks.dropFirst() {
            result += chunk.joiner + chunk.text
        }
        return result
    }

    /// 写す文字のひとかたまりと、その前に置く区切り。
    private struct Chunk {
        var text: String
        var joiner: String
    }

    private struct Context {
        let range: NSRange
        /// 各行の始まりの位置（UTF-16）。コードブロックが範囲に入るかを行番号から決める。
        let lineStarts: [Int]

        func contains(line: Int) -> Bool {
            guard line >= 1, line <= lineStarts.count else { return false }
            let offset = lineStarts[line - 1]
            return offset >= range.location && offset < NSMaxRange(range)
        }
    }

    private static func collect(
        _ blocks: [PreviewBlock], context: Context, depth: Int, joiner: String, into chunks: inout [Chunk]
    ) {
        for block in blocks {
            switch block.content {
            case .heading(_, let text), .paragraph(let text):
                if let piece = slice(text, context.range) {
                    chunks.append(Chunk(text: piece, joiner: joiner))
                }

            case .quote(let inner):
                collect(inner, context: context, depth: depth, joiner: joiner, into: &chunks)

            case .list(let list):
                var first = true
                for (index, item) in list.items.enumerated() {
                    var itemChunks: [Chunk] = []
                    collect(item.blocks, context: context, depth: depth + 1, joiner: "\n", into: &itemChunks)
                    guard !itemChunks.isEmpty else { continue }
                    // 項目の頭から選んでいるときだけ印を付ける。途中から選んだのに印が付くと、
                    // 選んでいない文字が混ざって見える。
                    if let start = textStart(of: item.blocks.first), start >= context.range.location {
                        let indent = String(repeating: " ", count: depth * 4)
                        itemChunks[0].text = indent + marker(for: item, in: list, at: index) + itemChunks[0].text
                    }
                    itemChunks[0].joiner = first ? joiner : "\n"
                    first = false
                    chunks += itemChunks
                }

            case .codeBlock(let code, _, let located):
                // 位置を持っていれば段落と同じく切り出す（コードの途中から選べる）。
                if let piece = slice(located, context.range) {
                    chunks.append(Chunk(text: piece, joiner: joiner))
                } else if located.runs.allSatisfy({ $0[PreviewSourceAttribute.self] == nil }),
                          context.contains(line: block.sourceLine) {
                    chunks.append(Chunk(text: code, joiner: joiner))
                }

            case .table(let table):
                let rows = ([table.header] + table.rows).compactMap { row -> String? in
                    let cells = row.map { slice($0, context.range) }
                    guard cells.contains(where: { $0 != nil }) else { return nil }
                    return cells.map { $0 ?? "" }.joined(separator: "\t")
                }
                if !rows.isEmpty {
                    chunks.append(Chunk(text: rows.joined(separator: "\n"), joiner: joiner))
                }

            case .conflict(let conflict):
                collect(conflict.ours, context: context, depth: depth, joiner: joiner, into: &chunks)
                collect(conflict.theirs, context: context, depth: depth, joiner: joiner, into: &chunks)

            case .math(let tex, let located):
                // 数式は絵なので、範囲にかかっていれば書いたとおりの数式を丸ごと入れる。
                if slice(located, context.range) != nil {
                    chunks.append(Chunk(text: "$$\n\(tex)\n$$", joiner: joiner))
                }

            case .mermaid, .images, .thematicBreak:
                continue
            }
        }
    }

    private static func marker(for item: PreviewListItem, in list: PreviewList, at index: Int) -> String {
        if let isChecked = item.isChecked { return isChecked ? "☑ " : "☐ " }
        return list.isOrdered ? "\(list.start + index). " : "• "
    }

    /// 項目の最初のブロックの文字が、本文のどこから始まるか。文字のブロックでなければ nil。
    private static func textStart(of block: PreviewBlock?) -> Int? {
        guard let block else { return nil }
        switch block.content {
        case .heading(_, let text), .paragraph(let text):
            return text.runs.compactMap { $0[PreviewSourceAttribute.self]?.start }.min()
        default:
            return nil
        }
    }

    /// 文字のうち、本文の範囲に重なるところ。重ならなければ nil。
    ///
    /// 本文と1文字ずつ対応している並びは、その分だけ切る。対応していない並び
    /// （逃がし文字・文字参照など）は、少しでも重なれば丸ごと入れる。画面の色の付き方と同じ。
    static func slice(_ text: AttributedString, _ range: NSRange) -> String? {
        var result = ""
        var found = false
        var including = false
        for run in text.runs {
            let characters = String(text[run.range].characters)
            guard let span = run[PreviewSourceAttribute.self] else {
                // 位置を持たない文字は、直前を入れていれば続けて入れる。
                if including { result += characters }
                continue
            }
            let low = max(range.location, span.start)
            let high = min(NSMaxRange(range), span.end)
            guard high > low else {
                including = false
                continue
            }
            if span.isExact {
                let string = characters as NSString
                let from = min(low - span.start, string.length)
                let to = min(high - span.start, string.length)
                result += string.substring(with: NSRange(location: from, length: max(0, to - from)))
            } else {
                result += characters
            }
            found = true
            // 範囲がこの並びの途中で終わったら、後ろは入れない。
            including = high == span.end
        }
        return found ? result : nil
    }

    /// 各行の始まりの位置（UTF-16）。1行目が添字 0。
    private static func lineStarts(of source: String) -> [Int] {
        var starts = [0]
        var offset = 0
        for unit in source.utf16 {
            offset += 1
            if unit == 0x0A { starts.append(offset) }
        }
        return starts
    }
}
