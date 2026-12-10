#if canImport(AppKit)
import AppKit
import SwiftUI

/// プレビューのテキストビューのうち、段落をまたぐ選択に加わるもの。
@MainActor
protocol PreviewSelectionMember: AnyObject {
    var selectableView: LinkHoverTextView? { get }
    /// この文字が本文のどこから来たか。
    var sourceIndex: PreviewSourceIndex { get }
    var selectionHandler: PreviewSelectionHandler? { get }
}

/// プレビューで、段落・見出し・リストの項目・表のマスをまたいで選ぶ（#020・D-81）。
///
/// **プレビューは段落ごとに別のテキストビュー。** 1つのビューの選択はその中でしか動かないので、
/// ドラッグはここで追い、選んだ範囲を**本文の位置**で持つ。各ビューは、その範囲のうち
/// 自分が受け持つところを選択にする（読み替えは `PreviewSourceIndex`）。
///
/// 本文の位置で持つのは、長い文書では見えていない段落のビューが作り直されるため。
/// 作り直されたビューは、加わるときに自分の分を選び直す。
///
/// ダブルクリック・Shift を押してのクリック・キーボードでの選択は、今までどおり
/// 1つのビューの中で動く（`NSTextView` に任せる）。そうして選んだときは、まとめた選択を外す。
@MainActor
final class PreviewSelectionGroup {

    private struct Entry {
        weak var member: (any PreviewSelectionMember)?
    }

    private var entries: [Entry] = []
    /// 選んでいる範囲（本文の位置）。nil はまとめた選択が無いとき。
    /// ドラッグを始めたばかりで長さ 0 のときも、まとめた選択の最中として扱う。
    private(set) var range: NSRange?
    /// こちらでビューの選択を書き換えている最中。このときの選択の変化は利用者の操作ではない。
    private(set) var isApplying = false
    /// ドラッグを始めたところ（本文の位置）。
    private var anchor = 0
    private var handler: PreviewSelectionHandler?
    private let reporter = Coalescer(delay: 0.05)
    /// 最後に知らせた範囲。同じことを二度知らせない。
    private var reported: NSRange?

    /// ⌘C で写す文字を作るための、組んだ結果と本文。
    private var blocks: [PreviewBlock] = []
    private var source = ""

    var isActive: Bool { range != nil }

    /// 写せるものを選んでいるか。
    var hasSelection: Bool { (range?.length ?? 0) > 0 }

    /// 組み直した。**位置が合わなくなるので、選択は外す。**
    func setDocument(blocks: [PreviewBlock], source: String) {
        self.blocks = blocks
        self.source = source
        if isActive { clear() }
    }

    // MARK: ビューの出入り

    /// ビューが作られた。まとめた選択の最中なら、自分の分を選ぶ。
    func register(_ member: any PreviewSelectionMember) {
        entries.removeAll { $0.member == nil }
        if !entries.contains(where: { $0.member === member }) {
            entries.append(Entry(member: member))
        }
        apply(to: member)
    }

    /// 文字や本文の位置が貼り直された。選び直す。
    func refresh(_ member: any PreviewSelectionMember) {
        apply(to: member)
    }

    // MARK: ドラッグ

    /// ビューの中が押された。始まりを本文の位置で控える。
    @discardableResult
    func beginTracking(in member: any PreviewSelectionMember, at windowPoint: NSPoint) -> Bool {
        guard let view = member.selectableView,
              let offset = member.sourceIndex.sourceOffset(
                forPreviewLocation: view.characterIndexForInsertion(at: view.convert(windowPoint, from: nil))
              )
        else { return false }
        handler = member.selectionHandler
        anchor = offset
        range = NSRange(location: offset, length: 0)
        applyAll()
        return true
    }

    /// ドラッグで伸ばした。押さえている場所にいちばん近いビューの文字まで選ぶ。
    func extendTracking(to windowPoint: NSPoint, in window: NSWindow) {
        guard range != nil, let offset = sourceOffset(nearest: windowPoint, in: window) else { return }
        let next = NSRange(location: min(anchor, offset), length: abs(offset - anchor))
        guard next != range else { return }
        range = next
        applyAll()
        reporter.schedule { [weak self] in self?.report() }
    }

    /// マウスを離した。何も選ばずに離したら（ただのクリック）、まとめた選択を終える。
    func endTracking() {
        guard let range else { return }
        if range.length == 0 {
            self.range = nil
            applyAll()
        }
        report()
    }

    /// プレビューの文字をすべて選ぶ（⌘A）。
    func selectAll(from member: any PreviewSelectionMember) {
        handler = member.selectionHandler
        let length = (source as NSString).length
        guard length > 0 else { return }
        anchor = 0
        range = NSRange(location: 0, length: length)
        applyAll()
        report()
    }

