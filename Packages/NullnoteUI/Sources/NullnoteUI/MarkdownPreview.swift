import SwiftUI

/// Markdown を整形して表示する読み取り専用のビュー。
///
/// エディタのハイライトとは別のパーサ（swift-markdown）を使う。
/// トークン列はネスト構造を持たないため描画には使えず、逆に描画用の AST は
/// キー入力ごとに回すには重い。役割を分けるのが正しい。
///
/// `anchorLine` を渡すと、その行を含むブロックが画面の上端に来るよう追従する。
/// エディタ側の `MarkdownEditorView(topVisibleLine:)` と組にして使う。
/// `onScroll` を渡すと逆向きにも付いて来させる（プレビューを動かすと編集画面が動く）。
public struct MarkdownPreview: View {

    private let source: String
    private let theme: MarkdownTheme
    /// エディタで一番上に見えている行。ここに対応するブロックへ追従する。
    private let anchorLine: Int?
    /// 文書のファイル。画像の相対パスの基準にする。
    private let documentURL: URL?
    /// 普通の改行をどう読むか（設定で切り替える。D-33・D-74）。
    private let newlineStyle: NewlineStyle
    /// 編集画面で選ばれたところ（本文の位置）。同じ文字に色を付ける（#M0045）。
    private let selectionMarks: [NSRange]
    /// 色を付けたところが見えていなければ、そこまで送る依頼。
    private let selectionReveal: SelectionLink.PreviewReveal?
    /// ここで文字が選ばれたら、本文の位置に直して知らせる先。
    private let onSelectionChange: PreviewSelectionHandler?
    /// 手元のファイルへのリンクを開く手立て（#013）。無ければリンクは OS に任せる。
    private let onOpenLink: PreviewLinkOpener?
    /// プレビューがスクロールされたとき、編集画面を付いて来させる先。
    private let onScroll: PreviewScrollFollower?

    @State private var blocks: [PreviewBlock] = []
    /// 図が高さを決めた回数。**変わるたびにスクロール同期を送り直す。**
    /// 同期が走る時点では図がまだ描かれておらず、送り先が頭打ちになるため
    /// （`DiagramRendered.swift` に実測と理由を書いてある）。
    @State private var diagramRenderCount = 0
    #if canImport(AppKit)
    /// 段落をまたぐ選択をまとめるもの（#020）。ブロックのテキストビューが加わる。
    @State private var selectionGroup = PreviewSelectionGroup()
    #endif
    /// 見出しへのリンクが押された（#027）。ここで受けてプレビューを送る。
    @State private var headingJump: HeadingJump?
    /// 編集画面とプレビューのどちらが先導しているか。取り合いを防ぐ。
    @State private var scrollFollow = PreviewScrollFollow()

    public init(
        source: String,
        theme: MarkdownTheme,
        anchorLine: Int? = nil,
        documentURL: URL? = nil,
        newlineStyle: NewlineStyle = .markdown,
        selectionMarks: [NSRange] = [],
        selectionReveal: SelectionLink.PreviewReveal? = nil,
        onSelectionChange: PreviewSelectionHandler? = nil,
        onOpenLink: PreviewLinkOpener? = nil,
        onScroll: PreviewScrollFollower? = nil
    ) {
        self.source = source
        self.theme = theme
        self.anchorLine = anchorLine
        self.documentURL = documentURL
        self.newlineStyle = newlineStyle
        self.selectionMarks = selectionMarks
        self.selectionReveal = selectionReveal
        self.onSelectionChange = onSelectionChange
        self.onOpenLink = onOpenLink
        self.onScroll = onScroll
    }

