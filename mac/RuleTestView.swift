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
    @StateObject private var form = RuleTestForm()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Test rules").font(.title2)
            Text(watcher.settings.ai.provider == .openAI
                 ? "Cloud processing selected. The sample and enabled rules are sent to OpenAI with your consent."
                 : "Local Ollama selected. Use synthetic email content.")
                .foregroundStyle(.secondary)
            TextField("Sample sender", text: $form.sender)
            TextField("Sample subject", text: $form.subject)
            TextEditor(text: $form.body)
                .accessibilityLabel("Sample email body")
                .frame(height: 100)
                .border(.quaternary)
            if let error = form.error { Text(error).foregroundStyle(.red) }
            if let result = form.result {
                Text(result.isEmpty ? "No match" : "Matched rules").font(.headline)
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(result) { match in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(form.names[match.id] ?? "Rule").font(.headline)
                                Text(match.explanation).textSelection(.enabled)
                                if let deadline = match.deadline { Text("Deadline — \(deadline)") }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .frame(maxHeight: 240)
            }
            HStack {
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                if form.task != nil { ProgressView().controlSize(.small) }
                Button("Test sample", action: run)
                    .keyboardShortcut(.defaultAction)
                    .disabled(form.task != nil || [form.sender, form.subject, form.body].allSatisfy(\.isEmpty))
            }
        }
        .onDisappear { form.task?.cancel() }
        .padding(22)
        .frame(width: 540)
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
