import SwiftUI

struct PromptQuickEditor: View {
    @State private var draft: PromptTab

    let onCancel: () -> Void
    let onSave: (PromptTab) -> Void

    init(prompt: PromptTab, onCancel: @escaping () -> Void, onSave: @escaping (PromptTab) -> Void) {
        _draft = State(initialValue: prompt)
        self.onCancel = onCancel
        self.onSave = onSave
    }

    private var canSave: Bool {
        !draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !draft.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        OriginAwarePopoverSurface(origin: .bottomLeading) {
            VStack(alignment: .leading, spacing: 13) {
                HStack {
                    Text("Edit prompt")
                        .font(.system(size: 14, weight: .semibold))
                    Spacer()
                    Text("Right-click tab settings")
                        .font(.system(size: 9, weight: .regular))
                        .foregroundStyle(.tertiary)
                }

                VStack(alignment: .leading, spacing: 5) {
                    Text("Name")
                        .font(.system(size: 10, weight: .regular))
                        .foregroundStyle(.secondary)
                    TextField("Prompt name", text: $draft.name)
                        .textFieldStyle(.roundedBorder)
                        .hoverOutline(cornerRadius: 6)
                }

                VStack(alignment: .leading, spacing: 5) {
                    Text("AI instructions")
                        .font(.system(size: 10, weight: .regular))
                        .foregroundStyle(.secondary)
                    TextEditor(text: $draft.prompt)
                        .font(.system(size: 12, weight: .regular))
                        .padding(7)
                        .scrollContentBackground(.hidden)
                        .background(.black.opacity(0.17), in: RoundedRectangle(cornerRadius: 8))
                        .overlay {
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(.white.opacity(0.11))
                        }
                        .hoverOutline(cornerRadius: 8)
                }

                HStack {
                    Text("The saved instructions apply to future messages using this tab.")
                        .font(.system(size: 9, weight: .regular))
                        .foregroundStyle(.tertiary)
                    Spacer()
                    Button {
                        HapticsEngine.lightTap()
                        CuelumeEngine.shared.play(.close, options: CuelumePlayOptions(emphasis: .subtle))
                        onCancel()
                    } label: {
                        Text("Cancel")
                            .padding(.horizontal, 9)
                            .frame(height: 25)
                            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(HoverButtonStyle(cornerRadius: 6))
                    .keyboardShortcut(.cancelAction)

                    Button {
                        HapticsEngine.mediumTap()
                        CuelumeEngine.shared.play(.success, options: CuelumePlayOptions(emphasis: .subtle))
                        onSave(draft)
                    } label: {
                        Text("Save")
                            .padding(.horizontal, 11)
                            .frame(height: 25)
                            .background(Color.accentColor.opacity(0.78), in: RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(HoverButtonStyle(cornerRadius: 6, hoverOpacity: 0.14))
                    .keyboardShortcut("s", modifiers: .command)
                    .disabled(!canSave)
                }
                .controlSize(.small)
            }
            .padding(15)
            .frame(width: 390, height: 310)
            .preferredColorScheme(.dark)
        }
    }
}
