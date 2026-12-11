import AppKit
import NullnoteUI
import UniformTypeIdentifiers

/// ファイル ▸ 書き出す ▸ HTML…（#027。判断の記録は D-84）。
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

        let response: NSApplication.ModalResponse
        if let window = NSApp.keyWindow {
            response = await panel.beginSheetModal(for: window)
        } else {
            response = panel.runModal()
        }
        guard response == .OK, let destination = panel.url else { return }

        let result = await HTMLExporter.make(
            source: source,
            documentURL: fileURL,
            newlineStyle: newlineStyle,
            mermaidThemes: mermaidThemes,
            requestAccess: ImageAccessRequester { folder in
                await FolderAccess.request(for: folder)
            }
        )
        do {
            try Data(result.html.utf8).write(to: destination, options: .atomic)
            Trace.log("HTML 書き出し: \(destination.path)")
        } catch {
            NSAlert(error: error).runModal()
            return
        }
        reportPartial(result)
    }

    /// 埋め込めなかったものがあれば知らせる。**黙って欠けたまま出さない。**
    private static func reportPartial(_ result: HTMLExporter.Result) {
        var lines: [String] = []
        if result.missingImages > 0 {
            lines.append(String(localized: "画像 \(result.missingImages) 個を埋め込めませんでした。HTML では、書いてあった場所を指したままです。"))
        }
        if result.failedDiagrams > 0 {
            lines.append(String(localized: "図 \(result.failedDiagrams) 個を絵にできませんでした。HTML には mermaid のコードのまま入っています。"))
        }
        guard !lines.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = String(localized: "HTML を書き出しました（一部はそのまま）")
        alert.informativeText = lines.joined(separator: "\n")
        alert.runModal()
    }
}
