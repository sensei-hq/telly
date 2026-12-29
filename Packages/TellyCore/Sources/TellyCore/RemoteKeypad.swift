import Foundation

/// 10-foot search keypad (components.md §3 RemoteKeypad, feedback
/// G1/G6): a focused text field plus a big-key alphabet pad driven
/// by the same single-focus rule as FocusGrid (T2). Pure model —
/// key size/type floors (T1: keys ≥80px, text ≥26px @1920) are UI
/// concerns; this type owns layout, focus, and query editing.
///
/// Layout is QWERTY rows + digits, then an action row. Focus moves
/// through an embedded FocusGrid over key labels, so the one-focus
/// invariant and edge clamping are inherited, not reimplemented.
public enum RemoteKey: Equatable, Hashable {
    case character(Character)
    case space
    case delete
    case clear
    case done

    /// Stable label used as the FocusGrid cell id.
    public var label: String {
        switch self {
        case .character(let c): return String(c)
        case .space: return "Space"
        case .delete: return "Delete"
        case .clear: return "Clear"
        case .done: return "Done"
        }
    }
}

public struct RemoteKeypad {
    /// Standard 10-foot layout: digits, QWERTY rows, actions.
    /// Computed (Swift 6 shared-mutable-state rule); the pad is tiny.
    public static var standardRows: [[RemoteKey]] {
        [
            "1234567890".map { .character($0) },
            "QWERTYUIOP".map { .character($0) },
            "ASDFGHJKL".map { .character($0) },
            [.character("Z"), .character("X"), .character("C"), .character("V"),
             .character("B"), .character("N"), .character("M"),
             .space, .delete, .clear, .done],
        ]
    }

    public private(set) var query: String
    /// Upper bound on query length; presses past it are ignored.
    public let queryLimit: Int
    private var grid: FocusGrid
    private let keyByLabel: [String: RemoteKey]

    public init(rows: [[RemoteKey]] = RemoteKeypad.standardRows, queryLimit: Int = 64) {
        precondition(queryLimit > 0, "queryLimit must be positive")
        self.query = ""
        self.queryLimit = queryLimit
        self.grid = FocusGrid(rows: rows.map { $0.map(\.label) })
        var map: [String: RemoteKey] = [:]
        for row in rows { for key in row { map[key.label] = key } }
        self.keyByLabel = map
    }

    /// The one focused key (T2), if the pad is non-empty.
    public var focusedKey: RemoteKey? {
        grid.focusID.flatMap { keyByLabel[$0] }
    }

    public var focus: FocusPosition? { grid.focus }

    @discardableResult
    public mutating func move(_ direction: FocusDirection) -> Bool {
        grid.move(direction)
    }

    /// Focus a key by position (tap target). Clamps like FocusGrid.
    public mutating func setFocus(_ position: FocusPosition) {
        grid.setFocus(position)
    }

    /// Press the focused key. Returns true when the pad signals
    /// "done searching" (the Done key); editing keys return false.
    @discardableResult
    public mutating func pressFocused() -> Bool {
        guard let key = focusedKey else { return false }
        switch key {
        case .character(let c):
            if query.count < queryLimit { query.append(c) }
        case .space:
            if query.count < queryLimit { query.append(" ") }
        case .delete:
            if !query.isEmpty { query.removeLast() }
        case .clear:
            query = ""
        case .done:
            return true
        }
        return false
    }

    /// Replace the query outright (e.g. restoring a prior search).
    /// Truncated to queryLimit.
    public mutating func setQuery(_ newQuery: String) {
        query = String(newQuery.prefix(queryLimit))
    }
}