    /// リンクのクリックを、文書の場所を基準に振り分ける。
    private var linkAction: PreviewLinkAction? {
        guard let onOpenLink else { return nil }
        let headingJump = $headingJump
        return PreviewLinkAction { [documentURL, source] url in
            switch PreviewLinkResolver.resolve(url, relativeTo: documentURL) {
            case .external?:
                return false
            case let .local(file)?:
                onOpenLink.open(file)
                return true
            case let .heading(name)?:
                // **プレビューが先に見出しまで動き、編集画面が付いて来る**（#027）。
                // 送るのはスクロールの手立てを持つ body の側（`jumpToHeading`）。
                if let line = HeadingAnchor.line(for: name, in: source) {
                    Trace.log("プレビュー: 見出し #\(name) → 行 \(line)")
                    headingJump.wrappedValue = HeadingJump(line: line)
                } else {
                    Trace.log("プレビュー: 見出し #\(name) が見つからない")
                }
                return true
            case nil:
                // 未保存で基準が無い相対パス。
                // OS に渡しても -50 になるだけなので、何もしない。
                Trace.log("プレビュー: 行き先を決められないリンク \(url)")
                return true
            }
        }
    }

    private static let horizontalPadding: CGFloat = 20

    public var body: some View {
        // 幅を明示的に測って渡す。
        // `HSplitView` は子に確定した幅を提案しないことがあり、
        // AppKit のテキストビューが「折り返さない自然な幅」で配置されて切れてしまう。
        GeometryReader { geometry in
        ScrollViewReader { proxy in
            ScrollView {
                stack
                .frame(
                    width: max(0, geometry.size.width - Self.horizontalPadding * 2),
                    alignment: .leading
                )
                .padding(.horizontal, Self.horizontalPadding)
                .padding(.vertical, 18)
                .textSelection(.enabled)
                // 拡大表示は段落をまたいで送れる。文書ぜんぶの画像を配る。
                .environment(\.previewImageList, blocks.allImages)
                .environment(\.onDiagramRendered) { diagramRenderCount += 1 }
                .environment(\.previewSelectionMarks, selectionMarks)
                .environment(\.previewSelectionHandler, onSelectionChange)
                .environment(\.previewLinkAction, linkAction)
                #if canImport(AppKit)
                .environment(\.previewSelectionGroup, selectionGroup)
                #endif
                // ブロックの位置は中身の中で測る。スクロールしても変わらない。
                .coordinateSpace(.named(Self.contentSpace))
                #if canImport(AppKit)
                // **スクロールは NSScrollView に直接聞く。** macOS のスクロールは
                // 中身を組み直さずに見える窓だけを動かすので、SwiftUI の位置の知らせが来ない。
                .background(PreviewScrollObserver { [scrollFollow, onScroll] offset in
                    guard let onScroll, let line = scrollFollow.previewDidScroll(offset: offset) else { return }
                    Trace.log("プレビュー同期: プレビューの上端 行 \(line) → 編集画面を送る")
                    onScroll.follow(line)
                })
                #endif
            }
            .onPreferenceChange(PreviewBlockTopsKey.self) { [scrollFollow] tops in
                MainActor.assumeIsolated { scrollFollow.blockTops = tops }
            }
            .onChange(of: anchorLine) { _, line in
                guard scrollFollow.shouldFollowEditor() else {
                    Trace.log("プレビュー同期: プレビューが先導した直後なので行 \(line.map(String.init) ?? "nil") には合わせない")
                    return
                }
                scroll(to: line, using: proxy)
            }
            .onChange(of: headingJump) { _, request in
                guard let request else { return }
                jumpToHeading(line: request.line, using: proxy)
            }
            .onChange(of: blocks.count) { _, _ in
                // 解析し直した直後は id が振り直されるので、位置を取り直す。
                scroll(to: currentAnchorLine, using: proxy)
            }
            .onChange(of: selectionReveal) { _, request in
                guard let request else { return }
                reveal(line: request.line, using: proxy)
            }
            .onChange(of: diagramRenderCount) { _, count in
                Trace.log("プレビュー: 図の合図 \(count) 回目")
                // **図が高さを決めたら、送り直す。**
                // 最初の同期は、図がまだ 24pt だったときの短い中身に対して
                // 走っている。そのままだと図より下へ届かない。
                scroll(to: currentAnchorLine, using: proxy)
            }
        }
        }
        .background(Color(platform: theme.background))
        .markdownColorScheme(theme.appearance)
        // インラインコードのフォントと色は解析時に焼き込まれるので、
        // 文字サイズや外観が変わったときも組み直す。
        .task(id: ReloadKey(theme: theme, source: source, newlineStyle: newlineStyle)) {
            await reload()
        }
    }

