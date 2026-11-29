import Foundation

/// Reads a box job's output for the line RMJ's own exec wrapper prints when the container has no such program: `exec: pnpm: not found`.
/// Only that line counts: a script that says "foo: not found" itself is not a gap in the image.
final class ExecNotFoundWatch: @unchecked Sendable {
    private static let pattern = try! NSRegularExpression(pattern: #"exec: ([A-Za-z0-9][A-Za-z0-9._+-]{0,63}): not found"#)
    private let lock = NSLock()
    private var tail = ""
    private var program: String?

    var found: String? { lock.withLock { program } }

    func add(_ chunk: Data) {
        lock.withLock {
            guard program == nil else { return }
            // Search everything received before trimming, so a big chunk cannot push the line out unseen; a line split
            // across two chunks is found because the end of the last one is kept (a hit is at most 80 characters).
            let text = tail + String(decoding: chunk, as: UTF8.self)
            let range = NSRange(text.startIndex..., in: text)
            if let match = Self.pattern.firstMatch(in: text, range: range), let name = Range(match.range(at: 1), in: text) { program = String(text[name]) }
            tail = String(text.suffix(128))
        }
    }
}

public enum MissingProgramRecorder {
    /// Writes `image:program` into the destination's `requires`, so the probe lists it as missing and Setup installs it.
    /// Returns whether the rules file changed. Images RMJ does not build have no recipe to apply, and a program the shipped image
    /// already holds only needs a rebuild, so neither is recorded.
    @discardableResult
    public static func record(program: String, image: String, destination: String, peerID: String, tenant: String? = nil, store: RulesStore) -> Bool {
        // `peerID` and `tenant` are those of the box the job ran on: a name that was reassigned to another box or company meanwhile is not that destination.
        guard DestinationConfig.isProgramName(program), BuildEnvironments.catalog.contains(where: { $0.image == image }),
              !BuildEnvironments.tools(for: image).contains(program),
              case .valid(var rules, fingerprint: let fingerprint) = store.load(), var config = rules.destinations[destination],
              config.peerID == peerID, tenant == nil || config.tenant == tenant else { return false }
        var requires = config.requires ?? []
        let entry = "\(image):\(program)"
        guard !requires.contains(entry), !requires.contains(program) else { return false }
        requires.append(entry)
        config.requires = requires
        rules.destinations[destination] = config
        return (try? store.save(rules, expected: fingerprint)) != nil
    }
}
