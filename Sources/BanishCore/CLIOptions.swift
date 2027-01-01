import Foundation

/// Machine-readable exit codes for banish-cli.
public enum CLIExit: Int32, Sendable {
    /// Everything is fine.
    case ok = 0
    /// Generic error, or doctor found a hard problem.
    case error = 1
    /// Unknown command or flag, missing or ambiguous argument.
    case usage = 2
    /// No app matched the query.
    case noMatch = 3
    /// Something was not found or could not be read.
    case notFound = 4
}

public enum CLIParseError: Error, Equatable, LocalizedError, Sendable {
    case unknownOption(String)
    case missingValue(String)
    case emptyValue(String)

    public var errorDescription: String? {
        switch self {
        case .unknownOption(let option):
            return "Unknown option “\(option)”."
        case .missingValue(let option):
            return "Option \(option) needs a value."
        case .emptyValue(let option):
            return "Option \(option) needs a non-empty value."
        }
    }
}

/// Global flags plus positional command/arguments, parsed independently of order.
public struct CLIOptions: Sendable, Equatable {
    public var json = false
    public var verbose = false
    public var quiet = false
    public var noColor = false
    public var includeHidden = false
    public var excludes: [String] = []
    public var preserveData = false
    public var preserveSettings = false
    public var dryRun = false
    public var help = false
    public var version = false
    public var size = false
    public var positionals: [String] = []

    public init() {}

    public var command: String? { positionals.first }
    public var arguments: [String] { positionals.count > 1 ? Array(positionals.dropFirst()) : [] }

    public static func parse(_ arguments: [String]) throws -> CLIOptions {
        var options = CLIOptions()
        var index = 0
        var literal = false

        while index < arguments.count {
            let argument = arguments[index]
            index += 1

            if literal {
                options.positionals.append(argument)
                continue
            }
            if argument == "--" {
                literal = true
                continue
            }
            if argument == "-" || !argument.hasPrefix("-") {
                options.positionals.append(argument)
                continue
            }

            let name: String
            var inlineValue: String?
            if argument.hasPrefix("--"), let equals = argument.firstIndex(of: "=") {
                name = String(argument[..<equals])
                inlineValue = String(argument[argument.index(after: equals)...])
            } else {
                name = argument
            }

            if inlineValue != nil, name != "--exclude" {
                throw CLIParseError.unknownOption(argument)
            }

            switch name {
            case "--json": options.json = true
            case "--verbose": options.verbose = true
            case "--quiet": options.quiet = true
            case "--no-color": options.noColor = true
            case "--include-hidden": options.includeHidden = true
            case "--preserve-data": options.preserveData = true
            case "--preserve-settings": options.preserveSettings = true
            case "--dry-run": options.dryRun = true
            case "--help", "-h": options.help = true
            case "--version": options.version = true
            case "--size": options.size = true
            case "--exclude":
                let value: String
                if let inlineValue {
                    value = inlineValue
                } else {
                    guard index < arguments.count else {
                        throw CLIParseError.missingValue("--exclude")
                    }
                    value = arguments[index]
                    index += 1
                }
                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { throw CLIParseError.emptyValue("--exclude") }
                options.excludes.append(trimmed)
            default:
                throw CLIParseError.unknownOption(argument)
            }
        }

        return options
    }

    /// True when `--exclude` names this bundle ID or app name (case-insensitive).
    public func isExcluded(bundleID: String, name: String?) -> Bool {
        guard !excludes.isEmpty else { return false }
        let id = bundleID.lowercased()
        let label = name?.lowercased()
        return excludes.contains { value in
            let wanted = value.lowercased()
            return wanted == id || (label != nil && wanted == label)
        }
    }

    public var hasPreserveFlags: Bool { preserveData || preserveSettings }

    /// `--preserve-data` skips non-application, non-cache/log/savedState items;
    /// `--preserve-settings` skips preferences, support, containers and web items.
    public func isPreserved(_ category: Category) -> Bool {
        let data = preserveData &&
            ![.application, .cache, .logs, .savedState].contains(category)
        let settings = preserveSettings &&
            [.preferences, .support, .containers, .web].contains(category)
        return data || settings
    }

    /// Flag names that caused preservation, for human output.
    public var preserveSummary: String? {
        switch (preserveData, preserveSettings) {
        case (true, true): return "--preserve-data and --preserve-settings"
        case (true, false): return "--preserve-data"
        case (false, true): return "--preserve-settings"
        default: return nil
        }
    }

    /// Items that would still be recommended (ticked by default) after preserve flags.
    public func recommended(in candidates: [Candidate]) -> [Candidate] {
        candidates.filter { $0.preselected && !isPreserved($0.category) }
    }

    public static func colorEnabled(
        isTTY: Bool,
        noColor: Bool,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> Bool {
        isTTY && !noColor && environment["NO_COLOR"] == nil &&
            environment["TERM"] != "dumb"
    }
}

/// ANSI styling for human output; plain text when disabled.
public struct CLIStyle: Sendable {
    public let enabled: Bool

    public init(enabled: Bool) {
        self.enabled = enabled
    }

    private func wrap(_ code: String, _ text: String) -> String {
        enabled ? "\u{1B}[\(code)m\(text)\u{1B}[0m" : text
    }

    public func bold(_ text: String) -> String { wrap("1", text) }
    public func dim(_ text: String) -> String { wrap("2", text) }
    public func green(_ text: String) -> String { wrap("32", text) }
    public func yellow(_ text: String) -> String { wrap("33", text) }
    public func red(_ text: String) -> String { wrap("31", text) }
}

public enum BanishVersion {
    public static let current = "0.3.0"
    public static let environmentKey = "BANISH_VERSION"

    /// `BANISH_VERSION` overrides the built-in version (for packaged builds and tests).
    public static func value(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> String {
        if let override = environment[environmentKey]?
            .trimmingCharacters(in: .whitespacesAndNewlines), !override.isEmpty {
            return override
        }
        return current
    }
}
