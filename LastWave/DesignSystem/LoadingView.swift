import SwiftUI

/// Loads once, then shows the content, a spinner, or an error with a retry button.
struct LoadingView<Value: Sendable, Content: View>: View {
    let load: @Sendable () async throws -> Value
    @ViewBuilder let content: (Value) -> Content

    @State private var result: Result<Value, any Error>?
    @State private var attempt = 0

    var body: some View {
        Group {
            switch result {
            case nil:
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            case .success(let value):
                content(value)
            case .failure(let error):
                ContentUnavailableView {
                    Label(L("Couldn't Load This", "Не удалось загрузить данные"), systemImage: "wifi.exclamationmark")
                } description: {
                    Text(displayError(error))
                } actions: {
                    Button(L("Try Again", "Попробовать снова")) {
                        result = nil
                        attempt += 1
                    }
                    .secondaryAction()
                }
            }
        }
        .task(id: attempt) {
            if case .success = result { return }
            do {
                result = .success(try await load())
            } catch {
                if !Task.isCancelled { result = .failure(error) }
            }
        }
    }
}
