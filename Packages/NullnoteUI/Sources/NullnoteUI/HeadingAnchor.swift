import Foundation
import MarkdownCore

/// 文書内リンク（`[…](#名前)`）が指す見出しを探す（#027）。
///
/// 名前の付け方は GitHub と同じ（`HeadingSlug`）。見出しの拾い方は目次と同じ
/// （`DocumentOutline`）。**目次に出る見出しにだけ飛べる**ようにして、2つをずらさない。
public enum HeadingAnchor {

    /// - Parameters:
    ///   - fragment: `#` のあとの名前。符号化（`%E3…`）は戻してから渡す。
    ///   - source: 文書の本文。
    /// - Returns: 見出しの行（1 始まり）。見つからなければ `nil`。
    public static func line(for fragment: String, in source: String) -> Int? {
        let headings = DocumentOutline.build(from: source).flattened.sorted { $0.line < $1.line }
        var slugger = HeadingSlug.Slugger()
        let named = headings.map { (slug: slugger.slug($0.title), line: $0.line) }

        if let hit = named.first(where: { $0.slug == fragment }) {
            return hit.line
        }
        // 書いた人が見出しをそのまま書いたとき（`#Foo Bar`）も拾う。
        // 決まりどおりに書いたリンクの行き先は変えない（上で先に当たる）。
        let loose = HeadingSlug.slug(fragment)
        return named.first(where: { $0.slug == loose })?.line
    }
}