    /// ブロックを縦に積む。**図があるかどうかで積み方を変える。**
    ///
    /// 間隔はブロックの組で決める（`PreviewSpacing`）。
    /// `VStack(spacing:)` の一律の値だと、見出しの前も段落どうしも同じになる。
    @ViewBuilder private var stack: some View {
        if hasDiagram {
            // **図があるときは先に全部組む。**
            //
            // 図の高さは描き終わるまで分からず、枠は仮の高さで置かれる。
            // `LazyVStack` は中身の高さを見積もりで持っていて、遅れて変わった
            // 高さを取り込まない。送れる範囲が足りないまま残り、
            // **図より下の本文が出せなくなる**（実測：図5個で 2010pt、
            // 本当は 2987pt。977pt 足りなかった）。
            //
            // 代償は開くのが遅くなること（review-demo.md で 67ms → 388ms）。
            // **図を含まない文書には一切かけない**ので、今までの文書は変わらない。
            VStack(alignment: .leading, spacing: 0) { rows }
        } else {
            // **見えているところだけ組む。** ブロックはどれも `NSTextView` を持ち、
            // 表はマスの数だけ持つ。全部を先に組むと、42,290字の文書で
            // 192ms → 651ms、表20個で 104ms → 473ms になる（実測 2026-09-16）。
            LazyVStack(alignment: .leading, spacing: 0) { rows }
        }
    }

    private var rows: some View {
        ForEach(Array(blocks.enumerated()), id: \.element.id) { index, block in
            PreviewBlockView(block: block, theme: theme, documentURL: documentURL).erased
                .padding(.top, PreviewSpacing.gap(
                    before: block,
                    after: index > 0 ? blocks[index - 1] : nil,
                    fontSize: theme.fontSize
                ))
                // 一番上に見えているブロックを知るために測る（プレビュー → 編集画面）。
                // 間隔の上に測るのは、`scrollTo(_:anchor: .top)` が合わせるのも間隔を含めた上端だから。
                .background(GeometryReader { row in
                    Color.clear.preference(
                        key: PreviewBlockTopsKey.self,
                        value: [block.id: row.frame(in: .named(Self.contentSpace)).minY]
                    )
                })
        }
    }

    /// 文書のどこかに図があるか。**引用やリストの中も見る。**
    private var hasDiagram: Bool { blocks.containsDiagram }

    /// 指定した行を含むブロックを画面上端に合わせる。
    ///
    /// ブロック単位でしか合わせられないので、段落の途中までスクロールしても
    /// プレビューはその段落の先頭で止まる。行の高さがエディタとプレビューで
    /// 違う以上、比率で合わせるとかえって大きくずれるため、こちらを採る。
    private func scroll(to line: Int?, using proxy: ScrollViewProxy) {
        guard let line, let id = blockID(containing: line) else {
            Trace.log("プレビュー同期: 行 \(line.map(String.init) ?? "nil") に対応するブロックが無い")
            return
        }
        Trace.log("プレビュー同期: 行 \(line) → ブロック \(id) を上端へ")
        scrollFollow.previewWillScrollItself()
        proxy.scrollTo(id, anchor: .top)
    }

    /// 編集画面で選んだところのブロックを、見えていなければ見えるところまで送る。
    ///
    /// **上端には合わせない。** 位置を指さずに送ると、見えるようになるだけ動く。
    /// すでに見えていれば動かない。
    private func reveal(line: Int, using proxy: ScrollViewProxy) {
        guard let id = blockID(containing: line) else { return }
        Trace.log("プレビューの選択: 行 \(line) → ブロック \(id) を見えるところへ")
        scrollFollow.previewWillScrollItself()
        proxy.scrollTo(id)
    }

    /// いま上端に合わせる行。プレビューが先導しているあいだは、編集画面ではなくプレビューの行。
    private var currentAnchorLine: Int? {
        scrollFollow.leadLine ?? anchorLine
    }

