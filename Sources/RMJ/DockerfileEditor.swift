import AppKit
import RMJCore

/// The card's "Edit Dockerfile": the one place a user writes or changes the recipe of an image their rules send to a box.
@MainActor
enum DockerfileEditor {
    static func edit(_ image: String, card: DestinationCardPresentation, model: PanelModel, draft: String? = nil) {
        let home = RMJHome()
        let user = home.url.appendingPathComponent("images", isDirectory: true)
        let text = draft ?? ImageDockerfiles.editableText(for: image, user: user, shipped: SupportFiles.locate("box/images", environment: ProcessInfo.processInfo.environment))
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 640, height: 360))
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        let view = NSTextView(frame: scroll.bounds)
        view.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.isRichText = false
        view.isVerticallyResizable = true
        view.autoresizingMask = [.width]
        view.string = text
        scroll.documentView = view
        let sheet = NSAlert()
        sheet.messageText = "Dockerfile of \(image)"
        sheet.informativeText = "Saved to ~/.rmj/images. Setup builds it on \(card.name) and rebuilds when it changes. No files sit beside it, so use RUN to fetch what it needs."
        sheet.accessoryView = scroll
        sheet.addButton(withTitle: "Save and build")
        sheet.addButton(withTitle: "Save")
        sheet.addButton(withTitle: "Cancel")
        NSApp.activate()
        let choice = sheet.runModal()
        guard choice != .alertThirdButtonReturn else { return }
        do { try ImageDockerfiles.save(view.string, for: image, in: user) } catch {
            let failure = NSAlert()
            failure.messageText = "Not saved"
            failure.informativeText = "\(error)"
            failure.runModal()
            return edit(image, card: card, model: model, draft: view.string)
        }
        guard choice == .alertFirstButtonReturn else { return }
        guard model.imageWork[card.name] == nil else {
            let busy = NSAlert()
            busy.messageText = "Saved, not built yet"
            busy.informativeText = "A rebuild is running on \(card.name). Press Build missing images or Rebuild image when it ends."
            busy.runModal()
            return
        }
        DestinationActions.repairImages(card, model: model)
    }
}
