import Foundation
import Testing

@testable import TellyCore

// FocusGrid gate (components.md §3, Telly rule T2): exactly one
// visible focus, 2-D remote movement, edges clamp, empty rows skip.

private let gridRows: [[String]] = [
    ["a", "b", "c"],
    ["d"],
    [],
    ["e", "f"],
]

@Test("T2: a non-empty grid always has exactly one focus on a real cell")
func focusGridHasOneFocus() {
    let grid = FocusGrid(rows: gridRows)
    #expect(grid.focusID == "a")
    #expect(!grid.isEmpty)
}

@Test("empty grids have no focus and moves are no-ops")
func emptyGridHasNoFocus() {
    var grid = FocusGrid(rows: [[], []])
    #expect(grid.focusID == nil)
    #expect(grid.isEmpty)
    #expect(grid.move(.down) == false)
    #expect(grid.focusID == nil)
}

@Test("left/right move within the row and clamp at edges (no wrap)")
func horizontalMovesClamp() {
    var grid = FocusGrid(rows: gridRows)
    #expect(grid.move(.left) == false)
    #expect(grid.focusID == "a")
    #expect(grid.move(.right) == true)
    #expect(grid.focusID == "b")
    #expect(grid.move(.right) == true)
    #expect(grid.move(.right) == false)
    #expect(grid.focusID == "c")
}

@Test("up/down keep the column clamped and skip empty rows")
func verticalMovesSkipEmptyRows() {
    var grid = FocusGrid(rows: gridRows, focus: FocusPosition(row: 0, column: 2))
    #expect(grid.move(.down) == true)
    #expect(grid.focusID == "d") // column 2 clamps into the 1-wide row
    #expect(grid.move(.down) == true)
    #expect(grid.focusID == "e") // empty row 2 skipped; column clamps again
    #expect(grid.move(.up) == true)
    #expect(grid.focusID == "d")
    #expect(grid.move(.up) == true)
    #expect(grid.focus == FocusPosition(row: 0, column: 0))
}

@Test("setFocus clamps onto a real cell")
func setFocusClamps() {
    var grid = FocusGrid(rows: gridRows)
    grid.setFocus(FocusPosition(row: 99, column: 99))
    #expect(grid.focus == FocusPosition(row: 3, column: 1))
    grid.setFocus(FocusPosition(row: 2, column: 5)) // empty row -> nearest below
    #expect(grid.focus == FocusPosition(row: 3, column: 1))
    grid.setFocus(FocusPosition(row: -3, column: -1))
    #expect(grid.focus == FocusPosition(row: 0, column: 0))
}