    /// 見出しへのリンクで送る（#027）。**プレビューが先に動き、編集画面が付いて来る。**
    ///
    /// 編集画面も送るのは、送らないと次に編集画面を触ったとき、
    /// プレビューが元の場所へ引き戻されるため。
    private func jumpToHeading(line: Int, using proxy: ScrollViewProxy) {
        scrollFollow.previewLeads(to: line)
        if let id = blockID(containing: line) {
            Trace.log("プレビュー: 見出しの行 \(line) → ブロック \(id) を上端へ")
            proxy.scrollTo(id, anchor: .top)
        }
        onOpenLink?.jump?(line)
    }

    private func blockID(containing line: Int) -> Int? {
        blocks.blockID(containing: line)
    }

    /// 見出しへのリンクが押された。同じ見出しを続けて押しても効くよう `id` を持つ。
    private struct HeadingJump: Equatable {
        let line: Int
        private let id = UUID()

        init(line: Int) {
            self.line = line
        }
    }

    /// ブロックの位置を測る座標。中身の頭が 0 で、スクロールしても変わらない。
    private static let contentSpace = "NullnotePreviewContent"

    private struct ReloadKey: Hashable {
        let source: String
        let fontSize: CGFloat
        let appearance: MarkdownAppearance
        /// 改行の扱いも解析時に畳み込むので、切り替えたら組み直す。
        let newlineStyle: NewlineStyle

        init(theme: MarkdownTheme, source: String, newlineStyle: NewlineStyle) {
            self.source = source
            self.fontSize = theme.fontSize
            self.appearance = theme.appearance
            self.newlineStyle = newlineStyle
        }
    }

    /// 入力が止まってから解析する。
    ///
    /// 解析コストは文書サイズに比例し、5万文字で 45 ms ほどかかる（release ビルド実測）。
    /// 1フレーム 16.7 ms を超えるので、打鍵ごとに走らせるとプレビュー側が引っかかる。
    /// `task(id:)` は `source` が変わると前のタスクを取り消すため、
    /// 先頭で待つだけで打ち終わるまで解析が始まらない。
    private func reload() async {
        if !blocks.isEmpty {
            // 初回だけは待たずに出す。2回目以降が打鍵中の更新。
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
        }
        blocks = PreviewBuilder.build(source, theme: theme, newlineStyle: newlineStyle)
        scrollFollow.blockLines = Dictionary(
            blocks.map { ($0.id, $0.sourceLine) }, uniquingKeysWith: { first, _ in first }
        )
        #if canImport(AppKit)
        selectionGroup.setDocument(blocks: blocks, source: source)
        #endif
    }

}

// MARK: - ブロックの間隔

/// ブロックとブロックのあいだに空ける量。
///
/// **一律にしない。** 段落どうしと、見出しの前と、表やコードの前では、
/// 必要な間隔が違う。詰まっていると、どこまでが一続きの話なのか分からなくなる。
///
/// 決め方は「前のブロックが**下に**求める量」と「次のブロックが**上に**求める量」の
/// 大きい方。足し算にすると、重いブロックが続いたときに空きすぎる。
enum PreviewSpacing {

    /// 文字サイズに対する倍率。`14pt` のときの実寸を併記する。
    private struct Margin {
        let top: CGFloat
        let bottom: CGFloat
    }

    private static func margin(of block: PreviewBlock) -> Margin {
        switch block.content {
        case .heading(let level, _):
            // 見出しは前の話の区切り。上を大きく空け、下は本文と近づける。
            level <= 2
                ? Margin(top: 2.4, bottom: 1.1)     // 33.6pt / 15.4pt
                : Margin(top: 1.9, bottom: 1.1)     // 26.6pt / 15.4pt

        case .paragraph:
            Margin(top: 0.85, bottom: 0.85)         // 11.9pt

        case .codeBlock, .table, .list, .quote, .images, .thematicBreak, .conflict, .mermaid, .math:
            // 地の色や罫線を持つ塊。本文と同じ間隔だと貼り付いて見える。
            //
            // **差を付けすぎるくらいでちょうどよい。** 行そのものが持つ行間が
            // 常に足されるので、指定の差はそのままの見え方にはならない
            // （0.85 と 1.3 では、実測で 3pt しか違わなかった）。
            Margin(top: 1.6, bottom: 1.6)           // 22.4pt
        }
    }

