import Foundation
import Testing

@testable import TellyCore

// RemoteKeypad gate (components.md §3, T2 via FocusGrid): one
// focused key, pad moves + clamps, presses edit the query.

@Test("keypad starts focused on the first key")
func keypadInitialFocus() {
    let pad = RemoteKeypad()
    #expect(pad.focusedKey == .character("1"))
    #expect(pad.query == "")
}

@Test("pad navigation moves the single focus and clamps at edges")
func keypadNavigation() {
    var pad = RemoteKeypad()
    #expect(pad.move(.left) == false) // already at the left edge
    #expect(pad.move(.right) == true)
    #expect(pad.focusedKey == .character("2"))
    #expect(pad.move(.down) == true)
    #expect(pad.focusedKey == .character("W"))
    #expect(pad.move(.down) == true)
    #expect(pad.focusedKey == .character("S"))
    #expect(pad.move(.down) == true)
    #expect(pad.focusedKey == .character("X")) // column 1 in the action row
    #expect(pad.move(.down) == false) // bottom edge stays
}

@Test("pressing character keys builds the query; space appends")
func keypadTyping() {
    var pad = RemoteKeypad()
    pad.setQuery("")
    // Navigate Q(row1,col0) -> type, then Space(row3,col7), then A(row2,col0)
    pad.move(.down)
    #expect(pad.focusedKey == .character("Q"))
    #expect(pad.pressFocused() == false)
    pad.move(.down); pad.move(.down)
    for _ in 0..<7 { pad.move(.right) } // action-row col 7 = Space
    #expect(pad.focusedKey == .space)
    pad.pressFocused()
    pad.move(.up); pad.move(.up)
    for _ in 0..<7 { pad.move(.left) } // -> Q (1,0)
    pad.move(.down) // -> A (2,0)
    #expect(pad.focusedKey == .character("A"))
    pad.pressFocused()
    #expect(pad.query == "Q A")
}

@Test("delete and clear edit safely, including on an empty query")
func keypadEditing() {
    var pad = RemoteKeypad()
    pad.setQuery("AB")
    // Delete is action-row col 8; from (0,0): down x3 -> (3,0) 'Z', right x8.
    pad.move(.down); pad.move(.down); pad.move(.down)
    for _ in 0..<8 { pad.move(.right) }
    #expect(pad.focusedKey == .delete)
    pad.pressFocused()
    #expect(pad.query == "A")
    pad.move(.right) // Clear
    #expect(pad.focusedKey == .clear)
    pad.pressFocused()
    #expect(pad.query == "")
    pad.move(.left) // back to Delete on empty query: safe no-op
    pad.pressFocused()
    #expect(pad.query == "")
}

@Test("setFocus jumps to a tapped key")
func keypadSetFocus() {
    var pad = RemoteKeypad()
    pad.setFocus(FocusPosition(row: 3, column: 7))
    #expect(pad.focusedKey == .space)
    pad.setFocus(FocusPosition(row: 99, column: 99))
    #expect(pad.focusedKey == .done) // clamped to last cell
}

@Test("Done signals completion without editing; queryLimit caps input")
func keypadDoneAndLimit() {
    var pad = RemoteKeypad(queryLimit: 2)
    pad.move(.down); pad.move(.down); pad.move(.down)
    for _ in 0..<10 { pad.move(.right) }
    #expect(pad.focusedKey == .done)
    #expect(pad.pressFocused() == true)
    #expect(pad.query == "")

    pad.setQuery("WXYZ")
    #expect(pad.query == "WX") // setQuery truncates
    pad.move(.up); pad.move(.up); pad.move(.up)
    pad.move(.left); pad.move(.left); pad.move(.left); pad.move(.left); pad.move(.left); pad.move(.left); pad.move(.left); pad.move(.left); pad.move(.left)
    #expect(pad.focusedKey == .character("1"))
    pad.pressFocused()
    #expect(pad.query == "WX") // at limit: ignored
}
