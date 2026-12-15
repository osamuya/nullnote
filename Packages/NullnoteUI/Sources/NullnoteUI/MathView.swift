import SwiftUI

/// プレビューの数式（#031。仕様は docs/14-math.md）。
///
/// MathJax が描いた SVG を絵にして、段落のあいだの中央に置く。
/// 絵は型紙（`template`）として描くので、色はテーマの文字の色がそのまま付き、
/// ライトとダークを切り替えても描き直さずに済む。
struct MathBlockView: View {

    let tex: String
    let theme: MarkdownTheme
    /// 引用の中などで、本文と違う色にしたいとき。
    var textColor: PlatformColor?

    /// 数式の高さが決まったことをプレビューへ伝える口（図と同じ。スクロール同期のため）。
    @Environment(\.onDiagramRendered) private var onRendered

    /// 描き終えた数式。結果そのものは `MathRenderer` が覚えている。ここは描き直しの合図。
    ///
    /// 結果を `@State` に持たせない。打ち直すとビューはそのままで `tex` だけが変わり、
    /// 古い数式の絵が新しい数式として残ってしまう。
    @State private var finished: String?

    /// 覚えている結果。プレビューを組み直すたびに描き上がりを待たずに済む。
    private var outcome: MathRenderer.Outcome? {
        _ = finished
        return MathRenderer.shared.cached(tex)
    }

    var body: some View {
        content
            .task(id: tex) {
                guard MathRenderer.shared.cached(tex) == nil else { return }
                _ = await MathRenderer.shared.render(tex)
                finished = tex
                onRendered()
            }
    }

    @ViewBuilder private var content: some View {
        switch outcome {
        case .drawn(let math)?:
            if let image = MathRenderer.shared.image(of: tex) {
                let size = theme.fontSize
                Image(platform: image)
                    .renderingMode(.template)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    // 素の大きさまで。プレビューの幅より広い数式は、縮めて収める。
                    .frame(maxWidth: math.width * size, maxHeight: math.height * size)
                    .foregroundStyle(Color(platform: textColor ?? theme.text))
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel(Text(tex))
            } else {
                // 絵にできなかった（SVG を読めない OS）。書いたとおりに見せる。
                PreviewCodeBlockView(code: tex, language: "math", located: AttributedString(tex), theme: theme)
            }

        case .failed(let reason)?:
            VStack(alignment: .leading, spacing: 4) {
                PreviewCodeBlockView(code: tex, language: "math", located: AttributedString(tex), theme: theme)
                Text(String(localized: "この数式は描けません: \(reason)", bundle: .module))
                    .font(.system(size: theme.fontSize * 0.85))
                    .foregroundStyle(Color(platform: theme.marker))
                    .textSelection(.enabled)
            }

        case nil:
            // 描き上がるまでは、数式の文字を薄く出しておく。
            Text(tex)
                .font(.system(size: theme.fontSize * 0.9, design: .monospaced))
                .foregroundStyle(Color(platform: theme.marker))
                .lineLimit(3)
                .frame(maxWidth: .infinity)
        }
    }
}
