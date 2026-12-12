import SwiftUI

/// One slider on a single line: name, slider, and its value as an editable number.
/// While the number is being typed, the slider's limits show under the row, and a value outside them
/// turns red; it is clamped to the limits when entered. Double-tap the name to reset the slider.
///
/// Sliders are locked so the list scrolls freely: long-press a row to unlock its slider. Only one
/// slider is unlocked at a time (the parent keeps which one).
struct ControlRow: View {
    let control: Control
    @Binding var value: Double
    /// Whether this row's slider is the one unlocked.
    let active: Bool
    let onActivate: () -> Void
    @State private var text = ""
    @FocusState private var editing: Bool

    /// The typed text as a number, or nil when it isn't one.
    private var typed: Double? {
        let t = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard let v = Double(t.hasPrefix("+") ? String(t.dropFirst()) : t), v.isFinite else { return nil }
        return v
    }

    private var outOfRange: Bool {
        guard let v = typed else { return false }
        return v < control.min || v > control.max
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            row
            if editing {
                Text("\(control.format(control.min)) to \(control.format(control.max))")
                    .font(.caption)
                    .foregroundStyle(outOfRange ? Color.red : Color.secondary)
            }
        }
    }

    private var row: some View {
        HStack(spacing: 8) {
            Text(control.label)
                .font(.subheadline)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: 104, alignment: .leading)
                .onTapGesture(count: 2) { value = control.default }
            Slider(value: $value, in: control.min...control.max)
                .allowsHitTesting(active)
                .opacity(active ? 1 : 0.45)
            TextField("", text: $text, prompt: Text("\(control.format(control.min))…\(control.format(control.max))"))
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(outOfRange ? Color.red : Color.primary)
                .multilineTextAlignment(.trailing)
                .keyboardType(.numbersAndPunctuation)
                .submitLabel(.done)
                .focused($editing)
                .frame(width: 60)
                .onSubmit(commit)
        }
        .padding(.vertical, 2)
        .background(active ? Color.accentColor.opacity(0.12) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
        .contentShape(Rectangle())
        .onLongPressGesture(minimumDuration: 0.35) {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            onActivate()
        }
        .onAppear { text = control.format(value) }
        .onChange(of: value) { _, v in
            if !editing { text = control.format(v) }
        }
        // Only digits, a sign and a decimal point can be typed (at most 12 characters).
        .onChange(of: text) { _, t in
            let allowed = String(t.filter { "0123456789.,+-".contains($0) }.prefix(12))
            if allowed != t { text = allowed }
        }
        .onChange(of: editing) { _, now in
            if !now { commit() }
        }
    }

    /// Applies the typed number (clamped to the slider's range); anything else puts the value back.
    private func commit() {
        if let v = typed {
            value = control.clamp(v)
        }
        text = control.format(value)
    }
}
