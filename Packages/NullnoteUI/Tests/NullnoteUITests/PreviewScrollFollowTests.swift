import Foundation
import Testing
@testable import NullnoteUI

@Suite("編集画面とプレビューのスクロールの付いて行き方")
@MainActor
struct PreviewScrollFollowTests {

    /// 時計を手で進める。
    final class Clock {
        var now = Date(timeIntervalSinceReferenceDate: 0)
        func advance(_ seconds: TimeInterval) { now = now.addingTimeInterval(seconds) }
    }

    /// ブロック 1〜3（行 1・5・9）が、中身の頭から 18・100・150 にある。
    func make(_ clock: Clock) -> PreviewScrollFollow {
        let follow = PreviewScrollFollow(now: { clock.now })
        follow.blockLines = [1: 1, 2: 5, 3: 9]
        follow.blockTops = [1: 18, 2: 100, 3: 150]
        return follow
    }

    @Test("一番上に見えているのは、窓の上端を越えたもののうち一番下のブロック")
    func topLine() {
        let follow = make(Clock())
        #expect(follow.topLine(at: 120) == 5)
        // 文書の頭で余白が見えているときは、一番上のもの。
        #expect(follow.topLine(at: 0) == 1)
        // ちょうど上端に合わせたもの（`scrollTo` の直後）も上端とみなす。
        #expect(follow.topLine(at: 99.5) == 5)
        #expect(follow.topLine(at: 98) == 1)
    }

    @Test("プレビューを動かすと、一番上のブロックの行を編集画面へ送る。同じ行は二度送らない")
    func previewLeads() {
        let follow = make(Clock())
        #expect(follow.previewDidScroll(offset: 110) == 5)
        #expect(follow.previewDidScroll(offset: 120) == nil)
        #expect(follow.previewDidScroll(offset: 160) == 9)
        #expect(follow.leadLine == 9)
    }

    @Test("位置が変わっていなければ送らない（中身の描き直しだけでは動いていない）")
    func sameOffset() {
        let follow = make(Clock())
        #expect(follow.previewDidScroll(offset: 110) == 5)
        follow.blockTops = [1: 18, 2: 30, 3: 60]
        #expect(follow.previewDidScroll(offset: 110) == nil)
    }

    @Test("編集画面に付いてプレビューを動かした直後は、その動きを送り返さない")
    func noEchoToEditor() {
        let clock = Clock()
        let follow = make(clock)
        #expect(follow.shouldFollowEditor())
        follow.previewWillScrollItself()
        #expect(follow.previewDidScroll(offset: 110) == nil)

        // 少し経ってから動かしたのは、プレビューを触った動き。
        clock.advance(PreviewScrollFollow.echoWindow + 0.1)
        #expect(follow.previewDidScroll(offset: 115) == 5)
    }

    @Test("プレビューが先導した直後の編集画面の動きには合わせない。そのあとは付いて行く")
    func noEchoToPreview() {
        let clock = Clock()
        let follow = make(clock)
        #expect(follow.previewDidScroll(offset: 110) == 5)
        #expect(!follow.shouldFollowEditor())
        #expect(follow.leadLine == 5)

        clock.advance(PreviewScrollFollow.echoWindow + 0.1)
        #expect(follow.shouldFollowEditor())
        #expect(follow.leadLine == nil)
    }

    @Test("見出しへのリンクで送ったときも、編集画面の返りに引き戻されない")
    func headingJump() {
        let clock = Clock()
        let follow = make(clock)
        follow.previewLeads(to: 9)
        #expect(follow.leadLine == 9)
        // `scrollTo` で動いた分は、編集画面へ送り返さない。
        #expect(follow.previewDidScroll(offset: 150) == nil)
        // 文書の終わり近くで、編集画面が手前の行で止まって返ってきても合わせない。
        #expect(!follow.shouldFollowEditor())
        #expect(follow.leadLine == 9)
    }

    @Test("編集画面に付いて動いたあと、同じブロックへプレビューを戻したら送る")
    func resendAfterFollowingEditor() {
        let clock = Clock()
        let follow = make(clock)
        #expect(follow.previewDidScroll(offset: 110) == 5)
        clock.advance(PreviewScrollFollow.echoWindow + 0.1)
        // 編集画面が動かされ、プレビューが付いて行った。
        #expect(follow.shouldFollowEditor())
        follow.previewWillScrollItself()
        #expect(follow.previewDidScroll(offset: 0) == nil)
        clock.advance(PreviewScrollFollow.echoWindow + 0.1)
        // さっきと同じブロックへプレビューを戻す。編集画面は別の所にいるので送る。
        #expect(follow.previewDidScroll(offset: 112) == 5)
    }
}