    /// まとめた選択を外す（外をクリックした、焦点がほかへ移った）。**すぐに**知らせる。
    ///
    /// 間引くと、続けてほかの段落で選んだ知らせより後に届き、そちらの色を消してしまう（D-78）。
    func clear() {
        guard range != nil else { return }
        range = nil
        applyAll()
        reported = nil
        handler?.report(nil)
    }

    /// あるビューで、`NSTextView` 自身が選択を変えた（ダブルクリックなど）。
    /// まとめた選択は外し、ほかのビューの選択も外す。知らせはそのビューが出す。
    func nativeSelectionChanged(in member: any PreviewSelectionMember) {
        guard range != nil else { return }
        range = nil
        for case let other? in entries.map(\.member) where other !== member {
            apply(to: other)
        }
        if let view = member.selectableView {
            (view.layoutManager as? InlineCodeLayoutManager)?.drawsSelectionAsActive = false
        }
        reported = nil
    }

    /// ⌘C で写す文字。
    func copyText() -> String? {
        guard let range, range.length > 0 else { return nil }
        return PreviewCopyText.text(of: range, in: blocks, source: source)
    }

    // MARK: 中身

    private func report() {
        let current = range.flatMap { $0.length > 0 ? $0 : nil }
        guard current != reported else { return }
        reported = current
        handler?.report(current)
    }

    private func applyAll() {
        entries.removeAll { $0.member == nil }
        for case let member? in entries.map(\.member) {
            apply(to: member)
        }
    }

    /// 選んでいる範囲のうち、このビューが受け持つところを選択にする。
    private func apply(to member: any PreviewSelectionMember) {
        guard let view = member.selectableView else { return }
        let layoutManager = view.layoutManager as? InlineCodeLayoutManager
        /// まとめた選択に加わっていたか。
        let wasJoined = layoutManager?.drawsSelectionAsActive ?? false
        layoutManager?.drawsSelectionAsActive = range != nil
        let length = view.textStorage?.length ?? 0
        let current = view.selectedRange()
        var local = NSRange(location: min(current.location, length), length: 0)
        if let range, range.length > 0 {
            let ranges = member.sourceIndex.previewRanges(forSource: [range])
            if let first = ranges.first, let last = ranges.last {
                local = NSIntersectionRange(NSUnionRange(first, last), NSRange(location: 0, length: length))
            }
        } else if range == nil, !wasJoined {
            // まとめた選択が無い。このビューが自分で選んだもの（ダブルクリックなど）には触らない。
            return
        }
        guard local != current else { return }
        isApplying = true
        view.setSelectedRange(local)
        isApplying = false
    }

    /// 窓の中の点に、いちばん近いビューの文字の位置（本文の位置）。
    ///
    /// 段落のあいだの余白やリストの印の上にいるときも、近いビューに寄せる。
    /// ビューより上なら頭、下なら終わり、横に外れていれば同じ高さの行の端。
    private func sourceOffset(nearest point: NSPoint, in window: NSWindow) -> Int? {
        var best: (member: any PreviewSelectionMember, view: LinkHoverTextView, rect: NSRect, dy: CGFloat, dx: CGFloat)?
        for case let member? in entries.map(\.member) {
            guard let view = member.selectableView, view.window === window,
                  !view.isHiddenOrHasHiddenAncestor, member.sourceIndex.sourceBounds != nil
            else { continue }
            // 窓の座標は下から上へ数える。
            let rect = view.convert(view.bounds, to: nil)
            let dy = max(rect.minY - point.y, 0, point.y - rect.maxY)
            let dx = max(rect.minX - point.x, 0, point.x - rect.maxX)
            if let current = best, (current.dy, current.dx) <= (dy, dx) { continue }
            best = (member, view, rect, dy, dx)
        }
        guard let best else { return nil }
        let length = best.view.textStorage?.length ?? 0
        let location: Int
        if point.y > best.rect.maxY {
            location = 0
        } else if point.y < best.rect.minY {
            location = length
        } else {
            let clamped = NSPoint(
                x: min(max(point.x, best.rect.minX), best.rect.maxX),
                y: point.y
            )
            location = best.view.characterIndexForInsertion(at: best.view.convert(clamped, from: nil))
        }
        return best.member.sourceIndex.sourceOffset(forPreviewLocation: location)
    }
}

private struct PreviewSelectionGroupKey: EnvironmentKey {
    static let defaultValue: PreviewSelectionGroup? = nil
}

extension EnvironmentValues {
    /// プレビューの段落をまたぐ選択をまとめるもの。
    var previewSelectionGroup: PreviewSelectionGroup? {
        get { self[PreviewSelectionGroupKey.self] }
        set { self[PreviewSelectionGroupKey.self] = newValue }
    }
}
#endif
