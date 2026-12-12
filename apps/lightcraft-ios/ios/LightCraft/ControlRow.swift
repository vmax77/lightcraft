import SwiftUI

/// One slider on a single line: name, slider, and its value as an editable number.
/// Double-tap the name to reset the slider to its default.
struct ControlRow: View {
    let control: Control
    @Binding var value: Double
    @State private var text = ""
    @FocusState private var editing: Bool

    var body: some View {
        HStack(spacing: 8) {
            Text(control.label)
                .font(.subheadline)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: 104, alignment: .leading)
                .onTapGesture(count: 2) { value = control.default }
            Slider(value: $value, in: control.min...control.max)
            TextField("", text: $text)
                .font(.subheadline.monospacedDigit())
                .multilineTextAlignment(.trailing)
                .keyboardType(.numbersAndPunctuation)
                .submitLabel(.done)
                .focused($editing)
                .frame(width: 60)
                .onSubmit(commit)
        }
        .onAppear { text = control.format(value) }
        .onChange(of: value) { _, v in
            if !editing { text = control.format(v) }
        }
        .onChange(of: editing) { _, now in
            if !now { commit() }
        }
    }

    /// Applies the typed number (clamped to the slider's range); anything else puts the value back.
    private func commit() {
        let typed = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        if let v = Double(typed.hasPrefix("+") ? String(typed.dropFirst()) : typed), v.isFinite {
            value = control.clamp(v)
        }
        text = control.format(value)
    }
}
