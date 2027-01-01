"""Verify the stored playlist wire format with the real Swift Codable types."""
import pathlib
import shutil
import subprocess
import tempfile
import unittest

APP = pathlib.Path(__file__).resolve().parents[1] / 'LastWave'


@unittest.skipUnless(shutil.which("swiftc"), "Requires Swift 6")
class ImportStorage(unittest.TestCase):
    def test_backup_round_trip_preserves_pending_music_and_reads_old_lists(self):
        stores = (APP / 'Contracts/Stores.swift').read_text(encoding="utf-8")
        models = 'struct UserPlaylist:' + stores.split("struct UserPlaylist:", 1)[1].split('/// Implemented by ' + chr(96) + 'LibraryStore', 1)[0]
        with tempfile.TemporaryDirectory() as d:
            main = pathlib.Path(d) / 'main.swift'
            main.write_text('''import Foundation
enum MusicService: String, Sendable { case spotify }
func localizedCollectionTitle(_ name: String) -> String { name }
''' + models + r'''
let old = #"{"id":"01234567-89AB-CDEF-0123-456789ABCDEF","name":"Travel","tracks":[],"modifiedAt":42}"#
let pending = #"{"id":"11111111-2222-3333-4444-555555555555","row":{"title":"Night","artist":"Sky"},"reason":"network"}"#
let updated = String(old.dropLast()) + #","importIssues":["# + pending + "]}"
for (sample, expected) in [(old,0), (updated,1)] {
    let list = try JSONDecoder().decode(UserPlaylist.self, from: Data(sample.utf8))
    let copy = try JSONEncoder().encode(LibraryBackup(playlists: [list]))
    let object = try JSONSerialization.jsonObject(with: copy) as! [String:Any]
    let first = (object["playlists"] as! [[String:Any]])[0]
    let issues = first["importIssues"] as? [[String:Any]] ?? []
    precondition(issues.count == expected, "Cannot recover unresolved songs after relaunch")
    if let issue = issues.first {
        precondition(issue["reason"] as? String == "network")
        precondition((issue["row"] as? [String:Any])?["title"] as? String == "Night")
    }
    precondition(list.name == "Travel" && list.tracks.isEmpty)
}
var list = try JSONDecoder().decode(UserPlaylist.self, from: Data(updated.utf8))
let previous = Track(id:"old", title:"Chosen by user", artists:[])
let extra = Track(id:"other", title:"Second", artists:[])
let found = Track(id:"new", title:"Night", artists:[ArtistRef(name:"Sky")])
list.tracks = [extra, previous]
list.applyImport([previous,found,found], remaining:[])
list.applyImport([found], remaining:[])
precondition(list.tracks == [found,extra,previous], "Recovered song must be first")
let initial = Track(id:"initial",title:"Opening",artists:[])
let closing = Track(id:"closing",title:"Closing",artists:[])
list.applyImport([initial,extra,closing,initial], remaining:[])
precondition(list.tracks == [initial,closing,found,extra,previous], "Keep source order within one addition")
let saved = try JSONEncoder().encode(list)
let reopened = try JSONDecoder().decode(UserPlaylist.self, from: saved)
precondition(reopened.tracks == [initial,closing,found,extra,previous])
precondition(list.importIssues == [])
precondition(list.id.uuidString == "01234567-89AB-CDEF-0123-456789ABCDEF")
let issue = ImportIssue(row: ImportedRow(title:"Unresolved",artist:"Sky"),reason:.network)
list.importIssues = nil
var newer = list
newer.importIssues = [issue]
newer.importWasPartial = true
list.restoreReport(from:newer)
precondition(list.importIssues == [issue] && list.importWasPartial == true)
list.applyImport([], remaining: [])
list.restoreReport(from:newer)
precondition(list.importIssues == [] && list.importWasPartial == true)
''', encoding="utf-8")
            exe = pathlib.Path(d) / 'storage'
            subprocess.run(['swiftc','-swift-version','6', str(APP / 'Contracts/Catalog.swift'),
                            str(APP / 'Contracts/Importing.swift'),str(main),'-o',str(exe)],check=True)
            subprocess.run([str(exe)],check=True)
