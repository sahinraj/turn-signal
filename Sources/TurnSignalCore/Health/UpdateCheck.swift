import Foundation

/// Looks at the project's latest release. It sends nothing about the person, and the app only tells them: it never
/// downloads or installs by itself.
public enum UpdateCheck {
    public static let feed = URL(string: "https://api.github.com/repos/sahinraj/turn-signal/releases/latest")!
    /// Where the button goes. Fixed here, so an answer from the network can't point it elsewhere.
    public static let page = URL(string: "https://github.com/sahinraj/turn-signal/releases/latest")!

    /// The version in the answer, if it's newer than this one.
    public static func newerVersion(in answer: Data, than current: String = TurnSignal.version) -> String? {
        guard let fields = (try? JSONSerialization.jsonObject(with: answer)) as? [String: Any],
            fields["draft"] as? Bool != true, fields["prerelease"] as? Bool != true,
            let tag = fields["tag_name"] as? String
        else { return nil }
        let text = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        guard let latest = ToolVersion(text), let mine = ToolVersion(current), mine < latest else { return nil }
        return text
    }
}
