import MarkdownCore
import NullnoteUI
import SwiftUI

/// 1つの書類を表示する画面。
///
/// 既定では画面がひとつ。ツールバーのボタンで、左に目次、右にプレビューを並べる。
struct DocumentView: View {

    @Binding var document: MarkdownDocument
    /// 書類のファイル。新規で未保存のときは nil。
    let fileURL: URL?
    /// 文字サイズ。すべての窓で共有する設定の値。フッターからも変えられる（#005）。
    @Binding var fontSize: Double
    let appearance: MarkdownAppearance
    let showsLineNumbers: Bool
    /// ファイル名を変えたとき、本文の先頭の見出しも合わせるか。
    let syncsTitleWithFileName: Bool
    /// 普通の改行を、プレビューでどう読むか（D-74）。
    let newlineStyle: NewlineStyle
    let indentStyle: IndentStyle
    /// 打った URL・貼った URL を `[URL](URL)` に書き換えるか。
    let autoLinksURLs: Bool
    /// 改行のときに、行末へ半角スペース2つを入れるか（#015）。
    let addsHardBreakOnNewline: Bool
    /// 合流で、行の途中の空白の量を無視するか。
    let ignoresWhitespace: Bool
    /// mermaid の図のテーマ。ライトとダークのそれぞれ。
    let mermaidThemes: MermaidThemes

    @State private var showsOutline = false
    /// 目次が開け閉めの最中か。ツールバーの輪を回すために持つ。
    @State private var outlineIsBusy = false
    @State private var showsPreview = false
    /// エディタで一番上に見えている行。プレビューを追従させるために使う。
    @State private var topVisibleLine = 1
    /// 目次から「ここへ移動して」と伝えるための依頼。
    @State private var scrollRequest: EditorScrollRequest?
    /// 編集画面とプレビューの選択の行き来。片方で選ぶと、もう片方に色を付ける（#M0045）。
    @State private var selectionLink = SelectionLink()

    /// 検索の帯を出しているか。
    @State private var showsSearch = false
    /// 検索語・ヒットの一覧・いま何番目か。
    @State private var search = SearchSession()
    /// 検索から「このヒットを見せて」と伝えるための依頼。
    @State private var selectionRequest: EditorSelectionRequest?
    @FocusState private var searchFocused: Bool

    /// 外でファイルが書き換わったことを知らせる見張り。
    @State private var watcher: FileWatcher?
    /// 見張りからの知らせ。値が変わるたびに1回、取り込みを検討する。
    @State private var externalChangeCount = 0
    /// **外の世界が最後に見たはずの内容。** 合流の基準にする。
    ///
    /// 開いた時と、外の変更を取り込んだ時にだけ進める。
    /// **自分で保存しても進めない。** 進めてしまうと、外から書く道具が
    /// 古い内容を基準に書いてきたときに、こちらの直しが黙って消える（D-35）。
    @State private var lastExternalText: String?
    /// 基準を張った相手。**`knownURL` とは別に持つ。**
    ///
    /// あちらは改名に気づくためのもので、`.task` の最後で毎回いまの値になる。
    /// こちらは「どのファイルに対して基準を置いたか」だけを覚える（#M0026）。
    @State private var baselineURL: URL?
    /// いま見ているファイル。改名に気づくために、前の値を覚えておく。
    @State private var knownURL: URL?
    /// フォルダに書く許可を、この書類でもう頼んだか。
    @State private var askedForFolderAccess = false
    /// 検索欄に「焦点を取れ」と伝えるための合図。⌘F のたびに増やす。
    @State private var searchFocusGeneration = 0
    /// 検索欄を閉じたとき、編集画面へ焦点を返すための依頼。
    @State private var editorFocusRequest: EditorFocusRequest?
    /// 「同じ語を選んで」の依頼。メニューから来る。
    @State private var editorCommandRequest: EditorCommandRequest?

