import Foundation
import SwiftUI

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// MARK: - Keyboard Dismissal

/// Resigns the active software keyboard on iOS without affecting macOS compilation.
public enum AGUIKeyboard {
    public static func dismiss() {
        #if canImport(UIKit)
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                _ = UIApplication.shared.sendAction(
                    #selector(UIResponder.resignFirstResponder),
                    to: nil,
                    from: nil,
                    for: nil
                )
            }
        } else {
            Task { @MainActor in
                UIApplication.shared.sendAction(
                    #selector(UIResponder.resignFirstResponder),
                    to: nil,
                    from: nil,
                    for: nil
                )
            }
        }
        #endif
    }
}

// MARK: - Link URL Resolution

public enum AGUILinkResolver {
    /// Resolves a destination `URL` from either a direct `url` string (with state interpolation)
    /// or an `artifactId` referencing a `.url` artifact.
    public static func resolveURL(
        url: String?,
        artifactId: String?,
        artifacts: [String: AGUIArtifact],
        store: AGUIStateStore,
        scope: AGUIEvaluationScope = .empty
    ) -> URL? {
        if let url {
            let interpolated = store.interpolate(url, scope: scope).trimmingCharacters(in: .whitespacesAndNewlines)
            if !interpolated.isEmpty, let parsed = URL(string: interpolated), parsed.scheme != nil {
                return parsed
            }
        }
        if let artifactId, let artifact = artifacts[artifactId] {
            if case .url(let artifactURL) = artifact.source {
                let interpolated = store.interpolate(artifactURL, scope: scope).trimmingCharacters(in: .whitespacesAndNewlines)
                if !interpolated.isEmpty, let parsed = URL(string: interpolated), parsed.scheme != nil {
                    return parsed
                }
            }
        }
        return nil
    }
}

// MARK: - Toggle

struct AGUIToggleView: View {
    let label: String
    let bind: String
    let systemImage: String?
    let toggleStyle: AGUIToggleStyleToken?
    let store: AGUIStateStore

    var body: some View {
        let resolvedLabel = store.interpolate(label)

        Toggle(isOn: store.boolBinding(for: bind)) {
            if let systemImage, !systemImage.isEmpty {
                Label(resolvedLabel, systemImage: systemImage)
            } else {
                Text(resolvedLabel)
            }
        }
        .modifier(AGUIToggleStyleModifier(token: toggleStyle))
    }
}

// MARK: - TextField

struct AGUITextFieldView: View {
    let placeholder: String
    let label: String?
    let bind: String
    let secure: Bool?
    let keyboardType: AGUIKeyboardType?
    let autocapitalization: AGUIAutocapitalization?
    let autocorrectionDisabled: Bool?
    let textFieldStyle: AGUITextFieldStyleToken?
    let submitLabel: AGUISubmitLabel?
    let autoFocus: Bool?
    let clearButton: Bool?
    let onSubmit: [AGUIAction]?
    let style: AGUIStyle
    let store: AGUIStateStore
    let actionContext: AGUIActionExecutionContext

    @FocusState private var isFocused: Bool

    private var effectiveStyle: AGUITextFieldStyleToken {
        if let textFieldStyle {
            return textFieldStyle
        }
        if style.backgroundColor != nil || style.borderColor != nil {
            return .plain
        }
        return .roundedBorder
    }

    var body: some View {
        let resolvedPlaceholder = store.interpolate(placeholder)
        let resolvedLabel = label.map { store.interpolate($0) }
        let binding = store.stringBinding(for: bind)

        fieldContainer(label: resolvedLabel, placeholder: resolvedPlaceholder, binding: binding)
            .onAppear {
                if autoFocus == true {
                    Task { @MainActor in
                        // Delay focus slightly so overlay / matchedGeometry spring transitions complete smoothly before the keyboard rises.
                        try? await Task.sleep(nanoseconds: 360_000_000)
                        isFocused = true
                    }
                }
            }
    }