    /// `block` の上に空ける量。`previous` は直前のブロック（先頭なら nil）。
    static func gap(before block: PreviewBlock, after previous: PreviewBlock?, fontSize: CGFloat) -> CGFloat {
        // 先頭は外周の余白に任せる。
        guard let previous else { return 0 }
        return max(margin(of: previous).bottom, margin(of: block).top) * fontSize
    }
}

// MARK: - ブロック

private struct PreviewBlockView: View {

    let block: PreviewBlock
    let theme: MarkdownTheme
    /// 画像の相対パスの基準。
    var documentURL: URL?
    /// 引用の中など、本文と違う色で描きたいときに引き継ぐ。
    /// AppKit のテキストビューは SwiftUI の `foregroundStyle` を受け取らないため、
    /// 色は明示的に渡す必要がある。
    var textColor: PlatformColor?

    var body: some View {
        switch block.content {
        case .heading(let level, let text):
            PreviewText(
                text, theme: theme,
                font: .editorBody(size: theme.headingFontSize(level: level)).addingTraits(bold: true),
                color: theme.heading
            )

        case .paragraph(let text):
            PreviewText(text, theme: theme, color: textColor)

        case .quote(let blocks):
            HStack(alignment: .top, spacing: 0) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(Color(platform: theme.marker))
                    .frame(width: 3)
                VStack(alignment: .leading, spacing: theme.fontSize * 0.5) {
                    ForEach(blocks) {
                        PreviewBlockView(
                            block: $0, theme: theme, documentURL: documentURL, textColor: theme.quote
                        ).erased
                    }
                }
                .foregroundStyle(Color(platform: theme.quote))
                .padding(.leading, 12)
            }

        case .list(let list):
            PreviewListView(list: list, theme: theme, documentURL: documentURL, textColor: textColor)

        case .codeBlock(let code, let language, let located):
            PreviewCodeBlockView(code: code, language: language, located: located, theme: theme)

        case .mermaid(let code):
            MermaidBlockView(code: code, theme: theme)

        case .math(let tex, _):
            MathBlockView(tex: tex, theme: theme, textColor: textColor)

        case .table(let table):
            PreviewTableView(table: table, theme: theme)

        case .images(let images):
            PreviewImagesView(images: images, theme: theme, documentURL: documentURL)

        case .thematicBreak:
            Divider().overlay(Color(platform: theme.marker))

        case .conflict(let conflict):
            PreviewConflictView(
                conflict: conflict, theme: theme, documentURL: documentURL, textColor: textColor
            )
        }
    }

    /// 再帰する箇所で型が無限に育つのを避ける。
    var erased: AnyView { AnyView(self) }
}

// MARK: - 合流の印

/// 合流の印で割られたところ。**印そのものは出さない。**
///
/// 印を出さずに「どちらの版か」を伝えるため、編集画面（D-48）と同じ色と言葉を使う。
/// 赤が自分、緑が外部。仕切りは灰色で、どちらの側でもない。
///
/// **選ぶ口は付けない。** どちらを残すかは編集画面で決めること。
/// プレビューに決定のボタンを置くと、押し間違いで片方が消える（D-60）。
private struct PreviewConflictView: View {

