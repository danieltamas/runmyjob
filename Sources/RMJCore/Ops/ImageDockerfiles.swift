import CryptoKit
import Foundation

/// Where an image's Dockerfile lives and how a user-written one is checked and saved.
/// RMJ ships the `rx-*` toolchain recipes; every image a rule or profile names can also have one of the user's at
/// `<home>/images/<directory>/Dockerfile`, which the card's "Edit Dockerfile" writes and which wins over the shipped one.
public enum ImageDockerfiles {
    public static let maxBytes = 64 * 1024

    /// A name that is safe as one shell word and as a docker reference, registry port and tag included.
    public static func isImageName(_ name: String) -> Bool {
        name.range(of: #"^[A-Za-z0-9][A-Za-z0-9._/:-]{0,200}$"#, options: .regularExpression) != nil && !name.contains("..") && !name.contains("//")
    }

    /// `rx-node` -> `node` (the shipped recipes' directory); any other reference maps to its own directory, so
    /// `registry/team/node:2` never shares one with `rx-node`. nil for a name no plain directory can carry.
    public static func directoryName(_ image: String) -> String? {
        guard isImageName(image) else { return nil }
        let name = image.hasPrefix("rx-") && !image.contains("/") && !image.contains(":")
            ? String(image.dropFirst(3))
            : "image-" + image.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "_") + "-" + hash(image)
        guard !name.isEmpty, name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "._-".contains($0)) }), !name.hasPrefix(".") else { return nil }
        return name
    }

    private static func hash(_ text: String) -> String { SHA256.hash(data: Data(text.utf8)).prefix(4).map { String(format: "%02x", $0) }.joined() }

    public static func userFile(for image: String, in root: URL) -> URL? {
        directoryName(image).map { root.appendingPathComponent($0, isDirectory: true).appendingPathComponent("Dockerfile") }
    }

    /// The Dockerfile RMJ ships for an `rx-*` image.
    public static func shippedFile(for image: String, in root: URL) -> URL? {
        image.hasPrefix("rx-") ? userFile(for: image, in: root) : nil
    }

    public static func hasUserFile(for image: String, in root: URL) -> Bool {
        userFile(for: image, in: root).map { FileManager.default.fileExists(atPath: $0.path) } ?? false
    }

    /// Why `text` cannot be a Dockerfile RMJ builds, or nil when it can. It is sent over stdin with no build context.
    public static func problem(with text: String) -> String? {
        let lines = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty && !$0.hasPrefix("#") }
        guard let first = lines.first else { return "The Dockerfile is empty." }
        guard first.uppercased().hasPrefix("FROM ") || first.uppercased().hasPrefix("ARG ") else { return "The first instruction must be FROM." }
        guard text.utf8.count <= maxBytes else { return "The Dockerfile is over 64 KB." }
        let local = lines.contains { line in
            let upper = line.uppercased()
            return (upper.hasPrefix("COPY ") || upper.hasPrefix("ADD ")) && !upper.contains("--FROM=")
        }
        return local ? "COPY and ADD of local files cannot work: the image is built with no files beside the Dockerfile. Download inside a RUN instead." : nil
    }

    /// A start for a new image: Node with bun and pnpm, as root, so a profile prelude can start services.
    public static func starter(for image: String) -> String {
        """
        # \(image): built on the box by Setup from this file (docker build -t \(image) -).
        # No files beside it: fetch what you need inside RUN. Add the packages your profile prelude uses.
        FROM node:22-bookworm

        RUN apt-get update && apt-get install -y --no-install-recommends \\
              bash zsh git jq curl ca-certificates \\
            && rm -rf /var/lib/apt/lists/* \\
            && npm install -g bun && corepack enable
        ENV CI=true COREPACK_ENABLE_DOWNLOAD_PROMPT=0
        WORKDIR /work

        """
    }

    /// The text to edit: the user's file, else the shipped recipe, else the starter.
    public static func editableText(for image: String, user: URL, shipped: URL?) -> String {
        if let url = userFile(for: image, in: user), let text = try? String(contentsOf: url, encoding: .utf8) { return text }
        if let url = shipped.flatMap({ shippedFile(for: image, in: $0) }), let text = try? String(contentsOf: url, encoding: .utf8) { return text }
        return starter(for: image)
    }

    public static func save(_ text: String, for image: String, in root: URL) throws {
        if let message = problem(with: text) { throw SaveError.invalid(message) }
        guard let file = userFile(for: image, in: root) else { throw SaveError.invalid("\(image) is not a name RMJ can store a Dockerfile under.") }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data((text.hasSuffix("\n") ? text : text + "\n").utf8).write(to: file, options: .atomic)
    }

    public enum SaveError: Error, CustomStringConvertible {
        case invalid(String)
        public var description: String { if case .invalid(let message) = self { return message } else { return "" } }
    }
}