    @ViewBuilder
    private func fieldContainer(label: String?, placeholder: String, binding: Binding<String>) -> some View {
        let input = field(label: label, placeholder: placeholder, binding: binding)
            .focused($isFocused)
            .modifier(AGUITextFieldStyleModifier(token: effectiveStyle))
            .modifier(AGUIKeyboardTypeModifier(keyboardType: keyboardType))
            .modifier(AGUIAutocapitalizationModifier(autocapitalization: autocapitalization))
            .modifier(OptionalAutocorrectionModifier(disabled: autocorrectionDisabled))
            .modifier(OptionalSubmitLabelModifier(submitLabel: submitLabel))
            .onSubmit {
                isFocused = false
                if let onSubmit, !onSubmit.isEmpty {
                    store.execute(onSubmit, context: actionContext)
                }
            }

        if clearButton == true {
            HStack(spacing: 6) {
                input
                if !binding.wrappedValue.isEmpty {
                    Button {
                        binding.wrappedValue = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear")
                }
            }
        } else {
            input
        }
    }

    @ViewBuilder
    private func field(label: String?, placeholder: String, binding: Binding<String>) -> some View {
        if secure == true {
            if let label, !label.isEmpty {
                SecureField(label, text: binding, prompt: placeholder.isEmpty ? nil : Text(placeholder))
            } else {
                SecureField(placeholder, text: binding)
            }
        } else {
            if let label, !label.isEmpty {
                TextField(label, text: binding, prompt: placeholder.isEmpty ? nil : Text(placeholder))
            } else {
                TextField(placeholder, text: binding)
            }
        }
    }
}

// MARK: - TextArea

struct AGUITextAreaView: View {
    let placeholder: String?
    let bind: String
    let minHeight: Double?
    let autocorrectionDisabled: Bool?
    let style: AGUIStyle
    let store: AGUIStateStore

    private var hasCustomContainerStyle: Bool {
        style.backgroundColor != nil || style.borderColor != nil
    }

    private var resolvedMinHeight: CGFloat? {
        if let minHeight {
            return CGFloat(max(minHeight, 36))
        }
        if style.height == nil && style.maxHeight == nil {
            return 100
        }
        return nil
    }

    var body: some View {
        let binding = store.stringBinding(for: bind)
        let resolvedPlaceholder = placeholder.map { store.interpolate($0) } ?? ""

        ZStack(alignment: .topLeading) {
            TextEditor(text: binding)
                .scrollContentBackground(.hidden)
                .modifier(OptionalAutocorrectionModifier(disabled: autocorrectionDisabled))
                .padding(4)

            if binding.wrappedValue.isEmpty && !resolvedPlaceholder.isEmpty {
                Text(resolvedPlaceholder)
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 12)
                    .allowsHitTesting(false)
            }
        }
        .frame(minHeight: resolvedMinHeight, alignment: .topLeading)
        .modifier(DefaultTextAreaChromeModifier(enabled: !hasCustomContainerStyle))
    }
}

// MARK: - Picker

struct AGUIPickerView: View {
    let label: String
    let options: [AGUIPickerOption]
    let optionsBind: String?
    let placeholder: String?
    let bind: String
    let pickerStyle: AGUIPickerStyleToken?
    let store: AGUIStateStore

    private var resolvedOptions: [AGUIPickerOption] {
        var base: [AGUIPickerOption]
        if let optionsBind, let array = store.value(forPath: optionsBind)?.arrayValue {
            base = AGUIPickerOption.fromStateValues(array)
        } else {
            base = options
        }

        if let placeholder, !placeholder.isEmpty, !base.contains(where: { $0.value.isEmpty }) {
            let resolvedPlaceholder = store.interpolate(placeholder)
            base.insert(AGUIPickerOption(label: resolvedPlaceholder, value: ""), at: 0)
        }
        return base
    }

