import UIKit
import UniformTypeIdentifiers

final class ShareViewController: UIViewController {
    private let status = UILabel()
    private let done = UIButton(type: .system)
    private var providers: [NSItemProvider] = []
    private let worker = DispatchQueue(label: "rustyferry.share")

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        status.numberOfLines = 0
        status.textAlignment = .center
        status.text = "Preparing files for RustyFerry…"
        done.setTitle("Done", for: .normal)
        done.addTarget(self, action: #selector(finish), for: .touchUpInside)
        done.isHidden = true
        let stack = UIStackView(arrangedSubviews: [status, done])
        stack.axis = .vertical
        stack.spacing = 20
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),
        ])
        isModalInPresentation = true
        providers = (extensionContext?.inputItems as? [NSExtensionItem] ?? []).flatMap { $0.attachments ?? [] }
        guard !providers.isEmpty,
              let group = Bundle.main.object(forInfoDictionaryKey: "FerryAppGroup") as? String,
              let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else {
            show("RustyFerry could not access shared storage.")
            return
        }
        let batch = root.appendingPathComponent("Preparing-" + UUID().uuidString, isDirectory: true)
        worker.async { self.copyNext(0, into: batch) }
    }

    private func copyNext(_ index: Int, into batch: URL) {
        let files = FileManager.default
        if index == providers.count {
            do {
                let ready = batch.deletingLastPathComponent().appendingPathComponent("Ready-" + UUID().uuidString)
                try files.moveItem(at: batch, to: ready)
                show("Open RustyFerry to choose a nearby device and review your files.")
            } catch { fail(batch) }
            return
        }
        let provider = providers[index]
        guard let type = provider.registeredTypeIdentifiers.first(where: {
            UTType($0)?.conforms(to: .data) == true && $0 != UTType.fileURL.identifier
        }) else {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    self.copy(item as? URL, index: index, batch: batch)
                }
            } else { fail(batch) }
            return
        }
        provider.loadFileRepresentation(forTypeIdentifier: type) { url, _ in
            // The provider can delete its temporary file as soon as this callback returns.
            self.copy(url, index: index, batch: batch)
        }
    }

    private func copy(_ source: URL?, index: Int, batch: URL) {
        guard let source, source.isFileURL else { fail(batch); return }
        let access = source.startAccessingSecurityScopedResource()
        defer { if access { source.stopAccessingSecurityScopedResource() } }
        do {
            let files = FileManager.default
            let attributes = try files.attributesOfItem(atPath: source.path)
            guard attributes[.type] as? FileAttributeType == .typeRegular else { fail(batch); return }
            let folder = batch.appendingPathComponent(String(index), isDirectory: true)
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
            try files.copyItem(at: source, to: folder.appendingPathComponent(source.lastPathComponent))
            worker.async { self.copyNext(index + 1, into: batch) }
        } catch { fail(batch) }
    }

    private func fail(_ batch: URL) {
        try? FileManager.default.removeItem(at: batch)
        show("Couldn’t prepare these files. Try sharing them again from Files.")
    }

    private func show(_ message: String) {
        DispatchQueue.main.async {
            self.status.text = message
            self.done.isHidden = false
            self.isModalInPresentation = false
        }
    }

    @objc private func finish() {
        extensionContext?.completeRequest(returningItems: nil)
    }
}
