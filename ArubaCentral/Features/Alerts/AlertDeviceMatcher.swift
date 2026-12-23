import Foundation

/// Central names the device only in an alert's text, so that is where to look for it.
enum AlertDeviceMatcher {
    private struct Match {
        let name: String
        let result: SearchResult
    }

    static func devices(in text: String, accessPoints: [AccessPoint], switches: [CentralSwitch]) -> [SearchResult] {
        var found: [Match] = []
        func check(_ names: [String?], _ result: SearchResult) {
            // Very short names would match by accident.
            let mentioned = names.compactMap { $0 }.filter { $0.count >= 3 && mentions($0, in: text) }
            if let longest = mentioned.max(by: { $0.count < $1.count }) { found.append(Match(name: longest, result: result)) }
        }
        for ap in accessPoints { check([ap.name, ap.serial, ap.macAddress], .ap(ap)) }
        for entry in switches.groupedIntoStacks() {
            switch entry {
            case .standalone(let sw):
                check([sw.name, sw.serial, sw.macAddress], .switch_(sw))
            case .stack(let stack):
                var names: [String?] = []
                for member in stack.members { names += [member.name, member.serial, member.macAddress] }
                check(names, .switch_(stack.representative))
            }
        }
        // "Gym" is dropped when "Gym Lobby" also matched: the longer name is the one meant.
        let names = found.map(\.name)
        return found.filter { match in
            !names.contains { $0.count > match.name.count && mentions(match.name, in: $0) }
        }.map(\.result)
    }

    /// As a whole name: "AP-1" isn't in "AP-10" or "AP-1-Lobby".
    private static func mentions(_ name: String, in text: String) -> Bool {
        let escaped = NSRegularExpression.escapedPattern(for: name)
        let pattern = "(?<![A-Za-z0-9])(?<![A-Za-z0-9][-_.:])" + escaped + "(?![A-Za-z0-9])(?![-_.:][A-Za-z0-9])"
        return text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
}