    /// エディタとプレビューの幅の比率。開いたときは半々。
    /// 中央の線を動かせばその比率を保つ（ウインドウを広げても割合は変わらない）。
    @State private var editorRatio = 0.5
    /// 目次の幅。こちらは比率ではなく点で持つ。
    /// 側に置く一覧はウインドウを広げても広がらない方が自然。
    @State private var outlineWidth: CGFloat = 220

    /// 領域を開け閉めするときの動きの長さ。
    ///
    /// **短くしてある。** 動いているあいだ、エディタは毎フレーム本文を折り返し直す。
    /// 長いほど折り返しの回数が増え、そのぶん引っかかる。
    private static let paneAnimation = 0.1

    private var theme: MarkdownTheme {
        .standard(fontSize: CGFloat(fontSize), appearance: appearance)
    }

    var body: some View {
        // 設定の値が落ちていないかを見る（#M0025）。`NULLNOTE_TRACE=1` のときだけ。
        AppearanceTrace.note(appearance)
        return VStack(spacing: 0) {
            // **目次の有無で `mainArea` の居場所を変えないこと。**
            // 入れ替えると SwiftUI が別のビューとみなし、`NSTextView` を作り直す
            // （プレビューで踏んだのと同じ。`SidePane` に書いた）。
            SidePane(width: $outlineWidth, showsSide: showsOutline, theme: theme) {
                // 閉じているあいだは中身を作らない。見出しを拾い直し続けても意味が無い。
                if showsOutline {
                    OutlineView(source: document.text, theme: theme) { line in
                        scrollRequest = EditorScrollRequest(line: line)
                    }
                }
            } content: {
                mainArea
            }
            // 目次もプレビューも含めた窓の一番下に置く。
            MarkdownStatusBar(source: document.text, theme: theme) { size in
                fontSize = Double(size)
            }
        }
        .frame(minWidth: 480, minHeight: 320)
        // ウインドウ全体（ツールバーやスプリッタも含む）を設定に合わせる。
        .markdownColorScheme(appearance)
        // ヘッダは列ごとに切れず、窓の幅いっぱいに1本の帯として出す。
        .toolbarBackground(.visible, for: .windowToolbar)
        .straightHeader()
        // 1枚でもタブバーを出す。新規書類（⌘N）は前面の窓のタブにする。
        .tabbedWindows(isNewDocument: fileURL == nil)
        .proxyIcon(for: fileURL)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Toggle(isOn: outlineVisibility) {
                    // 押したことが伝わるよう、開け閉めのあいだは輪を回す。
                    // **中身は入れ替えない。** 重ねて、不透明度だけ入れ替える
                    // （ツールバーの項目は、中身が変わると取り違えが起きる。下に書いた）。
                    Label("目次", systemImage: "sidebar.left")
                        .opacity(outlineIsBusy ? 0 : 1)
                        .overlay {
                            ProgressView()
                                .controlSize(.small)
                                .opacity(outlineIsBusy ? 1 : 0)
                        }
                }
                .help(showsOutline ? "目次を隠す" : "見出しの目次を表示")
            }
            // 検索欄は 🔍 の左に伸びる。出していないときは幅を 0 にして畳む。
            //
            // **項目を出し入れしない。中身を空にもしない。** どちらも効かなかった:
            // - `if showsSearch { ToolbarItem(...) }` … 項目が増減すると SwiftUI が
            //   後続の項目を取り違える（🔍 を押すとプレビューが消えた）
            // - `ToolbarItem { Group { if showsSearch { ... } } }` … 中身が空の状態で
            //   組まれた項目は、あとから中身を入れても現れない
            // 常に同じ中身を置き、幅と不透明度だけ変える。
            ToolbarItem(placement: .primaryAction) {
                searchField
                    .frame(width: showsSearch ? nil : 0)
                    .opacity(showsSearch ? 1 : 0)
                    .disabled(!showsSearch)
                    .clipped()
                    .accessibilityHidden(!showsSearch)
            }
            ToolbarItem(placement: .primaryAction) {
                Toggle(isOn: searchVisibility) {
                    Label("検索", systemImage: "magnifyingglass")
                }
                .help(showsSearch ? "検索を閉じる" : "文書内を検索（⌘F）")
            }
            ToolbarItem(placement: .primaryAction) {
                Toggle(isOn: $showsPreview.animation(.easeInOut(duration: Self.paneAnimation))) {
                    Label("プレビュー", systemImage: "sidebar.squares.right")
                }
                .help(showsPreview ? "プレビューを隠す" : "プレビューを左右に並べる")
            }
        }
        // メニューやキーボードショートカットから切り替えられるようにする。
        .focusedSceneValue(\.previewVisibility, $showsPreview)
        .focusedSceneValue(\.outlineVisibility, $showsOutline)
        .focusedSceneValue(\.fileCommands, FileCommands(
            revealInFinder: {
                guard let fileURL else { return }
                // フォルダを開いて、そのファイルを選んだ状態にする。
                // `open` だけだとファイルが開いてしまう。
                NSWorkspace.shared.activateFileViewerSelecting([fileURL])
            },
            copyPath: {
                guard let fileURL else { return }
                Self.putOnPasteboard(FilePathText.absolute(fileURL))
            },
            copyFolderPath: {
                guard let fileURL else { return }
                Self.putOnPasteboard(FilePathText.folder(fileURL))
            },
            copyFileName: {
                guard let fileURL else { return }
                Self.putOnPasteboard(FilePathText.name(fileURL))
            },
            exportHTML: { [source = document.text, fileURL, newlineStyle, mermaidThemes] in
                Task {
                    await HTMLExportAction.run(
                        source: source, fileURL: fileURL,
                        newlineStyle: newlineStyle, mermaidThemes: mermaidThemes
                    )
                }
            },
            exportPDF: { [source = document.text, fileURL, newlineStyle, mermaidThemes] in
                Task {
                    await PDFExportAction.run(
                        source: source, fileURL: fileURL,
                        newlineStyle: newlineStyle, mermaidThemes: mermaidThemes
                    )
                }
            },
            hasFile: fileURL != nil
        ))
        .focusedSceneValue(\.selectionCommands, SelectionCommands(
            selectNext: { editorCommandRequest = EditorCommandRequest(.selectNextOccurrence) },
            selectAll: { editorCommandRequest = EditorCommandRequest(.selectAllOccurrences) },
            wrap: { editorCommandRequest = EditorCommandRequest(.wrap($0)) }
        ))
        .focusedSceneValue(\.searchCommands, SearchCommands(
            open: openSearch,
            next: { move { $0.moveToNext() } },
            previous: { move { $0.moveToPrevious() } },
            hasMatches: search.currentRange != nil
        ))
        // 本文が変わったらヒットを数え直す。**移動はしない。**
        // 打鍵のたびに画面が飛ぶのを避けるため、送るのは操作したときだけ。
        .onChange(of: document.text) { _, source in
            // 選択の行き来の色は、本文が変わったら消す。プレビューは少し遅れて
            // 組み直すので、残すとずれた場所に色が付く。
            selectionLink.clear()
            guard showsSearch else { return }
            search.refresh(in: source)
        }
        .onChange(of: showsPreview) { _, _ in selectionLink.clear() }
        // 検索語が変わったら数え直して、そのヒットを見せる。
        // 検索欄は畳んだ状態でも居続けるので、監視はこちら（本体）に置く。
        .onChange(of: search.query) { _, _ in
            search.refresh(in: document.text)
            showCurrentMatch()
        }
        // 入力欄が有効になってから焦点を移す。
        .onChange(of: showsSearch) { _, shown in
            if shown { searchFocused = true }
        }
        // 外でファイルが書き換わったら取り込む。
        // 別のファイルになったとき（改名・別名で保存）も、ここを通る。
        .task(id: fileURL) {
            // **見張りを張り直すのが先。** ここで基準がディスクの内容になる。
            // 見出しを直すのはそのあと。逆にすると、直した本文がまだ
            // ディスクに無いうちに基準の判断へ混ざる。
            // **ここは毎回走る。** ファイルが変わったときだけではなく、
            // ビューが現れ直すたびに通る。基準を動かすかどうかは
            // `startWatching` の中で決める（#M0026）。
            startWatching()
            syncTitleIfRenamed()
            // 次の改名は、いまの名前との差で判断する。
            knownURL = fileURL
        }
        .onChange(of: externalChangeCount) { _, _ in takeInExternalChange() }
        // アプリが前面に戻ったら、その場で見比べる。
        //
        // **見張りだけでは取りこぼす。** サンドボックスでは親ディレクトリを
        // 見張れないことが多く（B-17）、置き換えの隙間で記述子を失うこともある。
        // 別のソフトで直してから戻ってくる、という使い方をふさがないための保険。
        .onReceive(NotificationCenter.default.publisher(
            for: NSApplication.didBecomeActiveNotification
        )) { _ in
            watcher?.checkNow()
        }
    }

    // MARK: - 外の変更を取り込む

    /// ファイルの見張りを張り直す。書類が別のファイルになったときも呼ばれる。
    ///
    /// **基準は、相手のファイルが変わったときだけ置き直す。**
    /// ここは `.task(id: fileURL)` から呼ばれるが、`.task` は
    /// **ファイルが変わったときだけでなく、ビューが現れ直すたびにも走る**。
    /// 呼ばれるたびに基準を置き直すと、未保存の編集が「外が最後に見た版」に化ける。
    /// すると `ExternalChangeResolver` が `基準 == 編集画面` と見て `.reload` を返し、
    /// 次に外から書かれたときに、こちらの編集が印も出さずに消える（#M0026）。
    ///
    /// **置き直す値は `document.text` ではなくディスクから取る。**
    /// 基準の意味は「外の世界が最後に見たはずの内容」であって、編集画面の中身ではない。
    /// 窓をまたいでビューごと作り直され、`@State` が消えた場合でも、
    /// ディスクから取れば正しい基準に戻る（`document.text` から取ると、
    /// そこに乗っている未保存の編集が基準に混ざる）。
    private func startWatching() {
        watcher?.stop()
        guard let fileURL else {
            watcher = nil
            baselineURL = nil
            return
        }
        switch ExternalChangeResolver.baseline(
            watched: baselineURL,
            opening: fileURL,
            disk: readFromDisk(fileURL),
            editor: document.text
        ) {
        case .keep:
            Trace.log(
                "startWatching: \(fileURL.lastPathComponent) 基準は据え置き"
                    + "=\(lastExternalText?.count.description ?? "nil")文字"
                    + "（編集画面=\(document.text.count)文字）"
            )
        case .replace(let text):
            lastExternalText = text
            baselineURL = fileURL
            Trace.log(
                "startWatching: \(fileURL.lastPathComponent) 基準を置いた"
                    + "=\(text.count)文字（編集画面=\(document.text.count)文字）"
            )
        }
        watcher = FileWatcher(url: fileURL) { externalChangeCount += 1 }
    }

    // MARK: - ファイル名と見出しを揃える

    /// ファイル名が変わっていたら、本文の先頭の見出しも合わせる。
    ///
    /// **開いた直後は何もしない。** 前の名前を知っているときだけ動く。
    /// 新規書類をはじめて保存した場合（`nil` → ファイル）もここには入らない。
    /// 名前を「変えた」のではなく「付けた」場面なので、本文は触らない。
    ///
    /// 直した結果は**保存しない**。未保存の編集として残るので、
    /// 気に入らなければ ⌘Z で戻せて、よければ ⌘S で確定できる。
    private func syncTitleIfRenamed() {
        guard syncsTitleWithFileName else { return }
        guard let previous = knownURL, let fileURL, previous != fileURL else { return }
        guard let updated = TitleSync.applying(
            fileName: fileURL.lastPathComponent, to: document.text
        ) else { return }
        document.text = updated
    }

    /// 見出しに合わせてファイル名を付け直す。
    ///
    /// **保存が済んだときだけ呼ぶ。** 打鍵のたびに改名すると、
    /// 書きかけの名前（「企」「企画」…）でファイルが動き、Finder も git も荒れる。
    ///
    /// **同じ名前のファイルがあるときは何もしない。** 上書きは絶対にしない。
    /// 改名したあとは `fileURL` が変わるので、逆向きの同期（`syncTitleIfRenamed`）が
    /// 走るが、見出しはもう名前と一致しているので何も書き換わらない。
    private func renameFileIfTitleChanged(at fileURL: URL) {
        guard syncsTitleWithFileName else { return }
        guard let name = TitleSync.fileName(
            for: document.text, currentName: fileURL.lastPathComponent
        ) else { return }

        let folder = fileURL.deletingLastPathComponent()
        let destination = folder.appendingPathComponent(name)
        guard !FileManager.default.fileExists(atPath: destination.path) else { return }
        // 書類を開いただけでは、その**フォルダ**に書く許可までは付いてこない。
        // 許可が無いまま改名を頼むと、黙って何も起きない（実測: NSCocoaError 513）。
        guard FileManager.default.isWritableFile(atPath: folder.path) else {
            askForFolderAccess(to: folder)
            return
        }
        DocumentBridge.rename(at: fileURL, to: destination)
    }

    /// フォルダに書く許可を頼む。**1つの書類につき一度だけ。**
    ///
    /// 断られたあとも聞き続けると、保存のたびにパネルが出る。
    /// 許可が下りたら、その場で付け直しをやり直す。
    private func askForFolderAccess(to folder: URL) {
        guard !askedForFolderAccess else { return }
        askedForFolderAccess = true
        Task { @MainActor in
            guard await FolderAccess.requestWriting(for: folder), let fileURL else { return }
            renameFileIfTitleChanged(at: fileURL)
        }
    }

    /// ディスクの内容を見て、取り込めるなら取り込む。
    ///
    /// **保存したかどうかでは決めない。** 基準（`lastExternalText`）から
    /// こちらが動いていれば、保存済みでも突き合わせに回す（D-35）。
    private func takeInExternalChange() {
        guard let fileURL, let disk = readFromDisk(fileURL) else {
            Trace.log("takeIn: 読めない")
            return
        }

        let decision = ExternalChangeResolver.resolve(
            disk: disk,
            editor: document.text,
            lastExternal: lastExternalText
        )
        Trace.log(
            "takeIn: 未保存=\(DocumentBridge.hasUnsavedChanges(at: fileURL)) "
                + "disk=\(disk.count) editor=\(document.text.count) "
                + "base=\(lastExternalText?.count.description ?? "nil") -> \(label(for: decision))"
        )

        switch decision {
        case .ignore:
            // 画面とディスクが一致した。**基準は進めない。**
            // 自分で保存しただけかもしれず、外がこの版を見たとは限らない（D-35）。
            // 一致しているということは、いま保存が済んだところ。
            // 見出しに合わせてファイル名を付け直すのは、この瞬間だけ。
            renameFileIfTitleChanged(at: fileURL)

        case .reload(let text):
            document.text = text
            lastExternalText = text
            // 本文の差し替えは SwiftUI 側の仕事で、書類の状態が追いつくのは次の周回。
            // 同じ周回で片付けようとすると、こちらの後始末が上書きされる。
            Task { @MainActor in DocumentBridge.acceptExternalContents(at: fileURL) }

        case .merge(let base, let ours, let theirs):
            let result = ThreeWayMerge.merge(
                base: base, ours: ours, theirs: theirs,
                whitespace: ignoresWhitespace ? .ignoreInnerRuns : .strict
            )
            document.text = result.text
            // 外の内容は取り込んだ（印の中にでも入っている）ので、
            // 次の合流の基準はディスクの側。
            lastExternalText = theirs
            // **変更の数え上げは戻さない。** 合流の結果はまだ保存されていない。
            // 外で書き換えられたという判定だけ外して、⌘S でそのまま保存できるようにする。
            Task { @MainActor in DocumentBridge.syncModificationDate(at: fileURL) }
        }

        traceDocumentState(at: fileURL)
    }

    /// 取り込みの後始末が済んだころに、書類の状態を足あとに残す。
    ///
    /// 本文の差し替えも日時の合わせ直しも次の周回に回っているので、
    /// 同じ周回で読んでも古い値しか見えない。少し待ってから読む。
    private func traceDocumentState(at fileURL: URL) {
        guard Trace.isEnabled else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            MainActor.assumeIsolated {
                Trace.log("takeIn後: \(DocumentBridge.stateDescription(at: fileURL))")
            }
        }
    }

    private func label(for change: ExternalChange) -> String {
        switch change {
        case .ignore: "ignore"
        case .reload: "reload"
        case .merge: "merge"
        }
    }

    /// 書類を開くときと同じ読み方をする。ここだけ別の解釈にすると化ける。
    private func readFromDisk(_ url: URL) -> String? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
    }

    // MARK: - 検索

    private var searchField: some View {
        MarkdownSearchField(
            query: $search.query,
            countLabel: search.countLabel,
            hasMatches: search.currentRange != nil,
            theme: theme,
            focus: $searchFocused,
            focusGeneration: searchFocusGeneration,
            onNext: { move { $0.moveToNext() } },
            onPrevious: { move { $0.moveToPrevious() } },
            onClose: closeSearch
        )
    }

    /// ツールバーの 🔍 が読み書きする値。
    ///
    /// `$showsSearch` を直に渡さない。出すときは入力欄へ焦点を移し、
    /// 閉じるときはハイライトも消す必要があり、素の代入では足りないため。
    /// 目次の開け閉め。押したことがすぐ伝わるよう、輪を回してから動かす。
    ///
    /// 幅が変わるあいだ、エディタは本文を折り返し直す。大きな文書ほど時間がかかり、
    /// **押したのに何も起きていないように見えていた。**
    private var outlineVisibility: Binding<Bool> {
        Binding(
            get: { showsOutline },
            set: { wanted in
                outlineIsBusy = true
                withAnimation(.easeInOut(duration: Self.paneAnimation)) { showsOutline = wanted }
                Task {
                    // 動き終わるまで出しておく。少し長めに取って、
                    // 折り返し直しが尾を引いても輪が先に消えないようにする。
                    try? await Task.sleep(for: .milliseconds(320))
                    outlineIsBusy = false
                }
            }
        )
    }

    private var searchVisibility: Binding<Bool> {
        Binding(
            get: { showsSearch },
            set: { wanted in wanted ? openSearch() : closeSearch() }
        )
    }

    /// 検索欄を出す。すでに出ているときは入力欄へ戻すだけ。
    ///
    /// 出すときにここで焦点を移さないのは、畳んでいるあいだ入力欄を
    /// `disabled` にしてあるため。同じ呼び出しの中で焦点を指定しても、
    /// まだ無効なので効かない。描き直しのあとに移す（`onChange`）。
    private func openSearch() {
        // 合図を増やすと、入力欄が AppKit の側から焦点を取りに行く。
        searchFocusGeneration += 1
        guard !showsSearch else {
            searchFocused = true
            return
        }
        withAnimation(.easeInOut(duration: 0.15)) { showsSearch = true }
    }

    private func closeSearch() {
        withAnimation(.easeInOut(duration: 0.15)) { showsSearch = false }
        searchFocused = false
        // ハイライトも一緒に消す。閉じたのに色が残っていると、
        // 何が塗られているのか分からなくなる。
        search = SearchSession()
        selectionRequest = nil
        // 焦点を編集画面へ返す。返さないと、閉じたあと打っても本文に入らない。
        // カーソルは検索で降りた場所のまま。そこから続けて直せる。
        editorFocusRequest = EditorFocusRequest()
    }

    /// 前後へ送って、そのヒットを見せる。
    private func move(_ step: (inout SearchSession) -> Void) {
        step(&search)
        showCurrentMatch()
    }

    private func showCurrentMatch() {
        guard let range = search.currentRange else { return }
        selectionRequest = EditorSelectionRequest(range: range)
    }

    /// エディタと、開いていればプレビュー。
    /// **プレビューの有無で `editor` の居場所を変えないこと。**
    /// `if showsPreview { SplitPane { editor } } else { editor }` と書くと、
    /// 切り替えたときに SwiftUI が別のビューとみなし、`NSTextView` を作り直す。
    /// 本文の貼り直しと組版が最初からやり直しになり、編集画面が一瞬消える。
    private var mainArea: some View {
        SplitPane(ratio: $editorRatio, showsTrailing: showsPreview, theme: theme) {
            editor
        } trailing: {
            // 閉じているあいだは中身を作らない。作ると解析と NSTextView の
            // 組み立てが動き続ける（表の多い文書ではマスの数だけ増える）。
            if showsPreview {
                MarkdownPreview(
                    source: document.text,
                    theme: theme,
                    anchorLine: topVisibleLine,
                    documentURL: fileURL,
                    newlineStyle: newlineStyle,
                    selectionMarks: selectionLink.previewMarks,
                    selectionReveal: selectionLink.previewReveal,
                    onSelectionChange: PreviewSelectionHandler { range in
                        selectionLink.previewSelectionChanged(range)
                    },
                    onOpenLink: PreviewLinkOpener(
                        open: { url in LocalLinkOpener.open(url) },
                        // 目次で見出しを押したときと同じ送り方（#027）。
                        jump: { line in scrollRequest = EditorScrollRequest(line: line) }
                    ),
                    // プレビューを動かしたら編集画面も付いて来る。光らせない。
                    onScroll: PreviewScrollFollower { line in
                        scrollRequest = EditorScrollRequest(line: line, flashes: false)
                    }
                )
                .mermaidThemes(mermaidThemes)
            }
        }
    }

    /// 本文の右クリックに足す項目。
    ///
    /// **タイトルの右クリック（プロキシアイコン）は macOS が作るメニューで、
    /// 項目を足せない。** あちらは階層をたどる仕組みなので、
    /// 「このファイルのフォルダを開く」と名前で読める選択肢がここに要る。
    /// パスのコピーも同じ理由でここに置く（D-53）。
    private var contextMenuItems: [EditorContextMenuItem] {
        guard let fileURL else { return [] }
        return [
            EditorContextMenuItem(
                title: String(localized: "Finder で表示する"), key: "r", modifiers: [.option, .command]
            ) {
                // フォルダを開いて、そのファイルを選んだ状態にする。
                NSWorkspace.shared.activateFileViewerSelecting([fileURL])
            },
            // ⌥⌘C は Finder の「パス名としてコピー」と同じ組み合わせ。
            EditorContextMenuItem(
                title: String(localized: "フルパスをコピー"), key: "c", modifiers: [.option, .command]
            ) {
                Self.putOnPasteboard(FilePathText.absolute(fileURL))
            },
            EditorContextMenuItem(title: String(localized: "フォルダのパスをコピー")) {
                Self.putOnPasteboard(FilePathText.folder(fileURL))
            },
            EditorContextMenuItem(title: String(localized: "ファイル名をコピー")) {
                Self.putOnPasteboard(FilePathText.name(fileURL))
            }
        ]
    }

    /// 文字を貼り板に載せる。
    ///
    /// **先に空にする。** `clearContents` を呼ばないと、
    /// 前に載っていた別の種類（画像やファイルの参照）が残り、
    /// 貼る側がそちらを拾うことがある。
    private static func putOnPasteboard(_ text: String) {
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(text, forType: .string)
    }

    private var editor: some View {
        // プレビューを閉じているときは行番号を配らない。
        // スクロールのたびに状態を書き換えても意味が無いため。
        MarkdownEditorView(
            text: $document.text,
            theme: theme,
            topVisibleLine: showsPreview ? $topVisibleLine : nil,
            scrollRequest: scrollRequest,
            selectionRequest: selectionRequest,
            searchHighlight: showsSearch ? search.highlight : nil,
            focusRequest: editorFocusRequest,
            commandRequest: editorCommandRequest,
            showsLineNumbers: showsLineNumbers,
            indentStyle: indentStyle,
            autoLinksURLs: autoLinksURLs,
            addsHardBreakOnNewline: addsHardBreakOnNewline,
            contextMenuItems: contextMenuItems,
            // プレビューを閉じているときは行き来させない。色を付ける先が無い。
            selectionMarks: showsPreview ? selectionLink.editorMarks : [],
            markReveal: showsPreview ? selectionLink.editorReveal : nil,
            onSelectionChange: showsPreview
                ? { ranges, line in selectionLink.editorSelectionChanged(ranges, line: line) }
                : nil
        )
    }
}