    var body: some View {
        let resolvedLabel = store.interpolate(label)
        let currentOptions = resolvedOptions
        let defaultOption = placeholder != nil ? "" : (currentOptions.first?.value ?? "")
        let binding = store.stringBinding(for: bind, default: defaultOption)

        Group {
            if currentOptions.isEmpty {
                if resolvedLabel.isEmpty {
                    Text(placeholder.map { store.interpolate($0) } ?? "No options")
                        .foregroundStyle(.secondary)
                } else {
                    LabeledContent(resolvedLabel) {
                        Text(placeholder.map { store.interpolate($0) } ?? "No options")
                            .foregroundStyle(.secondary)
                    }
                }
            } else if resolvedLabel.isEmpty {
                pickerControl(label: "", options: currentOptions, binding: binding)
                    .labelsHidden()
            } else if pickerStyle == nil || pickerStyle == .automatic || pickerStyle == .menu {
                LabeledContent(resolvedLabel) {
                    pickerControl(label: resolvedLabel, options: currentOptions, binding: binding)
                        .labelsHidden()
                }
            } else if pickerStyle == .segmented {
                VStack(alignment: .leading, spacing: 6) {
                    Text(resolvedLabel)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    pickerControl(label: resolvedLabel, options: currentOptions, binding: binding)
                        .labelsHidden()
                }
            } else {
                pickerControl(label: resolvedLabel, options: currentOptions, binding: binding)
            }
        }
    }

    @ViewBuilder
    private func pickerControl(
        label: String,
        options: [AGUIPickerOption],
        binding: Binding<String>
    ) -> some View {
        Picker(label, selection: binding) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                if let systemImage = option.systemImage, !systemImage.isEmpty {
                    Label(store.interpolate(option.label), systemImage: systemImage)
                        .tag(option.value)
                } else {
                    Text(store.interpolate(option.label))
                        .tag(option.value)
                }
            }
        }
        .modifier(AGUIPickerStyleModifier(token: pickerStyle))
    }
}

// MARK: - DatePicker

struct AGUIDatePickerView: View {
    let label: String
    let bind: String
    let displayedComponents: [AGUIDatePickerComponent]?
    let datePickerStyle: AGUIDatePickerStyleToken?
    let minDate: String?
    let maxDate: String?
    let store: AGUIStateStore

    var body: some View {
        let resolvedLabel = store.interpolate(label)
        let components = AGUIDatePickerComponent.swiftUIComponents(from: displayedComponents)
        let binding = store.dateBinding(for: bind, components: displayedComponents)
        let parsedMin = minDate.flatMap { AGUIDateCodec.parse($0) }
        let parsedMax = maxDate.flatMap { AGUIDateCodec.parse($0) }

        pickerBody(
            label: resolvedLabel,
            binding: binding,
            components: components,
            minDate: parsedMin,
            maxDate: parsedMax
        )
        .modifier(OptionalLabelsHiddenModifier(hidden: resolvedLabel.isEmpty))
        .modifier(AGUIDatePickerStyleModifier(token: datePickerStyle))
    }

    @ViewBuilder
    private func pickerBody(
        label: String,
        binding: Binding<Date>,
        components: DatePickerComponents,
        minDate: Date?,
        maxDate: Date?
    ) -> some View {
        if let minDate, let maxDate, minDate <= maxDate {
            DatePicker(label, selection: binding, in: minDate...maxDate, displayedComponents: components)
        } else if let minDate {
            DatePicker(label, selection: binding, in: minDate..., displayedComponents: components)
        } else if let maxDate {
            DatePicker(label, selection: binding, in: ...maxDate, displayedComponents: components)
        } else {
            DatePicker(label, selection: binding, displayedComponents: components)
        }
    }
}

// MARK: - Slider

struct AGUISliderView: View {
    let bind: String
    let minValue: Double?
    let maxValue: Double?
    let step: Double?
    let label: String?
    let store: AGUIStateStore

    private var resolvedRange: ClosedRange<Double> {
        let lower = minValue ?? 0.0
        let defaultUpper = lower < 1.0 ? 1.0 : lower + 100.0
        let requestedUpper = maxValue ?? defaultUpper
        let upper = requestedUpper > lower ? requestedUpper : lower + 1.0
        return lower...upper
    }

