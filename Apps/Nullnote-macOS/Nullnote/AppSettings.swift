import Foundation
import NullnoteUI

enum AppSettings {
    /// `UserDefaults` のキー。`@AppStorage` の綴り間違いを1か所に閉じ込める。
    static let fontSizeKey = "editorFontSize"
    static let appearanceKey = "editorAppearance"
    static let lineNumbersKey = "editorShowsLineNumbers"
    static let titleSyncKey = "syncsTitleWithFileName"
    static let newlineStyleKey = "previewNewlineStyle"
    /// 1.3 までの「普通の改行でも改行する」。`newlineStyleKey` に引き継いだら消す（D-74）。
    private static let legacyBreaksOnNewlineKey = "previewBreaksOnNewline"
    static let indentStyleKey = "editorIndentStyle"
    static let autoLinksURLsKey = "editorAutoLinksURLs"
    static let addsHardBreakKey = "editorAddsHardBreakOnNewline"
    static let ignoresWhitespaceKey = "mergeIgnoresWhitespace"
    static let mermaidLightThemeKey = "previewMermaidLightTheme"
    static let mermaidDarkThemeKey = "previewMermaidDarkTheme"
    static let htmlImageStyleKey = "htmlExportImageStyle"

    /// 保存パネルを最初から詳細表示（ファイルブラウザ）で開かせる AppKit のキー。
    ///
    /// 2つあるのは AppKit が世代の違う綴りを持っているため。
    /// **どちらが効いたかまでは切り分けていない**ので、両方書いている。
    private static let savePanelExpansionKeys = [
        "NSNavPanelExpandedStateForSaveMode",
        "NSNavPanelExpandedStateForSaveMode2",
    ]

    /// 上のキーをもう書いたか、という印。
    private static let savePanelExpansionSeededKey = "seededSavePanelExpansion"

    /// 起動時に一度だけ呼ぶ。
    ///
    /// `register` は「ユーザーがまだ選んでいないときの既定値」を与えるだけなので、
    /// あとでユーザーが自分で変えれば、そちらが優先される。
    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            // 行番号は最初から出す。要らない人は設定画面で消せる。
            lineNumbersKey: true,

            // ファイル名と見出しの同期は**切ってある**。
            // 本文を黙って書き換える動きなので、選んだ人にだけ効かせる。
            titleSyncKey: false,

            // 普通の改行は **Markdown どおり**前の行につなげる。
            // 折り返す・段落を分けるは Markdown の決まりから外れる見え方なので、選んだ人にだけ効かせる。
            // 他のツールで開いたときと見え方が揃う（D-74）。
            newlineStyleKey: NewlineStyle.markdown.rawValue,

            // Tab でリストを深くするときの1段ぶん。**スペース4つを既定にする。**
            // Markdown のファイルとしてはスペースが多数派で、`markdownlint` の
            // `MD010` は既定でタブを咎める。見る側のタブ幅設定にも左右されない。
            // タブがよければ設定画面で選べる（D-39）。
            indentStyleKey: IndentStyle.fourSpaces.rawValue,

            // 打った URL を `[URL](URL)` に書き換えるのは**切ってある**（#M0041）。
            // 文字列として URL を書きたいときに、黙って書き換わると困る。
            // プレビューでは、書き換えなくても裸の URL がリンクになる。
            autoLinksURLsKey: false,

            // 改行のときに行末へ半角スペース2つを入れるのは**切ってある**（#015・D-79）。
            // 打った本文に文字を足す動きなので、選んだ人にだけ効かせる（D-33）。
            addsHardBreakKey: false,

            // 空白の量だけの食い違いで印を出さないのは**入れてある**。
            // 印は人の手を止めるものなので、意味の変わらない違いで出したくない。
            // 行頭のインデントと行末は無視しないので、Markdown の意味は壊れない（D-47）。
            ignoresWhitespaceKey: true,

            // mermaid の図のテーマ。ライトは **neutral**、ダークは **dark**（D-70）。
            // mermaid の既定（default）は紫・黄緑・黄が混ざり、本文の地から浮く。
            mermaidLightThemeKey: MermaidTheme.lightDefault.rawValue,
            mermaidDarkThemeKey: MermaidTheme.darkDefault.rawValue,

            // HTML の書き出しでは、画像と図を**頁の中に埋める**（D-84・D-85）。
            // 1つのファイルで完結し、送るときに画像を渡し忘れない。
            htmlImageStyleKey: HTMLImageStyle.embedded.rawValue,
        ])

        migrateBreaksOnNewline()
        seedSavePanelExpansion()
    }

    /// 1.3 までのチェックボックスの値を、改行の扱いの3択に引き継ぐ（D-74）。
    ///
    /// 入れていた人は「改行で折り返す」、外していた人は「Markdown どおり」（既定のまま）。
    /// **どちらの人も見え方は変わらない。** 引き継いだら古いキーは消す。
    private static func migrateBreaksOnNewline() {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: legacyBreaksOnNewlineKey) != nil else { return }
        if defaults.bool(forKey: legacyBreaksOnNewlineKey),
           defaults.object(forKey: newlineStyleKey) == nil {
            defaults.set(NewlineStyle.lineBreak.rawValue, forKey: newlineStyleKey)
        }
        defaults.removeObject(forKey: legacyBreaksOnNewlineKey)
    }

    /// 保存パネルを、初回起動のときだけ詳細表示にしておく。
    ///
    /// 折りたたみ表示だと保存先が「場所」ポップアップだけになり、階層を辿れない。
    /// 書類アプリで保存先を選べないのは困るので、最初はブラウザを開いた状態にする。
    ///
    /// **`register(defaults:)` では効かない。** 登録ドメインはプロセスのメモリ上にしか無く、
    /// ディスクには書かれない。ところがサンドボックスアプリの保存パネルは別プロセス
    /// （`com.apple.appkit.xpc.openAndSavePanelService`）で動いていて、
    /// 読めるのは**永続化された設定だけ**。登録ドメインは見えない（実測。B-16）。
    ///
    /// だから実際の値を書く。ただし**書くのは一度きり**。
    /// パネルは閉じるときに自分でこのキーを上書きするので、毎回書くと
    /// 「折りたたんだままでいい」という利用者の選択を、起動のたびに踏み潰すことになる。
    private static func seedSavePanelExpansion() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: savePanelExpansionSeededKey) else { return }

        for key in savePanelExpansionKeys {
            defaults.set(true, forKey: key)
        }
        defaults.set(true, forKey: savePanelExpansionSeededKey)
    }
}