// MARK: - メニューへの受け渡し

/// 前面の書類ウインドウの検索操作。
///
/// 「いま何番目か」の計算はウインドウ側（`SearchSession`）に置いたまま、
/// メニューへは呼び出し口だけを渡す。メニュー側に状態を持たせない。
struct SearchCommands {
    let open: () -> Void
    let next: () -> Void
    let previous: () -> Void
    /// 送り先があるか。無いときは「次を検索」「前を検索」を灰色にする。
    let hasMatches: Bool
}

private struct PreviewVisibilityKey: FocusedValueKey {
    typealias Value = Binding<Bool>
}

private struct OutlineVisibilityKey: FocusedValueKey {
    typealias Value = Binding<Bool>
}

private struct SearchCommandsKey: FocusedValueKey {
    typealias Value = SearchCommands
}

/// 前面の書類ウインドウで、同じ語を選ぶ操作。
/// いま開いている書類を Finder で見せる。
///
/// **`SelectionCommands` とは分けている。** あちらは編集の操作で、
/// こちらはファイルの操作。メニューの置き場所も違う。
struct FileCommands {
    /// 書類のあるフォルダを Finder で開き、そのファイルを選んだ状態にする。
    let revealInFinder: () -> Void
    /// 絶対パスを貼り板に載せる。**Nullnote に「プロジェクト」は無いので、
    /// 相対パスは作らない**（何を基準にするか決められない。#M0028）。
    let copyPath: () -> Void
    /// そのファイルが入っているフォルダのパスを貼り板に載せる。
    let copyFolderPath: () -> Void
    /// ファイル名だけを貼り板に載せる。
    let copyFileName: () -> Void
    /// 1つの HTML ファイルに書き出す（#027）。未保存の文書でも書き出せる。
    let exportHTML: () -> Void
    /// 用紙ごとに分けた PDF に書き出す（#028）。未保存の文書でも書き出せる。
    let exportPDF: () -> Void
    /// 新規書類など、まだファイルが無ければ `false`。
    let hasFile: Bool
}

