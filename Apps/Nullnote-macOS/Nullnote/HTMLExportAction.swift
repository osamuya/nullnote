import AppKit
import NullnoteUI
import SwiftUI
import UniformTypeIdentifiers

/// HTML の書き出しで、画像と図をどう持たせるか（D-85）。
enum HTMLImageStyle: String, CaseIterable, Identifiable {
    /// 頁の中に埋める（`data:`）。1つのファイルで完結する。
    case embedded
    /// HTML と同じ場所に同じ名前のフォルダを作り、その中に置く。
    case separateFiles

    var id: String { rawValue }

    var label: LocalizedStringResource {
        switch self {
        case .embedded: "画像を埋め込む"
        case .separateFiles: "画像を別ファイルで保存"
        }
    }

    /// 設定に入っている値。
    static var current: HTMLImageStyle {
        get {
            UserDefaults.standard.string(forKey: AppSettings.htmlImageStyleKey)
                .flatMap(HTMLImageStyle.init(rawValue:)) ?? .embedded
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: AppSettings.htmlImageStyleKey) }
    }
}

/// ファイル ▸ 書き出す ▸ HTML…（#027。判断の記録は D-84・D-85）。
///
/// **先に保存の画面を出し、そのあとで組む。** 図を絵にするのに時間がかかることがあり、
/// 先に組むと、選んでから画面が出るまで何も起きないように見える。
@MainActor
enum HTMLExportAction {

    static func run(
        source: String,
        fileURL: URL?,
        newlineStyle: NewlineStyle,
        mermaidThemes: MermaidThemes
    ) async {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.html]
        panel.nameFieldStringValue = HTMLExporter.fileName(for: fileURL)
        // 最初は元の文書と同じフォルダ。
        panel.directoryURL = fileURL?.deletingLastPathComponent()
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        // 画像の持たせ方は、設定の値で始め、ここで選び直せる。選び直したら設定にも残す。
        let stylePicker = StylePicker(selection: HTMLImageStyle.current)
        panel.accessoryView = stylePicker.view

        let response: NSApplication.ModalResponse
        if let window = NSApp.keyWindow {
            response = await panel.beginSheetModal(for: window)
        } else {
            response = panel.runModal()
        }
        guard response == .OK, let destination = panel.url else { return }
        let style = stylePicker.selection
        HTMLImageStyle.current = style

        // 別ファイルにするなら、置き場所のフォルダへの書き込みを頼む。
        // 置くもの（手元の画像か図）が無ければフォルダを作らないので、頼まない。
        let parent = destination.deletingLastPathComponent()
        var assetFolder: String?
        var deniedFolder: URL?
        if style == .separateFiles, HTMLExporter.hasAssets(in: source, documentURL: fileURL) {
            if await FolderAccess.requestWritingForHTMLImages(in: parent) {
                assetFolder = HTMLExporter.assetFolderName(for: destination)
            } else {
                // 許可されなければ埋め込みに切り替える。何も書き出さずに終えるより役に立つ。
                deniedFolder = parent
            }
        }

        let result = await HTMLExporter.make(
            source: source,
            documentURL: fileURL,
            newlineStyle: newlineStyle,
            mermaidThemes: mermaidThemes,
            requestAccess: ImageAccessRequester { folder in
                await FolderAccess.request(for: folder)
            },
            assetFolder: assetFolder
        )
        do {
            if let assetFolder, !result.files.isEmpty {
                try writeAssets(result.files, to: parent.appendingPathComponent(assetFolder, isDirectory: true))
            }
            try Data(result.html.utf8).write(to: destination, options: .atomic)
            Trace.log("HTML 書き出し: \(destination.path)")
        } catch {
            NSAlert(error: error).runModal()
            return
        }
        report(result, separateFiles: assetFolder != nil, deniedFolder: deniedFolder)
    }

    /// 画像と図をフォルダに書く。**フォルダの中のほかのファイルは消さない。**
    /// 同じ名前のファイルだけを書き換える（書き出し直したときに新しい画像になる）。
    private static func writeAssets(_ files: [HTMLExporter.File], to folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for file in files {
            try file.data.write(to: folder.appendingPathComponent(file.name), options: .atomic)
        }
        Trace.log("HTML 書き出し: \(folder.path) に \(files.count) 個")
    }

    /// 欠けたものや、埋め込みに切り替えたことがあれば知らせる。**黙って欠けたまま出さない。**
    private static func report(_ result: HTMLExporter.Result, separateFiles: Bool, deniedFolder: URL?) {
        var lines: [String] = []
        if let deniedFolder {
            lines.append(String(localized: "「\(deniedFolder.lastPathComponent)」への書き込みが許可されなかったので、画像と図は HTML の中に埋め込みました。"))
        }
        if result.missingImages > 0 {
            if separateFiles {
                lines.append(String(localized: "画像 \(result.missingImages) 個を読めなかったので、フォルダに入れられませんでした。HTML では、書いてあった場所を指したままです。"))
            } else {
                lines.append(String(localized: "画像 \(result.missingImages) 個を埋め込めませんでした。HTML では、書いてあった場所を指したままです。"))
            }
        }
        if result.failedDiagrams > 0 {
            lines.append(String(localized: "図 \(result.failedDiagrams) 個を絵にできませんでした。HTML には mermaid のコードのまま入っています。"))
        }
        if result.failedMath > 0 {
            lines.append(String(localized: "数式 \(result.failedMath) 個を描けませんでした。HTML には書いたとおりの文字で入っています。"))
        }
        guard !lines.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = result.missingImages > 0 || result.failedDiagrams > 0 || result.failedMath > 0
            ? String(localized: "HTML を書き出しました（一部はそのまま）")
            : String(localized: "HTML を書き出しました")
        alert.informativeText = lines.joined(separator: "\n")
        alert.runModal()
    }

    /// 保存の画面の下に出す「画像:」の選択。
    private final class StylePicker {
        let view: NSView
        private let popUp: NSPopUpButton

        init(selection: HTMLImageStyle) {
            popUp = NSPopUpButton(frame: .zero, pullsDown: false)
            for style in HTMLImageStyle.allCases {
                popUp.addItem(withTitle: String(localized: style.label))
                popUp.lastItem?.representedObject = style.rawValue
            }
            popUp.selectItem(at: HTMLImageStyle.allCases.firstIndex(of: selection) ?? 0)

            let label = NSTextField(labelWithString: String(localized: "画像:"))
            let stack = NSStackView(views: [label, popUp])
            stack.orientation = .horizontal
            stack.spacing = 8
            stack.edgeInsets = NSEdgeInsets(top: 10, left: 20, bottom: 10, right: 20)
            stack.setFrameSize(stack.fittingSize)
            view = stack
        }

        var selection: HTMLImageStyle {
            (popUp.selectedItem?.representedObject as? String).flatMap(HTMLImageStyle.init(rawValue:)) ?? .embedded
        }
    }
}
