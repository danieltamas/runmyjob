import Foundation

/// How a program a box requires gets into a toolchain image: RMJ's own recipes, or the destination's `install` line.
/// Setup appends one `RUN` per program to the Dockerfile RMJ ships, so a rebuild keeps them and the fingerprint covers them.
public enum ImageRecipes {
    public struct Extra: Sendable, Equatable {
        public let program: String
        public let run: String
    }

    /// Programs a Debian package of the same name provides.
    private static let apt: Set<String> = ["bash", "zsh", "git", "jq", "curl", "rsync", "make", "unzip", "zip", "ripgrep", "sqlite3", "python3", "gcc", "g++", "tmux", "wget"]

    /// Images built from the Node base: the only ones where corepack and npm exist.
    private static let nodeImages: Set<String> = ["rx-node", "rx-claude", "rx-codex"]

    /// The Dockerfile line RMJ knows for `program` in `image`, run as root while the image is built.
    public static func recipe(for program: String, image: String) -> String? {
        switch program {
        case "pnpm", "yarn": return nodeImages.contains(image) ? "corepack enable" : nil
        case "bun": return nodeImages.contains(image) ? "npm install -g bun" : nil
        case "uv": return "curl -LsSf https://astral.sh/uv/install.sh | env UV_INSTALL_DIR=/usr/local/bin UV_NO_MODIFY_PATH=1 sh"
        default: return apt.contains(program) ? "apt-get update && apt-get install -y --no-install-recommends \(program) && rm -rf /var/lib/apt/lists/*" : nil
        }
    }

    /// One printable ASCII line: it becomes the text of a `RUN` instruction and must never start another.
    public static func isInstallLine(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return !trimmed.isEmpty && !trimmed.hasSuffix("\\") && !trimmed.contains("<<") && trimmed.utf8.count <= 500 && trimmed.unicodeScalars.allSatisfy { $0.value >= 0x20 && $0.value < 0x7f }
    }

    /// What `image` needs on top of the shipped Dockerfile on this destination, and the programs that have no recipe at all.
    public static func extras(for image: String, config: DestinationConfig) -> (found: [Extra], unknown: [String]) {
        let shipped = Set(BuildEnvironments.tools(for: image))
        var seen = Set<String>()
        var found: [Extra] = [], unknown: [String] = []
        // An entry for this image only comes before one for every image, so its install line is the one used.
        let entries = (config.requires ?? []).sorted { DestinationConfig.requirement($0)?.image != nil && DestinationConfig.requirement($1)?.image == nil }
        for entry in entries {
            guard let need = DestinationConfig.requirement(entry), need.image == nil || need.image == image,
                  !shipped.contains(need.program), seen.insert(need.program).inserted else { continue }
            if let run = config.install?[entry].flatMap({ isInstallLine($0) ? $0.trimmingCharacters(in: .whitespaces) : nil }) ?? recipe(for: need.program, image: image) {
                found.append(Extra(program: need.program, run: run))
            } else {
                unknown.append(entry)
            }
        }
        return (found, unknown)
    }

    /// The shipped Dockerfile with the extras added as root, then back to the user it ended as.
    public static func apply(_ dockerfile: Data, extras: [Extra]) -> Data {
        guard !extras.isEmpty else { return dockerfile }
        let text = String(decoding: dockerfile, as: UTF8.self)
        let lastUser = text.split(separator: "\n").last { $0.hasPrefix("USER ") }.map { String($0.dropFirst(5)).trimmingCharacters(in: .whitespaces) }
        var added = ["", "# Programs this box requires beyond the shipped image (Settings > Destinations, requires and install)"]
        if lastUser != nil { added.append("USER root") }
        added += extras.map { "RUN \($0.run)" }
        if let lastUser { added.append("USER \(lastUser)") }
        return Data((text.hasSuffix("\n") ? text : text + "\n").utf8) + Data((added.joined(separator: "\n") + "\n").utf8)
    }
}