private struct FileCommandsKey: FocusedValueKey {
    typealias Value = FileCommands
}

extension FocusedValues {
    var fileCommands: FileCommands? {
        get { self[FileCommandsKey.self] }
        set { self[FileCommandsKey.self] = newValue }
    }
}

struct SelectionCommands {
    let selectNext: () -> Void
    let selectAll: () -> Void
    /// 選んだところを記法で囲む（⌘B / ⌘I / ⌘K）。
    let wrap: (InlineWrap.Style) -> Void
}

private struct SelectionCommandsKey: FocusedValueKey {
    typealias Value = SelectionCommands
}

extension FocusedValues {
    /// 前面の書類ウインドウのプレビュー表示状態。
    var previewVisibility: Binding<Bool>? {
        get { self[PreviewVisibilityKey.self] }
        set { self[PreviewVisibilityKey.self] = newValue }
    }

    /// 前面の書類ウインドウの目次表示状態。
    var outlineVisibility: Binding<Bool>? {
        get { self[OutlineVisibilityKey.self] }
        set { self[OutlineVisibilityKey.self] = newValue }
    }

    /// 前面の書類ウインドウの検索操作。
    var searchCommands: SearchCommands? {
        get { self[SearchCommandsKey.self] }
        set { self[SearchCommandsKey.self] = newValue }
    }

    /// 前面の書類ウインドウで、同じ語を選ぶ操作。
    var selectionCommands: SelectionCommands? {
        get { self[SelectionCommandsKey.self] }
        set { self[SelectionCommandsKey.self] = newValue }
    }
}
