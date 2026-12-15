import MarkdownCore
import NullnoteUI
import SwiftUI

@main
struct NullnoteApp: App {

    /// 設定は絞る。増やすときは本当に要るか一度立ち止まること。
    @AppStorage(AppSettings.fontSizeKey)
    private var fontSize: Double = Double(MarkdownTheme.defaultFontSize)

    @AppStorage(AppSettings.appearanceKey)
    private var appearance: MarkdownAppearance = .system

    @AppStorage(AppSettings.lineNumbersKey)
    private var showsLineNumbers = false

    @AppStorage(AppSettings.titleSyncKey)
    private var syncsTitleWithFileName = false

    @AppStorage(AppSettings.newlineStyleKey)
    private var newlineStyle: NewlineStyle = .markdown
    @AppStorage(AppSettings.indentStyleKey)
    private var indentStyle: IndentStyle = .fourSpaces
    @AppStorage(AppSettings.autoLinksURLsKey)
    private var autoLinksURLs = false
    @AppStorage(AppSettings.addsHardBreakKey)
    private var addsHardBreakOnNewline = false
    @AppStorage(AppSettings.ignoresWhitespaceKey)
    private var ignoresWhitespace = true
    @AppStorage(AppSettings.mermaidLightThemeKey)
    private var mermaidLightTheme: MermaidTheme = .lightDefault
    @AppStorage(AppSettings.mermaidDarkThemeKey)
    private var mermaidDarkTheme: MermaidTheme = .darkDefault
    @AppStorage(AppSettings.htmlImageStyleKey)
    private var htmlImageStyle: HTMLImageStyle = .embedded

    init() {
        AppSettings.registerDefaults()
        // 前に許可をもらったフォルダを、また読めるようにする。
        MainActor.assumeIsolated {
            FolderAccess.restoreAll()
            // 外観が外れる瞬間を見張る（#M0025）。`NULLNOTE_TRACE=1` のときだけ動く。
            AppearanceTrace.start()
        }
    }

    /// ボタンやトグルの色。
    ///
    /// **OS のアクセントカラーに従わせない。** 従わせると、利用者の設定しだいで
    /// ツールバーのボタンの色が変わる。配色を1組に決めている以上、ここも自分で持つ。
    private var control: Color {
        Color(platform: MarkdownTheme.standard(appearance: appearance).control)
    }

    var body: some Scene {
        DocumentGroup(newDocument: MarkdownDocument()) { file in
            DocumentView(
                document: file.$document,
                fileURL: file.fileURL,
                fontSize: $fontSize,
                appearance: appearance,
                showsLineNumbers: showsLineNumbers,
                syncsTitleWithFileName: syncsTitleWithFileName,
                newlineStyle: newlineStyle,
                indentStyle: indentStyle,
                autoLinksURLs: autoLinksURLs,
                addsHardBreakOnNewline: addsHardBreakOnNewline,
                ignoresWhitespace: ignoresWhitespace,
                mermaidThemes: MermaidThemes(light: mermaidLightTheme, dark: mermaidDarkTheme)
            )
            .tint(control)
            // 画像が読めなかったときに、フォルダの閲覧を頼めるようにする。
            .imageAccessRequester(ImageAccessRequester { folder in
                await FolderAccess.request(for: folder)
            })
        }
        .commands {
            CommandGroup(after: .sidebar) {
                ToggleOutlineButton()
                TogglePreviewButton()
                Divider()
            }
            // ファイルメニューの終わりに置く。「Finder で表示」は macOS の定型句。
            CommandGroup(after: .saveItem) {
                Divider()
                ExportMenu()
                Divider()
                RevealInFinderButton()
                CopyPathButtons()
            }
            // 検索は編集メニューの、カット・コピー・ペーストの下。macOS の定位置。
            CommandGroup(after: .pasteboard) {
                Divider()
                FindButtons()
                Divider()
                SelectionButtons()
            }
            CommandGroup(after: .textEditing) {
                Divider()
                Button("文字を大きく") {
                    fontSize = min(fontSize + 1, Double(MarkdownTheme.maximumFontSize))
                }
                .keyboardShortcut("+", modifiers: .command)

                Button("文字を小さく") {
                    fontSize = max(fontSize - 1, Double(MarkdownTheme.minimumFontSize))
                }
                .keyboardShortcut("-", modifiers: .command)

                Button("文字サイズを戻す") {
                    fontSize = Double(MarkdownTheme.defaultFontSize)
                }
                .keyboardShortcut("0", modifiers: .command)
            }
            // 既定の「Nullnote ヘルプ」は「ヘルプは利用できません」を出すだけなので差し替える。
            // 検索欄は macOS が付けるので、項目を差し替えても残る。
            CommandGroup(replacing: .help) {
                HelpButton()
            }
        }

        Settings {
            SettingsView(
                fontSize: $fontSize,
                appearance: $appearance,
                showsLineNumbers: $showsLineNumbers,
                syncsTitleWithFileName: $syncsTitleWithFileName,
                newlineStyle: $newlineStyle,
                indentStyle: $indentStyle,
                autoLinksURLs: $autoLinksURLs,
                addsHardBreakOnNewline: $addsHardBreakOnNewline,
                ignoresWhitespace: $ignoresWhitespace,
                mermaidLightTheme: $mermaidLightTheme,
                mermaidDarkTheme: $mermaidDarkTheme,
                htmlImageStyle: $htmlImageStyle
            )
            .tint(control)
        }
    }
}

private struct ToggleOutlineButton: View {

    @FocusedValue(\.outlineVisibility) private var visibility

