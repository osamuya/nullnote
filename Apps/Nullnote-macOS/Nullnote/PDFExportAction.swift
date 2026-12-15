import AppKit
import NullnoteUI
import UniformTypeIdentifiers

/// ファイル ▸ 書き出す ▸ PDF…（#028。判断の記録は D-86）。
///
/// HTML の書き出しと同じ頁（画像と図は埋め込み）を作り、用紙ごとに分けた PDF にする。
/// HTML と同じく、**先に保存の画面を出し、そのあとで組む。**
@MainActor
enum PDFExportAction {

    static func run(
        source: String,
        fileURL: URL?,
        newlineStyle: NewlineStyle,
        mermaidThemes: MermaidThemes
    ) async {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = PDFExporter.fileName(for: fileURL)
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

        // PDF は1つのファイルなので、画像と図はいつも中に入れる（設定の「別ファイルで保存」は見ない）。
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
            try await PDFExporter.write(html: result.html, headings: result.headings, to: destination)
        } catch {
            NSAlert(error: error).runModal()
            return
        }
        reportPartial(result)
    }

    /// 入れられなかったものがあれば知らせる。**黙って欠けたまま出さない。**
    private static func reportPartial(_ result: HTMLExporter.Result) {
        var lines: [String] = []
        if result.missingImages > 0 {
            lines.append(String(localized: "画像 \(result.missingImages) 個を読めなかったので、PDF には入っていません。"))
        }
        if result.failedDiagrams > 0 {
            lines.append(String(localized: "図 \(result.failedDiagrams) 個を絵にできませんでした。PDF には mermaid のコードのまま入っています。"))
        }
        if result.failedMath > 0 {
            lines.append(String(localized: "数式 \(result.failedMath) 個を描けませんでした。PDF には書いたとおりの文字で入っています。"))
        }
        guard !lines.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = String(localized: "PDF を書き出しました（一部は入っていません）")
        alert.informativeText = lines.joined(separator: "\n")
        alert.runModal()
    }
}
