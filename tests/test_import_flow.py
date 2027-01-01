"""Run a real import, repair, database reopen and cancellation on the macOS builder."""
import pathlib
import platform
import shutil
import subprocess
import tempfile
import unittest

from test_import_recovery import HARNESS, ROOT


@unittest.skipUnless(platform.system() == 'Darwin' and shutil.which('swiftc'), 'Requires SwiftData on macOS')
class ImportFlow(unittest.TestCase):
    def test_existing_playlist_and_restart(self):
        with tempfile.TemporaryDirectory() as d:
            folder = pathlib.Path(d)
            store = (ROOT / 'Contracts/Stores.swift').read_text(encoding="utf-8")
            declarations = store[store.index('struct UserPlaylist:'):store.index('struct DownloadItem:')]
            declarations += store[store.index('extension LibraryStoring {'):]
            fixtures = HARNESS.split('@main struct Recovery')[0].replace('case http(status: Int)', 'case invalidInput(String), http(status: Int)')
            source = folder / 'Flow.swift'
            source.write_text('import Foundation\nimport Observation\n' + declarations + fixtures + FLOW, encoding='utf-8')
            files = ['Contracts/Catalog', 'Contracts/Importing', 'Services/Storage/LibraryStore',
                     'Services/Storage/LibrarySchema', 'Services/Storage/TextPattern', 'Services/YouTube/JSONNode',
                     'Services/YouTube/MusicParser', 'Services/Import/PlaylistImporter', 'Services/Import/PlaylistFile',
                     'Services/Import/PlaylistLink', 'Services/Import/ImportBatch', 'Services/Import/SongFinder',
                     'Services/Import/SongMatcher']
            exe = folder / 'flow'
            subprocess.run(['swiftc','-swift-version','6','-parse-as-library',
                            '-target',platform.machine()+'-apple-macosx14.0',
                            *[str(ROOT/(f+'.swift')) for f in files],str(source),'-o',str(exe)],check=True)
            subprocess.run([str(exe),d],check=True,timeout=40)


