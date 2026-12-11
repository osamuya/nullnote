import Foundation

/// 見出しの文字から、文書内リンク（`[…](#名前)`）で指す名前を作る（#027）。
///
/// **GitHub と同じ決まりにする**（github-slugger）。自前の書き方を作ると、
/// 同じ文書を GitHub や VS Code で開いたときにリンクが切れる。
///
/// | 見出し | 名前 |
/// |---|---|
/// | `## Foo Bar` | `foo-bar` |
/// | `## はじめに！` | `はじめに` |
/// | `## A & B` | `a--b`（記号を消してから空白を `-` にするので、`-` が2つ並ぶ） |
///
/// - 英字は小文字にする
/// - 文字・数字・`-`・`_`・半角空白だけを残し、ほかの記号は消す。日本語は残る
/// - 半角空白を1つずつ `-` にする（続いていてもまとめない）
///
/// 同じ名前が2回目に出たら `-1`、3回目は `-2` を付ける。それは `Slugger` が数える。
public enum HeadingSlug {

    /// 1つの見出しの名前。重なりは見ない。
    ///
    /// - Parameter title: 記法を除いた見出しの文字（`**強調**` なら `強調`）。
    public static func slug(_ title: String) -> String {
        var result = ""
        for scalar in title.lowercased().unicodeScalars where keeps(scalar) {
            result.unicodeScalars.append(scalar == " " ? "-" : scalar)
        }
        return result
    }

    private static func keeps(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar {
        case " ", "-", "_":
            return true
        default:
            switch scalar.properties.generalCategory {
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
                 .nonspacingMark, .spacingMark, .enclosingMark,
                 .decimalNumber, .letterNumber, .otherNumber:
                return true
            default:
                // 記号・句読点・全角空白・絵文字など。
                return false
            }
        }
    }

    /// 文書の頭から順に名前を振る。同じ名前には `-1`・`-2` を付ける。
    ///
    /// GitHub と同じく、付けた結果が後の見出しの名前とぶつかるときも数を進める
    /// （`# a`・`# a`・`# a-1` は `a`・`a-1`・`a-1-1`）。
    public struct Slugger {
        private var occurrences: [String: Int] = [:]

        public init() {}

        public mutating func slug(_ title: String) -> String {
            let original = HeadingSlug.slug(title)
            var result = original
            while occurrences[result] != nil {
                let count = (occurrences[original] ?? 0) + 1
                occurrences[original] = count
                result = "\(original)-\(count)"
            }
            occurrences[result] = 0
            return result
        }
    }
}
