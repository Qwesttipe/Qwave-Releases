import SwiftUI
import UniformTypeIdentifiers

/// Settings rows that save the library to a file and bring it back.
struct BackupGroup: View {
    @Environment(AppServices.self) private var services
    @Environment(Navigator.self) private var navigator
    @State private var backup: BackupFile?
    @State private var isRestoring = false
    @State private var message: String?

    var body: some View {
        ConnectedGroup(
            title: L("Library", "Медиатека"), footer: L(
                "A backup holds your likes, playlists, saved albums and artists, and history. Login details are left out.",
                "Резервная копия содержит любимые треки, плейлисты, сохранённые альбомы и исполнителей, а также историю. Данные для входа в неё не входят."
            )
        ) {
            Button { navigator.open(.importing) } label: { row(L("Import Playlists", "Импорт плейлистов"), symbol: "square.and.arrow.down") }
            Button { backup = BackupFile(LibraryBackup(services.library)) } label: { row(L("Back Up", "Создать резервную копию"), symbol: "arrow.up.doc") }
            Button { isRestoring = true } label: { row(L("Restore", "Восстановить"), symbol: "arrow.down.doc") }
        }
        .buttonStyle(.plain)
        .fileExporter(
            isPresented: Binding { backup != nil } set: { if !$0 { backup = nil } }, document: backup, contentType: .json,
            defaultFilename: "Qwave \(Date.now.formatted(.iso8601.year().month().day()))"
        ) { result in
            if case .failure(let error) = result { message = displayError(error) }
        }
        // On a view of its own, since one view can only present one file dialog.
        .background {
            Color.clear.fileImporter(isPresented: $isRestoring, allowedContentTypes: [.json]) { result in
                do {
                    let backup = try LibraryBackup(contentsOf: result.get())
                    services.library.merge(backup)
                    message = L("Your backup is back in the library.", "Медиатека восстановлена из резервной копии.")
                } catch {
                    message = displayError(error)
                }
            }
        }
        .alert(message ?? "", isPresented: Binding { message != nil } set: { if !$0 { message = nil } }) {
            Button(L("OK", "ОК"), role: .cancel) {}
        }
    }

    private func row(_ title: String, symbol: String) -> some View {
        ValueRow(title: title) { Image(systemName: symbol).foregroundStyle(Color.waveSecondary).accessibilityHidden(true) }
    }
}

struct BackupFile: FileDocument {
    static let readableContentTypes = [UTType.json]
    let backup: LibraryBackup

    init(_ backup: LibraryBackup) { self.backup = backup }

    init(configuration: ReadConfiguration) throws {
        backup = try LibraryBackup(data: configuration.file.regularFileContents ?? Data())
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: try JSONEncoder().encode(backup))
    }
}

extension LibraryBackup {
    @MainActor
    init(_ library: any LibraryStoring) {
        self.init(
            liked: library.liked, playlists: library.playlists, savedAlbums: library.savedAlbums, savedArtists: library.savedArtists,
            history: library.history, likedImportIssues: library.likedImportIssues
        )
    }

    init(contentsOf url: URL) throws {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        try self.init(data: Data(contentsOf: url))
    }

    init(data: Data) throws {
        guard let backup = try? JSONDecoder().decode(LibraryBackup.self, from: data) else {
            throw LastWaveError.invalidInput(L("This file is not a Qwave backup.", "Этот файл не является резервной копией Qwave."))
        }
        guard backup.version == 1 else { throw LastWaveError.invalidInput(L("This backup is from a newer version of Qwave.", "Копия создана в более новой версии Qwave.")) }
        self = backup
    }
}