FLOW = r'''
func L(_ en: String, _ ru: String) -> String { en }
func localizedCollectionTitle(_ name: String) -> String { name }
func displayError(_ e: any Error) -> String { e.localizedDescription }
enum MusicService: String, Sendable { case spotify, youTube }
struct FakeAccount { var isExpired = false }
struct PublicPlaylists: Sendable {
    func spotify(id: String) async throws -> ImportedList { fatalError() }
    func appleMusic(_ url: URL) async throws -> ImportedList { fatalError() }
    func target(of url: URL) async throws -> PlaylistLink? { fatalError() }
}
@MainActor protocol AccountManaging {
    func account(for service: MusicService) -> FakeAccount?
    func songs(of service: MusicService, playlist: String?) async throws -> ImportedList
}
final class Accounts: AccountManaging {
    var title = "empty"
    func account(for service: MusicService) -> FakeAccount? { nil }
    func songs(of service: MusicService, playlist: String?) async throws -> ImportedList {
        ImportedList(title:"Collection", rows:[ImportedRow(title:title,artist:"Band")],isCutShort:playlist != nil)
    }
}
@main struct Flow {
    @MainActor static func checkNewestFirst(folder: URL) async throws {
        let db = LibraryStore(folder:folder)
        let a = song("a","One"), b = song("b","Two"), c = song("c","Three")
        let d = song("d","Four"), e = song("e","Five"), f = song("f","Six")
        let id = db.createPlaylist(named:"Order",tracks:[a]).id
        for track in [a,b,c] { db.setLiked(track,true) }
        db.add([b],to:id)
        db.add([c],to:id)
        precondition(db.playlists[0].tracks == [c,b,a] && db.liked == [c,b,a])
        db.add([d,e],to:id)
        db.merge(LibraryBackup(liked:[d,e,c]))
        precondition(db.playlists[0].tracks == [d,e,c,b,a] && db.liked == [d,e,c,b,a])
        // Moves remain meaningful, including after a merge with a previous snapshot.
        db.moveTracks(in:id,fromOffsets:IndexSet(integer:4),toOffset:0)
        var incoming = db.playlists[0]
        incoming.tracks = [a,f,c,f]
        db.merge(LibraryBackup(playlists:[incoming]))
        db.merge(LibraryBackup(playlists:[incoming]))
        precondition(db.playlists[0].tracks == [f,a,d,e,c,b])
        db.setLiked(a,false)
        db.setLiked(a,true)
        precondition(db.liked == [a,d,e,c,b])
        await db.finishWriting()
        let persisted = LibraryStore(folder:folder)
        precondition(persisted.playlists.first?.tracks == [f,a,d,e,c,b])
        precondition(persisted.liked == [a,d,e,c,b])
    }

    @MainActor static func main() async throws {
        let folder = URL(fileURLWithPath:CommandLine.arguments[1]).appending(path:"store")
        try await checkNewestFirst(folder: folder.deletingLastPathComponent().appending(path:"order"))
        let csv = Data("Artist,Title,Duration\nBand,empty,1e999".utf8)
        let parsed = try PlaylistFile.parse(csv,name:"sample")
        precondition(parsed.rows.first?.duration == nil)
        let db = LibraryStore(folder:folder)
        let catalog = Catalogue()
        let accounts = Accounts()
        let importer = PlaylistImporter(catalog:catalog, library:db, accounts:accounts)
        @MainActor func finish() async throws -> ImportResult {
            while importer.state.isRunning { try await Task.sleep(for:.milliseconds(10)) }
            guard case .finished(let result) = importer.state else { fatalError("Import failed") }
            return result
        }
        let existing = song("old","present")
        let original = db.createPlaylist(named:"Road",tracks:[existing])
        let target = ImportTarget.playlist(original.id)
        let rows = ["present","first","wrong","empty","offline","first"].map { ImportedRow(title:$0,artist:"Band") }
        importer.retry(target,original:rows)
        db.renamePlaylist(original.id,to:"Renamed")
        let result = try await finish()
        precondition(result.found == 1 && db.playlists.count == 1 && db.playlists[0].name == "Renamed")
        precondition(result.missing.map(\.reason) == [.mismatch,.empty,.network])
        let calls = await catalog.calls
        precondition(calls["present"] == nil)
        importer.reset()
        let chosen = song("chosen","Different title")
        precondition(importer.choose(chosen,for:result.missing[0],in:target))
        precondition(!importer.choose(chosen,for:result.missing[0],in:target))
        precondition(importer.choose(existing,for:result.missing[1],in:target))
        precondition(db.playlists[0].tracks.map(\.id) == ["chosen","first","old"])
        importer.start(.likedSongs(.spotify))
        let likes = try await finish()
        precondition(likes.missing.count == 1)
        importer.reset()
        await db.finishWriting()
        let reopened = LibraryStore(folder:folder)
        precondition(reopened.likedImportIssues == likes.missing)
        precondition(reopened.playlists.first?.importIssues == [result.missing[2]])
        precondition(importer.choose(chosen,for:likes.missing[0],in:.likes) && db.isLiked("chosen"))
        // The same song failed on a previous run. A successful account import clears it,
        // but must not drop unresolved rows that were absent from this export.
        let knownIssue = ImportIssue(row:ImportedRow(title:"available",artist:"Band"),reason:.network)
        let unrelated = ImportIssue(row:ImportedRow(title:"unrelated",artist:"Band"),reason:.empty)
        db.setLikedImportIssues([knownIssue,unrelated])
        accounts.title = "available"
        importer.start(.likedSongs(.spotify))
        let repeated = try await finish()
        precondition(repeated.missing == [unrelated] && db.likedImportIssues == [unrelated])
        precondition(db.isLiked("available"))
        accounts.title = "empty"
        importer.retry(target,original:nil)
        let again = try await finish()
        precondition(again.found == 0 && again.missing.count == 1)
        let latestCalls = await catalog.calls
        precondition(latestCalls["first"] == calls["first"])
        importer.start(.playlist(.spotify,id:"short",title:"Preview"))
        let short = try await finish()
        precondition(short.isCutShort && short.found == 0)
        importer.retry(short.target,original:nil)
        let check = try await finish()
        precondition(check.isCutShort && check.playlistID == short.playlistID)
        importer.retry(target,original:[ImportedRow(title:"wait",artist:"Band")])
        while await catalog.calls["wait"] == nil { await Task.yield() }
        importer.reset()
        importer.retry(target,original:[ImportedRow(title:"first",artist:"Band")])
        db.deletePlaylist(original.id)
        while importer.state.isRunning { try await Task.sleep(for:.milliseconds(10)) }
        guard case .failed = importer.state else { fatalError("Removed playlist must stay removed") }
        precondition(db.playlists.count == 1 && db.playlists[0].id == short.playlistID)
        let small = db.createPlaylist(named:"Road",tracks:[chosen])
        let large = db.createPlaylist(named:"Road",tracks:[chosen,existing])
        let oldPending = ImportIssue(row:ImportedRow(title:"older", artist:"Band"), reason:.empty)
        let resolved = ImportIssue(row:ImportedRow(title:"Second", artist:"B.A.N.D."),reason:.empty)
        db.applyImport([], remaining:[oldPending,resolved], to:large.id,partial:false)
        let file = URL(fileURLWithPath:CommandLine.arguments[1]).appending(path:"repeat.csv")
        try Data("Artist,Title\nBand,present\nBand,second\nBand,second\nBand,wrong".utf8).write(to:file)
        @MainActor func ask() async throws {
            importer.start(.spotifyCSV(file,title:" road "))
            while importer.state == .reading { try await Task.sleep(for:.milliseconds(10)) }
            guard case .destination(let title) = importer.state else { fatalError("Expected destination choice") }
            precondition(title == " road " && db.playlists.filter { $0.hasSameName(as:title) }.count == 2)
        }
        try await ask()
        importer.reset()
        precondition(importer.state == .idle && db.playlists.count == 3)
        for expected in [1,0] {
            try await ask()
            importer.selectDestination(large.id)
            let merged = try await finish()
            precondition(merged.playlistID == large.id && merged.found == expected && merged.isRepair)
            precondition(merged.missing.count == 2 && merged.missing.contains(oldPending))
            precondition(db.playlists.count == 3)
            precondition(db.playlists.first { $0.id == small.id }?.tracks == [chosen])
        }
        try await ask()
        importer.selectDestination(nil)
        let copy = try await finish()
        precondition(!copy.isRepair && copy.playlistID != large.id && db.playlists.count == 4)
        db.deletePlaylist(copy.playlistID!)
        db.deletePlaylist(small.id)
        await db.finishWriting()
        let finalStore = LibraryStore(folder:folder)
        precondition(finalStore.playlists.filter { $0.name == "Road" }.map(\.id) == [large.id])
        precondition(finalStore.playlists.first { $0.id == large.id }?.tracks.map(\.id) == ["second","chosen","old"])
        precondition(finalStore.isLiked("chosen"))
    }
}
'''
