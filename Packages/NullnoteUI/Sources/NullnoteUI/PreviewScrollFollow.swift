import Foundation
import SwiftUI

/// プレビューがスクロールされたとき、編集画面を付いて来させる手立て。
/// 一番上に見えているブロックの行（1 始まり）を受け取る。
public struct PreviewScrollFollower: Sendable {
    public let follow: @MainActor @Sendable (Int) -> Void

    public init(follow: @escaping @MainActor @Sendable (Int) -> Void) {
        self.follow = follow
    }
}

/// 編集画面とプレビューの、**どちらが先導しているか**を覚えておく。
///
/// 両方向に付いて来させると、片方を動かす → もう片方が動く → その動きが
/// 返ってきて最初の方が動く、という取り合いになる（D-10 で一方向にした理由）。
/// 自分で動かした直後の動きは相手に送り返さないことで、それを断つ。
///
/// - 編集画面に付いてプレビューを動かした直後は、プレビューの動きを編集画面へ送らない
/// - プレビューが先導して編集画面を動かした直後は、編集画面の動きをプレビューへ返さない
///
/// 描き直しを起こさないよう参照型にしてある（スクロールのたびに値が変わるため）。
@MainActor
final class PreviewScrollFollow {

    /// 自分で動かした直後の動きを、相手からの返りとみなす長さ。
    static let echoWindow: TimeInterval = 0.5

    /// プレビューが先導しているあいだの、プレビューの上端の行。
    /// 編集画面ではなく、ここを上端の基準にする（解析し直したときの合わせ直しも）。
    private(set) var leadLine: Int?
    /// プレビューが先導して編集画面を送ったとき、その返りを待つ期限。
    private var editorEchoUntil: Date = .distantPast
    /// プレビューを自分で（編集画面に付いて）動かしたとき、その動きを待つ期限。
    private var previewEchoUntil: Date = .distantPast
    /// 最後に編集画面へ送った行。同じ行を何度も送らない。
    private var sentLine: Int?
    /// 最後に見たスクロールの位置。中身の描き直しではなく、本当に動いたときだけ見る。
    private var lastOffset: CGFloat?

    /// 組まれているブロックの上端（中身の頭からの位置）と、そのブロックが始まる行。
    var blockTops: [Int: CGFloat] = [:]
    var blockLines: [Int: Int] = [:]

    private let now: () -> Date

    init(now: @escaping () -> Date = Date.init) {
        self.now = now
    }

    /// プレビューを自分で動かす前に呼ぶ（編集画面に付いて行く・選択を見せる・解析し直し）。
    func previewWillScrollItself() {
        previewEchoUntil = now().addingTimeInterval(Self.echoWindow)
        sentLine = nil
    }

    /// 見出しへのリンクなど、プレビューが先導して動き、編集画面を送るとき。
    func previewLeads(to line: Int) {
        previewWillScrollItself()
        leadLine = line
        sentLine = line
        editorEchoUntil = now().addingTimeInterval(Self.echoWindow)
    }

    /// 編集画面の上端の行が変わった。プレビューを合わせるなら `true`。
    func shouldFollowEditor() -> Bool {
        guard leadLine != nil else { return true }
        if now() < editorEchoUntil {
            // 送った編集画面が付いて来る途中の行。文書の終わり近くでは
            // 編集画面が見出しを上端まで持って来られず手前で止まるので、
            // それに合わせるとプレビューが引き戻される。
            return false
        }
        // そのあとに編集画面が動かされた。いつもどおり付いて行く。
        leadLine = nil
        return true
    }

    /// プレビューのスクロールの位置が変わった。編集画面を送る行を返す。送らないなら `nil`。
    ///
    /// - Parameter offset: 見えている窓の上端が、中身の頭からどれだけ下にあるか。
    func previewDidScroll(offset: CGFloat) -> Int? {
        guard offset != lastOffset else { return nil }
        lastOffset = offset
        guard now() >= previewEchoUntil else { return nil }
        guard let line = topLine(at: offset) else {
            Trace.log("プレビュー同期: 上端 \(Int(offset)) にブロックが見つからない（測れたブロック \(blockTops.count) 個）")
            return nil
        }
        leadLine = line
        editorEchoUntil = now().addingTimeInterval(Self.echoWindow)
        guard line != sentLine else { return nil }
        sentLine = line
        return line
    }

    /// 一番上に見えているブロックの行。
    ///
    /// 窓の上端を越えて隠れかかっているもののうち一番下のもの。
    /// 無ければ（文書の頭で余白が見えている）、一番上のもの。
    func topLine(at offset: CGFloat) -> Int? {
        let tolerance: CGFloat = 1
        let id = blockTops.filter { $0.value <= offset + tolerance }.max { $0.value < $1.value }?.key
            ?? blockTops.min { $0.value < $1.value }?.key
        return id.flatMap { blockLines[$0] }
    }
}

/// 組まれているブロックの上端（中身の頭から）。行ごとに測ってまとめる。
struct PreviewBlockTopsKey: PreferenceKey {
    static let defaultValue: [Int: CGFloat] = [:]
    static func reduce(value: inout [Int: CGFloat], nextValue: () -> [Int: CGFloat]) {
        value.merge(nextValue()) { $1 }
    }
}

#if canImport(AppKit)
import AppKit

/// プレビューの NSScrollView を見張り、窓の上端の位置を知らせる。
///
/// SwiftUI の `ScrollView` は macOS では NSScrollView で、スクロールしても
/// 中身を組み直さない。`GeometryReader` で測っても位置が変わったと知らされない
/// （実測。SwiftUI 側だけで拾うなら `onScrollGeometryChange` だが macOS 15 から）。
struct PreviewScrollObserver: NSViewRepresentable {
    /// 見えている窓の上端が、中身の頭からどれだけ下にあるか。
    let onScroll: @MainActor (CGFloat) -> Void

    func makeNSView(context: Context) -> ObserverView {
        ObserverView()
    }

    func updateNSView(_ view: ObserverView, context: Context) {
        view.onScroll = onScroll
    }

    final class ObserverView: NSView {
        var onScroll: (@MainActor (CGFloat) -> Void)?
        private weak var observedClip: NSClipView?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            attach()
        }

        private func attach() {
            guard let scrollView = enclosingScrollView else { return }
            let clip = scrollView.contentView
            guard clip !== observedClip else { return }
            if let observedClip {
                NotificationCenter.default.removeObserver(
                    self, name: NSView.boundsDidChangeNotification, object: observedClip
                )
            }
            observedClip = clip
            Trace.log("プレビュー同期: プレビューのスクロールを見張る")
            clip.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(
                self, selector: #selector(clipDidScroll(_:)),
                name: NSView.boundsDidChangeNotification, object: clip
            )
        }

        @objc private func clipDidScroll(_ notification: Notification) {
            guard let clip = observedClip, let document = clip.documentView else { return }
            let visible = clip.documentVisibleRect
            // 中身の頭から下へ数える。座標が上向きの中身なら引っくり返す。
            let offset = document.isFlipped ? visible.minY : document.bounds.height - visible.maxY
            onScroll?(offset)
        }
    }
}
#endif
