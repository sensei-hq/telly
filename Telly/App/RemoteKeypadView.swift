import SwiftUI
import TellyCore

/// 10-foot search pad (components.md §3 RemoteKeypad): big keys over
/// the TellyCore RemoteKeypad model — the model owns the single
/// focus (T2) and query editing; this view renders it and forwards
/// d-pad moves (.onMoveCommand) + taps into the model. Key height
/// 80pt and type ≥26pt follow Telly rule T1 (settings-type floor G6).
/// Focused key speaks the app's existing language: white platter,
/// dark text, slight scale (TabPillStyle).
struct RemoteKeypadView: View {
    @Binding var query: String
    var onDone: () -> Void = {}
    @State private var pad = RemoteKeypad()
    @FocusState private var focusedLabel: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            // Focused field readout: the query the pad is editing.
            HStack(spacing: 14) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 26))
                    .foregroundStyle(Theme.secondaryText)
                Text(pad.query.isEmpty ? "Search" : pad.query)
                    .font(.system(size: 30, weight: .medium))
                    .foregroundStyle(pad.query.isEmpty
                        ? Theme.secondaryText : Theme.primaryText)
                    .lineLimit(1)
            }
            .padding(.horizontal, 60)

            VStack(spacing: 12) {
                ForEach(Array(RemoteKeypad.standardRows.enumerated()), id: \.offset) { rowIndex, row in
                    HStack(spacing: 12) {
                        ForEach(Array(row.enumerated()), id: \.offset) { colIndex, key in
                            keyButton(key, row: rowIndex, column: colIndex)
                        }
                    }
                }
            }
            .padding(.horizontal, 60)
        }
        .onAppear {
            pad.setQuery(query)
            focusedLabel = pad.focusedKey?.label
        }
        .onMoveCommand { direction in
            let mapped: FocusDirection
            switch direction {
            case .left: mapped = .left
            case .right: mapped = .right
            case .up: mapped = .up
            case .down: mapped = .down
            @unknown default: return
            }
            pad.move(mapped)
            focusedLabel = pad.focusedKey?.label
        }
    }

    private func keyButton(_ key: RemoteKey, row: Int, column: Int) -> some View {
        let isFocused = pad.focusedKey == key
        return Button {
            focusKey(key, row: row, column: column)
            pressFocused()
        } label: {
            Text(key.label)
                .font(.system(size: 30, weight: .medium))
                .frame(maxWidth: .infinity, minHeight: 80)
                .foregroundStyle(isFocused ? Theme.background : Theme.primaryText)
                .background(isFocused ? Color.white : Theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .scaleEffect(isFocused ? 1.06 : 1)
                .animation(.easeOut(duration: 0.15), value: isFocused)
        }
        .buttonStyle(.plain)
        .focused($focusedLabel, equals: key.label)
        .onTapGesture {
            focusKey(key, row: row, column: column)
            pressFocused()
        }
    }

    private func focusKey(_ key: RemoteKey, row: Int, column: Int) {
        pad.setFocus(FocusPosition(row: row, column: column))
        focusedLabel = key.label
    }

    private func pressFocused() {
        let done = pad.pressFocused()
        query = pad.query
        if done { onDone() }
    }
}