    var body: some View {
        Button(visibility?.wrappedValue == true ? "目次を隠す" : "目次を表示") {
            visibility?.wrappedValue.toggle()
        }
        .keyboardShortcut("s", modifiers: [.control, .command])
        .disabled(visibility == nil)
    }
}

/// 検索・次を検索・前を検索。
///
/// 3つとも前面のウインドウの検索状態に触るので、1つの `View` にまとめて
/// `@FocusedValue` を1回だけ読む。
private struct FindButtons: View {

    @FocusedValue(\.searchCommands) private var commands

    var body: some View {
        Button("検索…") { commands?.open() }
            .keyboardShortcut("f", modifiers: .command)
            .disabled(commands == nil)

        Button("次を検索") { commands?.next() }
            .keyboardShortcut("g", modifiers: .command)
            .disabled(commands?.hasMatches != true)

        Button("前を検索") { commands?.previous() }
            .keyboardShortcut("g", modifiers: [.command, .shift])
            .disabled(commands?.hasMatches != true)
    }
}

/// 書類のあるフォルダを Finder で開く。
///
/// タイトルの右クリック（プロキシアイコン）でも同じことができるが、
/// **知らないと気づけない**ので、メニューにも出す。
/// ファイル ▸ 書き出す（HTML は #027、PDF は #028）。
private struct ExportMenu: View {

    @FocusedValue(\.fileCommands) private var commands

    var body: some View {
        Menu("書き出す") {
            Button("HTML…") { commands?.exportHTML() }
            Button("PDF…") { commands?.exportPDF() }
        }
        .disabled(commands == nil)
    }
}

private struct RevealInFinderButton: View {

    @FocusedValue(\.fileCommands) private var commands

    var body: some View {
        Button("Finder で表示") { commands?.revealInFinder() }
            .keyboardShortcut("r", modifiers: [.option, .command])
            .disabled(commands?.hasFile != true)
    }
}

/// 開いているファイルの場所をコピーする（#M0028）。
///
/// **タイトルの右クリックには足せない。** あれは macOS が作るメニューで、
/// 項目を差し込む口が無い（D-45）。本文の右クリックと、ここに置く。
///
/// Nullnote には「プロジェクト」が無いので、**相対パスは出さない**。
private struct CopyPathButtons: View {

    @FocusedValue(\.fileCommands) private var commands

    var body: some View {
        // Finder の「パス名としてコピー」と同じ ⌥⌘C。
        Button("フルパスをコピー") { commands?.copyPath() }
            .keyboardShortcut("c", modifiers: [.option, .command])
            .disabled(commands?.hasFile != true)

        Button("フォルダのパスをコピー") { commands?.copyFolderPath() }
            .disabled(commands?.hasFile != true)

        Button("ファイル名をコピー") { commands?.copyFileName() }
            .disabled(commands?.hasFile != true)
    }
}

/// 同じ語を選ぶ。置換の代わりに使う。
private struct SelectionButtons: View {

    @FocusedValue(\.selectionCommands) private var commands

    var body: some View {
        Button("同じ語を選ぶ") { commands?.selectNext() }
            .keyboardShortcut("d", modifiers: .command)
            .disabled(commands == nil)

        Button("同じ語を全部選ぶ") { commands?.selectAll() }
            .keyboardShortcut("g", modifiers: [.control, .command])
            .disabled(commands == nil)

        Divider()

        // 選んだところを記法で囲む。選択が無ければ記法だけ置いて、あいだにカーソル。
        // 記号キー（選んで `*` を押す）でも同じことができるが、
        // **メニューに出しておかないと、機能があること自体に気づけない。**
        Button("太字") { commands?.wrap(.strong) }
            .keyboardShortcut("b", modifiers: .command)
            .disabled(commands == nil)

        Button("斜体") { commands?.wrap(.emphasis) }
            .keyboardShortcut("i", modifiers: .command)
            .disabled(commands == nil)

        Button("コード") { commands?.wrap(.code) }
            .keyboardShortcut("e", modifiers: .command)
            .disabled(commands == nil)

        Button("取り消し線") { commands?.wrap(.strikethrough) }
            .keyboardShortcut("x", modifiers: [.command, .shift])
            .disabled(commands == nil)

        Button("リンク") { commands?.wrap(.link) }
            .keyboardShortcut("k", modifiers: .command)
            .disabled(commands == nil)
    }
}

private struct TogglePreviewButton: View {

    @FocusedValue(\.previewVisibility) private var visibility

    var body: some View {
        Button(visibility?.wrappedValue == true ? "プレビューを隠す" : "プレビューを表示") {
            visibility?.wrappedValue.toggle()
        }
        .keyboardShortcut("p", modifiers: [.command, .shift])
        .disabled(visibility == nil)
    }
}

/// sabanote.com のヘルプをブラウザで開く（#M0037、D-73）。
///
/// **本文はアプリに持たない。** アプリを出し直さなくても直せるように、
/// sabanote.com の1ページだけを正とする。
private struct HelpButton: View {

    var body: some View {
        // 名前とショートカット（⌘?）は macOS の既定の項目に合わせる。
        Button("Nullnote ヘルプ") { NSWorkspace.shared.open(Self.url) }
            .keyboardShortcut("?", modifiers: .command)
    }

    /// アプリの表示言語でヘルプを開く URL。
    ///
    /// サイトは日本語と英語しか持たないので、日本語のとき以外は英語にする。
    /// `?setlang=` を付けるのは、アプリだけ言語を変えている人（「言語と地域」の
    /// アプリごとの設定）にも、ブラウザの言語ではなくアプリと同じ言語で出すため。
    static var url: URL {
        let language = Bundle.main.preferredLocalizations.first == "ja" ? "ja" : "en"
        return URL(string: "https://sabanote.com/nullnote-help/?setlang=\(language)")!
    }
}
