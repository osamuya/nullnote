#if canImport(AppKit)
import AppKit
import SwiftUI
import Testing
@testable import NullnoteUI

/// プレビューで段落・リストの項目をまたいで選ぶ（#020）。
///
/// 以前は1つのテキストビューの中でしか選べず、リストの項目をまたぐと止まった。
/// ドラッグはまとめ役（`PreviewSelectionGroup`）が追うので、押した点と離した点を渡して確かめる。
/// 前面にあると答える窓。テストの実行環境では窓を前面にできないため。
private final class KeyWindow: NSWindow {
    override var isKeyWindow: Bool { true }
}

@Suite("段落をまたぐ選択（画面）")
@MainActor
struct PreviewMultiBlockSelectionTests {

    static let source = "はじめの段落です。\n\n- りんごを買う\n- みかんを買う\n- ぶどうを買う\n\n終わりの段落です。\n\n```swift\nlet value = 1\nprint(value)\n```\n"

    private struct Harness: View {
        @State var link = SelectionLink()
        let text: String

        var body: some View {
            HStack(spacing: 0) {
                MarkdownEditorView(
                    text: .constant(text), theme: .standard(appearance: .light),
                    selectionMarks: link.editorMarks,
                    markReveal: link.editorReveal,
                    onSelectionChange: { ranges, line in link.editorSelectionChanged(ranges, line: line) }
                )
                MarkdownPreview(
                    source: text, theme: .standard(appearance: .light),
                    selectionMarks: link.previewMarks,
                    selectionReveal: link.previewReveal,
                    onSelectionChange: PreviewSelectionHandler { link.previewSelectionChanged($0) }
                )
            }
            .frame(width: 900, height: 400)
        }
    }