    var body: some View {
        let range = resolvedRange
        let binding = store.doubleBinding(for: bind, default: range.lowerBound, clampedTo: range)
        let resolvedLabel = label.map { store.interpolate($0) }

        sliderControl(binding: binding, range: range, label: resolvedLabel)
    }

    @ViewBuilder
    private func sliderControl(binding: Binding<Double>, range: ClosedRange<Double>, label: String?) -> some View {
        if let step, step > 0 {
            Slider(value: binding, in: range, step: step) {
                if let label, !label.isEmpty {
                    Text(label)
                }
            }
        } else {
            Slider(value: binding, in: range) {
                if let label, !label.isEmpty {
                    Text(label)
                }
            }
        }
    }
}

// MARK: - Link

struct AGUILinkView: View {
    let label: String
    let url: String?
    let artifactId: String?
    let systemImage: String?
    let artifacts: [String: AGUIArtifact]
    let store: AGUIStateStore
    var scope: AGUIEvaluationScope = .empty

    var body: some View {
        let resolvedLabel = store.interpolate(label, scope: scope)
        let destination = AGUILinkResolver.resolveURL(
            url: url,
            artifactId: artifactId,
            artifacts: artifacts,
            store: store,
            scope: scope
        )

        if let destination {
            Link(destination: destination) {
                linkLabel(resolvedLabel)
            }
        } else {
            linkLabel(resolvedLabel)
                .foregroundStyle(.secondary)
                .disabled(true)
        }
    }

    @ViewBuilder
    private func linkLabel(_ text: String) -> some View {
        if let systemImage, !systemImage.isEmpty {
            Label(text, systemImage: systemImage)
        } else {
            Text(text)
        }
    }
}

// MARK: - ProgressView

struct AGUIProgressView: View {
    let label: String?
    let value: Double?
    let valueBind: String?
    let total: Double?
    let progressStyle: AGUIProgressStyleToken?
    let tint: String?
    let store: AGUIStateStore
    var scope: AGUIEvaluationScope = .empty

    private var resolvedValue: Double? {
        if let valueBind {
            return store.value(forPath: valueBind, scope: scope)?.doubleValue
        }
        return value
    }

    private var resolvedTotal: Double {
        let raw = total ?? 1.0
        return raw > 0 ? raw : 1.0
    }

    var body: some View {
        let resolvedLabel = label.map { store.interpolate($0, scope: scope) }
        let resolvedTint = tint.flatMap { AGUIColorParser.color(from: store.interpolate($0, scope: scope)) }

        progressControl(label: resolvedLabel)
            .modifier(AGUIProgressStyleModifier(token: progressStyle))
            .modifier(OptionalTintModifier(color: resolvedTint))
    }

    @ViewBuilder
    private func progressControl(label: String?) -> some View {
        if let current = resolvedValue {
            let maxTotal = resolvedTotal
            let clamped = min(max(current, 0), maxTotal)
            if let label, !label.isEmpty {
                ProgressView(label, value: clamped, total: maxTotal)
            } else {
                ProgressView(value: clamped, total: maxTotal)
            }
        } else {
            if let label, !label.isEmpty {
                ProgressView(label)
            } else {
                ProgressView()
            }
        }
    }
}

// MARK: - Supporting Style & Input Modifiers

private struct AGUIToggleStyleModifier: ViewModifier {
    let token: AGUIToggleStyleToken?

    @ViewBuilder
    func body(content: Content) -> some View {
        switch token {
        case .switch:
            content.toggleStyle(.switch)
        case .button:
            content.toggleStyle(.button)
        case .automatic, .none:
            content.toggleStyle(.automatic)
        }
    }
}

private struct AGUITextFieldStyleModifier: ViewModifier {
    let token: AGUITextFieldStyleToken

    @ViewBuilder
    func body(content: Content) -> some View {
        switch token {
        case .plain:
            content.textFieldStyle(.plain)
        case .roundedBorder:
            content.textFieldStyle(.roundedBorder)
        case .automatic:
            content.textFieldStyle(.automatic)
        }
    }
}