    let conflict: PreviewConflict
    let theme: MarkdownTheme
    var documentURL: URL?
    var textColor: PlatformColor?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            side(
                label: ThreeWayMerge.ourLabel,
                blocks: conflict.ours,
                tint: theme.conflictOurs,
                background: theme.conflictOursBackground
            )
            Divider().overlay(Color(platform: theme.conflictSeparator))
            side(
                label: ThreeWayMerge.theirLabel,
                blocks: conflict.theirs,
                tint: theme.conflictTheirs,
                background: theme.conflictTheirsBackground
            )
        }
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .overlay(
            RoundedRectangle(cornerRadius: 5)
                .stroke(Color(platform: theme.conflictSeparator), lineWidth: 1)
        )
    }

    private func side(
        label: String, blocks: [PreviewBlock], tint: PlatformColor, background: PlatformColor
    ) -> some View {
        VStack(alignment: .leading, spacing: theme.fontSize * 0.5) {
            Text(label)
                .font(.system(size: theme.fontSize * 0.8, weight: .semibold))
                .foregroundStyle(Color(platform: tint))

            if blocks.isEmpty {
                // **空でも黙って詰めない。** 帯だけが並ぶと、描き損ねに見える。
                // 片側だけが書き足した競合では、こちらが本当に空になる。
                Text("（この版では空）", bundle: .module)
                    .font(.system(size: theme.fontSize * 0.9))
                    .foregroundStyle(Color(platform: theme.quote))
            } else {
                ForEach(blocks) {
                    PreviewBlockView(
                        block: $0, theme: theme, documentURL: documentURL, textColor: textColor
                    ).erased
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(theme.fontSize * 0.6)
        .background(Color(platform: background))
    }
}

// MARK: - リスト

private struct PreviewListView: View {

    let list: PreviewList
    let theme: MarkdownTheme
    var documentURL: URL?
    var textColor: PlatformColor?

    var body: some View {
        VStack(alignment: .leading, spacing: theme.fontSize * 0.4) {
            ForEach(Array(list.items.enumerated()), id: \.element.id) { index, item in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    marker(for: item, at: index)
                    VStack(alignment: .leading, spacing: theme.fontSize * 0.4) {
                        ForEach(item.blocks) {
                            PreviewBlockView(block: $0, theme: theme, textColor: textColor).erased
                        }
                    }
                    // AppKit のテキストビューは「折り返さない自然な幅」を理想の幅として返す。
                    // 指定しないと HStack が幅を配分しきれず、本文だけ狭く折り返される。
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(.leading, 4)
    }

    @ViewBuilder
    private func marker(for item: PreviewListItem, at index: Int) -> some View {
        if let isChecked = item.isChecked {
            if isChecked {
                // `checkmark.square.fill` はチェック部分を塗らずに背景を透かすため、
                // 単色で描くとダークテーマでチェックマークが暗く沈む。
                // palette で「チェック＝白 / 箱＝accent」と塗り分け、
                // どちらのテーマでも白いチェックにする。
                Image(systemName: "checkmark.square.fill")
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, Color(platform: theme.accent))
                    .font(.system(size: theme.fontSize))
            } else {
                Image(systemName: "square")
                    .foregroundStyle(Color(platform: theme.marker))
                    .font(.system(size: theme.fontSize))
            }
        } else if list.isOrdered {
            Text(verbatim: "\(list.start + index).")
                .font(.system(size: theme.fontSize, design: .monospaced))
                .foregroundStyle(Color(platform: theme.marker))
        } else {
            Text(verbatim: "•")
                .font(.system(size: theme.fontSize))
                .foregroundStyle(Color(platform: theme.marker))
        }
    }
}

// MARK: - コードブロック

/// コードブロック。**macOS では段落と同じテキストビューで描く。**
///
/// 以前は SwiftUI の `Text` で描いていて、選んだ範囲を取り出せず、編集画面との色の行き来も
/// 段落をまたぐ選択も効かなかった（#020）。色分けは属性で渡し、テキストビューに落とすときに色にする。
struct PreviewCodeBlockView: View {

    let code: String
    let language: String?
    /// `code` に本文の位置を載せたもの。
    let located: AttributedString
    let theme: MarkdownTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let language, !language.isEmpty {
                Text(language)
                    .font(.system(size: theme.fontSize * 0.8, design: .monospaced))
                    .foregroundStyle(Color(platform: theme.marker))
            }
            #if canImport(AppKit)
            PreviewText(
                highlighted, theme: theme,
                font: .editorMonospaced(size: theme.fontSize), color: theme.text
            )
            #else
            Text(highlighted)
                .font(.system(size: theme.fontSize, design: .monospaced))
                .foregroundStyle(Color(platform: theme.text))
            #endif
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(Color(platform: theme.codeBackground))
        )
    }

    /// エディタ側と同じ規則で、キーワード・文字列・コメント・数値だけ色を付ける。
    private var highlighted: AttributedString {
        var result = String(located.characters) == code ? located : AttributedString(code)
        guard let language = CodeSyntax.language(named: language) else { return result }

        var state = CodeSyntax.State()
        let characters = result.characters

        // 行ごとに走査する。ブロックコメントの状態だけ次の行へ引き継ぐ。
        var lineStart = code.startIndex
        while lineStart <= code.endIndex {
            let lineEnd = code[lineStart...].firstIndex(where: \.isNewline) ?? code.endIndex
            let outcome = CodeSyntax.tokenize(
                code, range: lineStart..<lineEnd, language: language, state: state
            )
            state = outcome.stateAfter

            for token in outcome.tokens {
                let lower = code.distance(from: code.startIndex, to: token.range.lowerBound)
                let upper = code.distance(from: code.startIndex, to: token.range.upperBound)
                let from = characters.index(characters.startIndex, offsetBy: lower)
                let to = characters.index(characters.startIndex, offsetBy: upper)
                // iOS の `Text` は色を、macOS のテキストビューは種類を見る。
                result[from..<to].foregroundColor = Color(platform: theme.codeSyntaxColor(token.kind))
                result[from..<to][PreviewCodeSyntaxAttribute.self] = token.kind
            }

            guard lineEnd < code.endIndex else { break }
            lineStart = code.index(after: lineEnd)
        }
        return result
    }
}

// MARK: - 表

private struct PreviewTableView: View {

    let table: PreviewTable
    let theme: MarkdownTheme

    /// 罫線の太さ。マス目の隙間と外周に、この幅だけ下地の色を見せる。
    private static let border: CGFloat = 1

    var body: some View {
        // 列が多いと横にはみ出すので、表だけ横スクロールさせる。
        ScrollView(.horizontal, showsIndicators: false) {
            // マス目のあいだを `border` だけ空け、下地に罫線の色を敷く。
            // 各マスは不透明なので、空けたぶんだけが線として見える。
            // 線を1本ずつ引くより、太さと交点のずれが出にくい。
            Grid(alignment: .topLeading, horizontalSpacing: Self.border, verticalSpacing: Self.border) {
                GridRow {
                    ForEach(Array(table.header.enumerated()), id: \.offset) { column, cell in
                        cellView(
                            cell,
                            column: column,
                            font: theme.bodyFont.addingTraits(bold: true),
                            fill: theme.tableHeaderBackground
                        )
                    }
                }
                ForEach(Array(table.rows.enumerated()), id: \.offset) { _, row in
                    GridRow {
                        ForEach(Array(row.enumerated()), id: \.offset) { column, cell in
                            cellView(cell, column: column, font: theme.bodyFont, fill: theme.background)
                        }
                    }
                }
            }
            .font(.system(size: theme.fontSize))
            .foregroundStyle(Color(platform: theme.text))
            // 外周ぶんの下地。
            .padding(Self.border)
            .background(Color(platform: theme.tableBorder))
        }
    }

    private func cellView(
        _ cell: AttributedString,
        column: Int,
        font: PlatformFont,
        fill: PlatformColor
    ) -> some View {
        // 揃えは文字列側（段落スタイル）で行う。
        // テキストビューは提案された幅いっぱいに広がるので、
        // 外側の `frame(alignment:)` では効かない。
        PreviewText(cell, theme: theme, font: font, alignment: alignment(of: column))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            // **縦にも広げること。** `Grid` は行の高さを一番高いマスに合わせるが、
            // マスの方を引き伸ばしはしない。背の低いマス（空のマスや、
            // 隣が折り返して2行になった行）の下に下地の罫線色がそのまま出る。
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color(platform: fill))
    }

    private func alignment(of column: Int) -> TextAlignment {
        guard column < table.alignments.count else { return .leading }
        switch table.alignments[column] {
        case .center: return .center
        case .trailing: return .trailing
        case .leading: return .leading
        }
    }
}