    private func makeWindow() async throws -> (NSWindow, NSView) {
        let window = KeyWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 400),
            styleMask: [.titled], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Harness(text: Self.source))
        window.orderFront(nil)
        let root = try #require(window.contentView)
        await wait { previewViews(in: root).count >= 6 }
        return (window, root)
    }

    @discardableResult
    private func wait(until condition: () -> Bool) async -> Bool {
        for _ in 0..<60 {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return condition()
    }

    private func textViews<T: NSTextView>(_ type: T.Type, in view: NSView) -> [T] {
        var found: [T] = []
        if let match = view as? T { found.append(match) }
        for child in view.subviews { found += textViews(type, in: child) }
        return found
    }

    private func previewViews(in root: NSView) -> [LinkHoverTextView] {
        textViews(LinkHoverTextView.self, in: root).filter { !$0.string.isEmpty }
    }

    private func preview(containing text: String, in root: NSView) throws -> LinkHoverTextView {
        try #require(previewViews(in: root).first { $0.string.contains(text) })
    }

    /// その文字の頭（`atEnd` なら終わり）の、窓の中の点。
    private func point(of text: String, in view: NSTextView, atEnd: Bool = false) -> NSPoint {
        let range = (view.string as NSString).range(of: text)
        let layoutManager = view.layoutManager!
        let glyphs = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        let rect = layoutManager.boundingRect(forGlyphRange: glyphs, in: view.textContainer!)
        let x = atEnd ? rect.maxX - 1 : rect.minX + 1
        return view.convert(NSPoint(x: x, y: rect.midY), to: nil)
    }

    private func isMarked(_ textView: NSTextView, at location: Int) -> Bool {
        textView.layoutManager?.temporaryAttribute(
            .backgroundColor, atCharacterIndex: location, effectiveRange: nil
        ) != nil
    }

    /// `from` の頭を押し、`to` の終わりまでドラッグして離す。
    private func drag(
        from: String, in start: LinkHoverTextView, to: String, in end: LinkHoverTextView, window: NSWindow
    ) throws -> PreviewSelectionGroup {
        let group = try #require(start.selectionGroup)
        let member = try #require(start.selectionMember)
        window.makeFirstResponder(start)
        #expect(group.beginTracking(in: member, at: point(of: from, in: start)))
        group.extendTracking(to: point(of: to, in: end, atEnd: true), in: window)
        group.endTracking()
        return group
    }

    @Test("リストの項目をまたいで選べ、編集画面にも一続きで色が付く")
    func acrossListItems() async throws {
        let (window, root) = try await makeWindow()
        defer { window.close() }
        let first = try preview(containing: "りんご", in: root)
        let middle = try preview(containing: "みかん", in: root)
        let last = try preview(containing: "ぶどう", in: root)

        let group = try drag(from: "ごを", in: first, to: "ぶどう", in: last, window: window)

        #expect((first.string as NSString).substring(with: first.selectedRange()) == "ごを買う")
        #expect(middle.selectedRange() == NSRange(location: 0, length: (middle.string as NSString).length))
        #expect((last.string as NSString).substring(with: last.selectedRange()) == "ぶどう")
        // 選んでいない段落は選ばれない。
        #expect(try preview(containing: "はじめ", in: root).selectedRange().length == 0)

        let editor = try #require(textViews(FocusReportingTextView.self, in: root).first)
        let source = Self.source as NSString
        #expect(await wait { isMarked(editor, at: source.range(of: "ごを").location) })
        // 項目のあいだの `- ` も一続きに塗る。
        #expect(isMarked(editor, at: source.range(of: "- みかん").location))
        #expect(!isMarked(editor, at: NSMaxRange(source.range(of: "ぶどう"))))

        #expect(group.copyText() == "ごを買う\n• みかんを買う\n• ぶどう")
    }

    @Test("下から上へドラッグしても選べる")
    func upward() async throws {
        let (window, root) = try await makeWindow()
        defer { window.close() }
        let top = try preview(containing: "はじめ", in: root)
        let bottom = try preview(containing: "終わり", in: root)
        let group = try #require(bottom.selectionGroup)
        let member = try #require(bottom.selectionMember)

        window.makeFirstResponder(bottom)
        group.beginTracking(in: member, at: point(of: "段落", in: bottom, atEnd: true))
        group.extendTracking(to: point(of: "段落", in: top), in: window)
        group.endTracking()

        #expect(group.copyText() == "段落です。\n\n• りんごを買う\n• みかんを買う\n• ぶどうを買う\n\n終わりの段落")
    }

    @Test("段落のあいだの余白までドラッグしたら、手前の段落の終わりまで")
    func dragIntoGap() async throws {
        let (window, root) = try await makeWindow()
        defer { window.close() }
        let top = try preview(containing: "はじめ", in: root)
        let group = try #require(top.selectionGroup)
        let member = try #require(top.selectionMember)

        window.makeFirstResponder(top)
        group.beginTracking(in: member, at: point(of: "段落", in: top))
        // 段落のすぐ下（次のリストより上）。窓の座標は下へ行くほど小さい。
        let frame = top.convert(top.bounds, to: nil)
        group.extendTracking(to: NSPoint(x: frame.midX, y: frame.minY - 2), in: window)
        group.endTracking()

        #expect(group.copyText() == "段落です。")
    }

    @Test("外をクリックすると、またいだ選択がまとめて外れ、編集画面の色も消える")
    func outsideClickClearsAll() async throws {
        let (window, root) = try await makeWindow()
        defer { window.close() }
        let first = try preview(containing: "りんご", in: root)
        let last = try preview(containing: "ぶどう", in: root)
        let group = try drag(from: "りんご", in: first, to: "ぶどう", in: last, window: window)

        let editor = try #require(textViews(FocusReportingTextView.self, in: root).first)
        let marked = (Self.source as NSString).range(of: "みかん").location
        #expect(await wait { isMarked(editor, at: marked) })

        // 終わりの段落の下の余白を押した。
        let bottom = try preview(containing: "終わり", in: root)
        let below = bottom.convert(NSPoint(x: bottom.bounds.midX, y: bottom.bounds.maxY + 40), to: nil)
        first.handleMouseDown(at: below, in: window)

        #expect(!group.isActive)
        #expect(first.selectedRange().length == 0)
        #expect(last.selectedRange().length == 0)
        #expect(await wait { !isMarked(editor, at: marked) })
    }

    @Test("⌘A でプレビュー全体を選ぶ")
    func selectAll() async throws {
        let (window, root) = try await makeWindow()
        defer { window.close() }
        let middle = try preview(containing: "みかん", in: root)
        window.makeFirstResponder(middle)
        middle.selectAll(nil)

        for view in previewViews(in: root) {
            #expect(view.selectedRange().length == (view.string as NSString).length)
        }
        let group = try #require(middle.selectionGroup)
        #expect(group.copyText()?.hasPrefix("はじめの段落です。\n\n• りんご") == true)
        #expect(group.copyText()?.hasSuffix("• ぶどうを買う\n\n終わりの段落です。\n\nlet value = 1\nprint(value)") == true)
    }

    @Test("ダブルクリックのように NSTextView 自身が選んだら、またいだ選択は外れる")
    func nativeSelectionTakesOver() async throws {
        let (window, root) = try await makeWindow()
        defer { window.close() }
        let first = try preview(containing: "りんご", in: root)
        let last = try preview(containing: "ぶどう", in: root)
        let group = try drag(from: "りんご", in: first, to: "ぶどう", in: last, window: window)

        // 焦点のある段落で、NSTextView が選び直した。
        first.setSelectedRange((first.string as NSString).range(of: "買う"))

        #expect(!group.isActive)
        #expect(last.selectedRange().length == 0)
        #expect((first.string as NSString).substring(with: first.selectedRange()) == "買う")
    }

    @Test("ただのクリックでは何も選ばない")
    func plainClick() async throws {
        let (window, root) = try await makeWindow()
        defer { window.close() }
        let first = try preview(containing: "りんご", in: root)
        let group = try #require(first.selectionGroup)
        let member = try #require(first.selectionMember)
        window.makeFirstResponder(first)
        group.beginTracking(in: member, at: point(of: "ごを", in: first))
        group.endTracking()

        #expect(!group.isActive)
        #expect(group.copyText() == nil)
        #expect(first.selectedRange().length == 0)
    }
    /// 焦点の無い段落の選択が灰色のままだった（2026-12-10 に実物で確認）。
    /// 塗りの色は `fillBackgroundRectArray` の引数ではなく、呼ぶ前に設定された色で決まる。
    @Test("またいで選ぶと、焦点の無い段落も選択の色で塗る")
    func unfocusedParagraphsUseSelectionColor() async throws {
        let (window, root) = try await makeWindow()
        defer { window.close() }
        let first = try preview(containing: "りんご", in: root)
        let middle = try preview(containing: "みかん", in: root)
        let last = try preview(containing: "ぶどう", in: root)
        _ = try drag(from: "りんご", in: first, to: "ぶどう", in: last, window: window)

        func pixel(_ view: NSView) throws -> NSColor {
            let rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: rep)
            return try #require(rep.colorAt(x: 2, y: rep.pixelsHigh / 2)?.usingColorSpace(.sRGB))
        }
        // 焦点のある段落は、もともと選択の色で塗られる。ほかの段落も同じ色になる。
        let focused = try pixel(first)
        for view in [middle, last] {
            let color = try pixel(view)
            #expect(abs(color.redComponent - focused.redComponent) < 0.01)
            #expect(abs(color.greenComponent - focused.greenComponent) < 0.01)
            #expect(abs(color.blueComponent - focused.blueComponent) < 0.01)
        }
        // 灰色（焦点の無い選択の色）ではない。
        let gray = try #require(NSColor.unemphasizedSelectedTextBackgroundColor.usingColorSpace(.sRGB))
        let isGray = abs(focused.redComponent - gray.redComponent) < 0.01
            && abs(focused.blueComponent - gray.blueComponent) < 0.01
        #expect(!isGray)
    }

    @Test("編集画面でコードブロックの中を選ぶと、プレビューのコードに色が付く")
    func editorToCodeBlock() async throws {
        let (window, root) = try await makeWindow()
        defer { window.close() }
        let editor = try #require(textViews(FocusReportingTextView.self, in: root).first)
        let code = try preview(containing: "print", in: root)

        window.makeFirstResponder(editor)
        editor.setSelectedRange((Self.source as NSString).range(of: "value = 1"))

        let shown = code.string as NSString
        #expect(await wait { isMarked(code, at: shown.range(of: "value = 1").location) })
        #expect(!isMarked(code, at: shown.range(of: "let").location))
        #expect(!isMarked(code, at: shown.range(of: "print").location))
    }

    @Test("プレビューでコードブロックの中を選ぶと、編集画面の同じ文字に色が付く")
    func codeBlockToEditor() async throws {
        let (window, root) = try await makeWindow()
        defer { window.close() }
        let editor = try #require(textViews(FocusReportingTextView.self, in: root).first)
        let code = try preview(containing: "print", in: root)

        window.makeFirstResponder(code)
        code.setSelectedRange((code.string as NSString).range(of: "print"))

        let source = Self.source as NSString
        #expect(await wait { isMarked(editor, at: source.range(of: "print").location) })
        #expect(!isMarked(editor, at: source.range(of: "```swift").location))
    }

    @Test("段落からコードブロックの途中までまたいで選び、コピーする")
    func acrossIntoCodeBlock() async throws {
        let (window, root) = try await makeWindow()
        defer { window.close() }
        let paragraph = try preview(containing: "終わり", in: root)
        let code = try preview(containing: "print", in: root)
        let group = try drag(from: "段落", in: paragraph, to: "let value", in: code, window: window)

        #expect((code.string as NSString).substring(with: code.selectedRange()) == "let value")
        #expect(group.copyText() == "段落です。\n\nlet value")
    }
}
#endif
