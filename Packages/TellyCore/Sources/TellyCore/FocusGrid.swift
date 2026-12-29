import Foundation

/// TV spatial navigation (components.md §3 FocusGrid): a single
/// visible focus moving in 2-D by remote — the Rokkit Navigator is
/// linear and cannot express rows. Acceptance is Telly rule T2:
/// exactly one thing has the focus, and you can see which.
///
/// Pure model: rows of cell ids in, focus position out. Per-screen
/// focus memory is WatchStore's job (§5: "FocusGrid reads/writes
/// it"); this type only guarantees the one-focus invariant —
/// whenever any row is non-empty, `focus` names a real cell, and
/// every move lands on a real cell or stays put (never wraps,
/// never lands in empty space). Empty rows are skipped vertically.
public enum FocusDirection {
    case up, down, left, right
}

public struct FocusPosition: Equatable, Hashable {
    public var row: Int
    public var column: Int
    public init(row: Int, column: Int) {
        self.row = row
        self.column = column
    }
}

public struct FocusGrid {
    /// Row-major cell ids. Rows may be empty; they hold no focus.
    public let rows: [[String]]
    public private(set) var focus: FocusPosition?

    public init(rows: [[String]], focus: FocusPosition? = nil) {
        self.rows = rows
        if let first = Self.firstCell(in: rows) {
            self.focus = Self.clamped(focus ?? first, in: rows) ?? first
        } else {
            self.focus = nil
        }
    }

    /// The focused cell's id (T2: the one thing with focus), if any.
    public var focusID: String? {
        guard let f = focus, rows.indices.contains(f.row),
              rows[f.row].indices.contains(f.column)
        else { return nil }
        return rows[f.row][f.column]
    }

    public var isEmpty: Bool { focus == nil }

    /// Move focus one step. Returns true when focus changed.
    /// Edges clamp: moving off a row edge or grid edge stays put.
    /// Vertical moves keep the column, clamped to the target row,
    /// skipping empty rows.
    @discardableResult
    public mutating func move(_ direction: FocusDirection) -> Bool {
        guard let current = focus else { return false }
        let target: FocusPosition?
        switch direction {
        case .left:
            target = current.column > 0
                ? FocusPosition(row: current.row, column: current.column - 1)
                : nil
        case .right:
            target = current.column + 1 < rows[current.row].count
                ? FocusPosition(row: current.row, column: current.column + 1)
                : nil
        case .up:
            target = Self.nearestNonEmptyRow(from: current.row, step: -1, in: rows)
                .map { FocusPosition(row: $0, column: min(current.column, rows[$0].count - 1)) }
        case .down:
            target = Self.nearestNonEmptyRow(from: current.row, step: 1, in: rows)
                .map { FocusPosition(row: $0, column: min(current.column, rows[$0].count - 1)) }
        }
        guard let target, target != current else { return false }
        focus = target
        return true
    }

    /// Set focus directly (store-driven, e.g. restoring per-screen
    /// memory). Clamps onto the nearest real cell; no-op when empty.
    public mutating func setFocus(_ position: FocusPosition) {
        guard let clamped = Self.clamped(position, in: rows) else { return }
        focus = clamped
    }

    private static func firstCell(in rows: [[String]]) -> FocusPosition? {
        for (r, row) in rows.enumerated() where !row.isEmpty {
            return FocusPosition(row: r, column: 0)
        }
        return nil
    }

    private static func clamped(_ position: FocusPosition, in rows: [[String]]) -> FocusPosition? {
        guard !rows.isEmpty else { return nil }
        var row = min(max(position.row, 0), rows.count - 1)
        // Walk to the nearest non-empty row (prefer downward).
        if rows[row].isEmpty {
            guard let landed = nearestNonEmptyRow(from: row, step: 1, in: rows)
                ?? nearestNonEmptyRow(from: row, step: -1, in: rows)
            else { return nil }
            row = landed
        }
        let column = min(max(position.column, 0), rows[row].count - 1)
        return FocusPosition(row: row, column: column)
    }

    private static func nearestNonEmptyRow(from row: Int, step: Int, in rows: [[String]]) -> Int? {
        var r = row + step
        while rows.indices.contains(r) {
            if !rows[r].isEmpty { return r }
            r += step
        }
        return nil
    }
}
