import Foundation

// 本文の中の数式を見つける（#031。仕様は docs/14-math.md）。
//
// swift-markdown は数式を知らない。`$$` の囲みをそのまま読ませると、
// 中の `\{` や `\\` がバックスラッシュの規則で変わり、`_` や `*` が強調になる。
// そこで読ませる前に、`$$` だけの行で挟んだところを ```` ```math ```` の囲みに書き換える。
// 囲みの中は書いたとおりの文字で渡ってくるので、数式が崩れない。
//
// **行の数は変えない。** プレビューの行番号と編集画面の行がずれないようにするため。
// 変わるのは `$$` の行の中身だけで、ほかの行は1文字も変えない。

enum MathSource {

    struct Prepared: Equatable {
        /// `$$` の囲みを ```` ```math ```` に書き換えた本文。行の数は元と同じ。
        let source: String
        /// 1行で `$$ … $$` と書いた行（1 始まり）と、その中の数式。
        ///
        /// 囲みにすると行が増えるので、こちらは書き換えずに行番号で渡す。
        /// その行だけで段落になっているときに数式として扱う。
        let singleLine: [Int: String]
    }

    static func prepare(_ source: String) -> Prepared {
        guard source.contains("$$") else { return Prepared(source: source, singleLine: [:]) }

        var lines = source.components(separatedBy: "\n")
        var singleLine: [Int: String] = [:]
        // 開いているコードの囲み（記号と長さ）。中の `$$` は数式ではない。
        var fence: (marker: Character, length: Int)?
        // 開いている `$$` の行。
        var opened: Int?
        var pairs: [(open: Int, close: Int)] = []

        for (index, line) in lines.enumerated() {
            let content = Self.content(of: line)
            let trimmed = content.trimmingCharacters(in: .whitespaces)

            if let open = fence {
                if Self.closesFence(trimmed, marker: open.marker, length: open.length) { fence = nil }
                continue
            }
            if let open = opened {
                if trimmed == "$$" {
                    pairs.append((open, index))
                    opened = nil
                }
                continue
            }
            if let shape = Self.openingFence(trimmed) {
                fence = shape
                continue
            }
            if trimmed == "$$" {
                opened = index
                continue
            }
            if trimmed.count > 4, trimmed.hasPrefix("$$"), trimmed.hasSuffix("$$") {
                let inner = trimmed.dropFirst(2).dropLast(2)
                let tex = inner.trimmingCharacters(in: .whitespaces)
                if !tex.isEmpty, !inner.contains("$$") { singleLine[index + 1] = tex }
            }
        }
        // **閉じていない `$$` は書き換えない。** 打ち込んでいる途中で、
        // そこから下が全部数式になってしまう。

        for pair in pairs {
            lines[pair.open] = Self.replacingMarker(in: lines[pair.open], with: "```math")
            lines[pair.close] = Self.replacingMarker(in: lines[pair.close], with: "```")
        }
        return Prepared(source: lines.joined(separator: "\n"), singleLine: singleLine)
    }

    /// 引用の `>` とリストの印を除いた、行の中身。
    ///
    /// 字下げ（リストの続きの行）は中身の側に残る。判定は前後の空白を除いて行う。
    static func content(of line: String) -> Substring {
        var rest = Substring(line)
        while true {
            let spaces = rest.prefix(while: { $0 == " " || $0 == "\t" })
            let after = rest.dropFirst(spaces.count)
            if after.first == ">" {
                rest = after.dropFirst()
                continue
            }
            if let marker = listMarkerLength(after) {
                rest = after.dropFirst(marker)
                continue
            }
            return rest
        }
    }

    /// 行頭のリストの印（`- ` `* ` `+ ` `1. ` `1) `）の長さ。後ろの空白まで含める。
    private static func listMarkerLength(_ text: Substring) -> Int? {
        var length = 0
        if let first = text.first, first == "-" || first == "*" || first == "+" {
            length = 1
        } else {
            let digits = text.prefix(while: \.isASCII).prefix(while: \.isNumber)
            guard (1...9).contains(digits.count) else { return nil }
            let next = text.dropFirst(digits.count).first
            guard next == "." || next == ")" else { return nil }
            length = digits.count + 1
        }
        let spaces = text.dropFirst(length).prefix(while: { $0 == " " || $0 == "\t" })
        guard !spaces.isEmpty else { return nil }
        return length + spaces.count
    }

    /// 行の中の `$$` を置き換える。行の終わりから探す（前にあるのは引用やリストの印）。
    private static func replacingMarker(in line: String, with marker: String) -> String {
        guard let range = line.range(of: "$$", options: .backwards) else { return line }
        return line.replacingCharacters(in: range, with: marker)
    }

    /// コードの囲みの開き（```` ``` ```` か `~~~` が3つ以上）。
    private static func openingFence(_ trimmed: String) -> (marker: Character, length: Int)? {
        guard let first = trimmed.first, first == "`" || first == "~" else { return nil }
        let length = trimmed.prefix(while: { $0 == first }).count
        guard length >= 3 else { return nil }
        if first == "`", trimmed.dropFirst(length).contains("`") { return nil }
        return (first, length)
    }

    private static func closesFence(_ trimmed: String, marker: Character, length: Int) -> Bool {
        !trimmed.isEmpty && trimmed.allSatisfy { $0 == marker } && trimmed.count >= length
    }

    /// 囲みの言語が数式か。最初の語だけを見る（mermaid と同じ）。
    static func isMath(language: String?) -> Bool {
        guard let language else { return false }
        let first = language.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true).first
        return first?.lowercased() == "math"
    }
}
