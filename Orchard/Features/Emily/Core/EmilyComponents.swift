import SwiftUI
import UIKit

enum EmilyColors {
    /// EMIs paid for someone else.
    static let other = adaptive(light: 0xB4552D, dark: 0xDB8258)
    static let overdue = adaptive(light: 0xA32B2B, dark: 0xE67270)
    static let partial = adaptive(light: 0xD97706, dark: 0xFBBF24)

    static let tagHexes = ["#0F766E", "#2563EB", "#C76C00", "#7C3AED", "#BA1A1A", "#64748B"]

    static func tag(_ hex: String?) -> Color {
        hex.flatMap { Color(hexString: $0) } ?? .secondary
    }

    private static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let value = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(
                red: CGFloat((value >> 16) & 0xFF) / 255,
                green: CGFloat((value >> 8) & 0xFF) / 255,
                blue: CGFloat(value & 0xFF) / 255,
                alpha: 1
            )
        })
    }
}

/// Fills a bar with one or two parts of a whole, each from 0 to 1.
struct EmilyBar: View {
    let fraction: Double
    let color: Color
    var secondFraction = 0.0
    var secondColor = EmilyColors.other

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 0) {
                color.frame(width: geometry.size.width * clamped(fraction))
                secondColor.frame(width: geometry.size.width * min(clamped(secondFraction), 1 - clamped(fraction)))
                Spacer(minLength: 0)
            }
        }
        .frame(height: 8)
        .background(Color.secondary.opacity(0.16))
        .clipShape(Capsule())
        .accessibilityHidden(true)
    }

    private func clamped(_ value: Double) -> Double {
        value.isFinite ? min(max(value, 0), 1) : 0
    }

    /// The share `part` is of `whole`, for drawing only.
    static func share(_ part: Int64, of whole: Int64) -> Double {
        whole > 0 ? Double(part) / Double(whole) : 0
    }
}

struct EmilyNotice: View {
    let message: String
    var retry: (() -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text(message)
                    .font(.footnote)
                    .fixedSize(horizontal: false, vertical: true)
                if let retry {
                    Button("Try Again", action: retry)
                        .font(.footnote.weight(.semibold))
                        .buttonStyle(.borderless)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

/// Says which scope to add, for a screen the token can't open.
struct EmilyMissingScopeView: View {
    let scope: EmilyScope

    var body: some View {
        ContentUnavailableView(
            "Not Allowed by This Token",
            systemImage: "lock",
            description: Text("Your API token doesn't have the \(scope.rawValue) scope. Create a token with it on your Emily server, then enter it under Edit Connection.")
        )
    }
}

/// A tab's content, or a way to connect when there's no server yet.
struct EmilyConnectedContent<Content: View>: View {
    @Environment(EmilySettings.self) private var settings

    @State private var showingConnectionSheet = false

    @ViewBuilder let content: Content

    var body: some View {
        // The sheet belongs to the stack, so it stays open once the content replaces the prompt.
        ZStack {
            if settings.connection == nil {
                ContentUnavailableView {
                    Label("Connect to Emily", systemImage: "link.badge.plus")
                } description: {
                    Text("Enter your Emily server's address and an API token to see your EMIs.")
                } actions: {
                    Button("Connect") { showingConnectionSheet = true }
                        .liquidGlassPrimary()
                }
            } else {
                content
            }
        }
        .sheet(isPresented: $showingConnectionSheet) {
            EmilyConnectionSheet()
        }
    }
}

struct EmilyTagChip: View {
    let tag: EmilyTag

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(EmilyColors.tag(tag.color))
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            Text(tag.name)
                .font(.caption)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(Color(.tertiarySystemFill), in: Capsule())
    }
}

struct EmilyMonthPicker: View {
    let title: LocalizedStringKey
    @Binding var month: EmilyMonth

    private var years: ClosedRange<Int> {
        max(month.year - 15, EmilyMonth.years.lowerBound)...min(month.year + 15, EmilyMonth.years.upperBound)
    }

    var body: some View {
        LabeledContent {
            HStack(spacing: 0) {
                Picker("Month", selection: monthNumber) {
                    ForEach(Array(EmilyMonth.monthNames.enumerated()), id: \.offset) { index, name in
                        Text(name).tag(index + 1)
                    }
                }
                Picker("Year", selection: year) {
                    ForEach(Array(years), id: \.self) { year in
                        Text(verbatim: String(year)).tag(year)
                    }
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
        } label: {
            Text(title)
        }
    }

    private var monthNumber: Binding<Int> {
        Binding(
            get: { month.month },
            set: { month = EmilyMonth(year: month.year, month: $0) ?? month }
        )
    }

    private var year: Binding<Int> {
        Binding(
            get: { month.year },
            set: { month = EmilyMonth(year: $0, month: month.month) ?? month }
        )
    }
}

/// An amount in rupees, typed as text so it never becomes a floating point number.
struct EmilyAmountField: View {
    let title: LocalizedStringKey
    @Binding var text: String
    var prompt = "0"

    var body: some View {
        LabeledContent {
            TextField(title, text: $text, prompt: Text(verbatim: prompt))
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
        } label: {
            Text(title)
        }
    }
}

struct EmilyMethodField: View {
    @Binding var method: String

    private let suggestions = ["UPI", "NEFT", "IMPS", "Card", "Net Banking"]

    var body: some View {
        HStack {
            TextField("Method (optional)", text: $method)
            Menu {
                ForEach(suggestions, id: \.self) { suggestion in
                    Button(suggestion) { method = suggestion }
                }
            } label: {
                Image(systemName: "chevron.up.chevron.down")
                    .font(.footnote)
            }
            .accessibilityLabel("Suggested methods")
        }
    }
}

struct EmilyShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

extension View {
    /// Shows a failed action's message until it's dismissed.
    func emilyErrorAlert(_ message: Binding<String?>) -> some View {
        alert(
            "That Didn't Work",
            isPresented: Binding(
                get: { message.wrappedValue != nil },
                set: { if !$0 { message.wrappedValue = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message.wrappedValue ?? "")
        }
    }
}
