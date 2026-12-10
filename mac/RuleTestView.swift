import PingMeCore
import SwiftUI

private final class RuleTestForm: ObservableObject {
    @Published var sender = ""
    @Published var subject = ""
    @Published var body = ""
    @Published var result: [RuleMatch]?
    @Published var names: [UUID: String] = [:]
    @Published var error: String?
    @Published var task: Task<Void, Never>?
}

struct RuleTestView: View {
    @ObservedObject var watcher: Watcher
    @Environment(\.dismiss) private var dismiss
    @Environment(\.pingTheme) private var theme
    @StateObject private var form = RuleTestForm()

    var body: some View {
        PingSheet(width: 540) {
            PingHeading(title: "Test rules", detail: "Run an example against your enabled rules.")
            Text(watcher.settings.ai.provider == .openAI
                 ? "Cloud processing selected. The sample and enabled rules are sent to OpenAI with your consent."
                 : "Local Ollama selected. Use synthetic email content.")
                .foregroundStyle(theme.subdued)
            PingInput(label: "Sender") { focus in TextField("Sample sender", text: $form.sender).focused(focus) }
            PingInput(label: "Subject") { focus in TextField("Sample subject", text: $form.subject).focused(focus) }
            PingInput(label: "Message") { focus in
                TextEditor(text: $form.body)
                    .accessibilityLabel("Sample email body")
                    .focused(focus)
                    .scrollContentBackground(.hidden)
                    .frame(height: 90)
            }
            if let error = form.error { Text(error).foregroundStyle(theme.danger) }
            if let result = form.result {
                Text(result.isEmpty ? "No match" : "Matched rules").font(PingType.section)
                if !result.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(result) { match in
                            PingCard {
                                VStack(alignment: .leading, spacing: PingSpace.xs) {
                                    Text(form.names[match.id] ?? "Rule").font(PingType.label).foregroundStyle(theme.accent)
                                    Text(match.explanation).textSelection(.enabled)
                                    if let deadline = match.deadline { Text("Deadline — \(deadline)").foregroundStyle(theme.subdued) }
                                }
                            }
                        }
                    }
                }
            }
        } footer: {
            HStack {
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction).buttonStyle(PingButtonStyle())
                Spacer()
                if form.task != nil { ProgressView().controlSize(.small) }
                Button("Test sample", action: run)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(PingButtonStyle(kind: .primary))
                    .disabled(form.task != nil || [form.sender, form.subject, form.body].allSatisfy(\.isEmpty))
            }
        }
        .onDisappear { form.task?.cancel() }
    }

    private func run() {
        let email = EmailExcerpt(subject: form.subject, sender: form.sender, body: form.body)
        let rules = watcher.settings.rules
        form.names = Dictionary(rules.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        form.result = nil
        form.error = nil
        form.task = Task { @MainActor in
            defer { form.task = nil }
            do {
                let result = try await watcher.testRules(email, rules: rules)
                try Task.checkCancellation()
                form.result = result
            } catch {
                if !Task.isCancelled { form.error = error.localizedDescription }
            }
        }
    }
}