private struct AGUIKeyboardTypeModifier: ViewModifier {
    let keyboardType: AGUIKeyboardType?

    @ViewBuilder
    func body(content: Content) -> some View {
        #if os(iOS)
        if let keyboardType {
            switch keyboardType {
            case .default:
                content.keyboardType(.default)
            case .email:
                content.keyboardType(.emailAddress)
            case .number:
                content.keyboardType(.numberPad)
            case .decimal:
                content.keyboardType(.decimalPad)
            case .url:
                content.keyboardType(.URL)
            case .phone:
                content.keyboardType(.phonePad)
            }
        } else {
            content
        }
        #else
        content
        #endif
    }
}

private struct AGUIAutocapitalizationModifier: ViewModifier {
    let autocapitalization: AGUIAutocapitalization?

    @ViewBuilder
    func body(content: Content) -> some View {
        #if os(iOS)
        if let autocapitalization {
            switch autocapitalization {
            case .sentences:
                content.textInputAutocapitalization(.sentences)
            case .words:
                content.textInputAutocapitalization(.words)
            case .characters:
                content.textInputAutocapitalization(.characters)
            case .never:
                content.textInputAutocapitalization(.never)
            }
        } else {
            content
        }
        #else
        content
        #endif
    }
}

private struct OptionalAutocorrectionModifier: ViewModifier {
    let disabled: Bool?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let disabled {
            content.autocorrectionDisabled(disabled)
        } else {
            content
        }
    }
}

private struct OptionalSubmitLabelModifier: ViewModifier {
    let submitLabel: AGUISubmitLabel?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let submitLabel {
            content.submitLabel(submitLabel.swiftUISubmitLabel)
        } else {
            content
        }
    }
}

private struct OptionalLabelsHiddenModifier: ViewModifier {
    let hidden: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if hidden {
            content.labelsHidden()
        } else {
            content
        }
    }
}

private struct DefaultTextAreaChromeModifier: ViewModifier {
    let enabled: Bool

    private var surfaceColor: Color {
        #if canImport(UIKit)
        Color(uiColor: .systemBackground)
        #elseif canImport(AppKit)
        Color(nsColor: .textBackgroundColor)
        #else
        Color.white
        #endif
    }

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content
                .background(surfaceColor, in: RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color.gray.opacity(0.35), lineWidth: 1)
                )
        } else {
            content
        }
    }
}

private struct AGUIPickerStyleModifier: ViewModifier {
    let token: AGUIPickerStyleToken?

    @ViewBuilder
    func body(content: Content) -> some View {
        switch token {
        case .menu:
            content.pickerStyle(.menu)
        case .segmented:
            content.pickerStyle(.segmented)
        case .inline:
            content.pickerStyle(.inline)
        case .wheel:
            #if os(iOS)
            content.pickerStyle(.wheel)
            #else
            content.pickerStyle(.automatic)
            #endif
        case .automatic, .none:
            content.pickerStyle(.automatic)
        }
    }
}

private struct AGUIDatePickerStyleModifier: ViewModifier {
    let token: AGUIDatePickerStyleToken?

    @ViewBuilder
    func body(content: Content) -> some View {
        switch token {
        case .compact:
            content.datePickerStyle(.compact)
        case .graphical:
            content.datePickerStyle(.graphical)
        case .wheel:
            #if os(iOS)
            content.datePickerStyle(.wheel)
            #else
            content.datePickerStyle(.automatic)
            #endif
        case .automatic, .none:
            content.datePickerStyle(.automatic)
        }
    }
}

private struct AGUIProgressStyleModifier: ViewModifier {
    let token: AGUIProgressStyleToken?

    @ViewBuilder
    func body(content: Content) -> some View {
        switch token {
        case .linear:
            content.progressViewStyle(.linear)
        case .circular:
            content.progressViewStyle(.circular)
        case .automatic, .none:
            content.progressViewStyle(.automatic)
        }
    }
}

private struct OptionalTintModifier: ViewModifier {
    let color: Color?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let color {
            content.tint(color)
        } else {
            content
        }
    }
}
