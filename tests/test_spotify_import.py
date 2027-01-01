"""Exercise the Foundation-only Spotify importer on a Swift 6 host."""
import pathlib
import shutil
import subprocess
import tempfile
import unittest


ROOT = pathlib.Path(__file__).resolve().parents[1]
SOURCE = ROOT / "LastWave/Features/Accounts/SpotifyExport.swift"


class SpotifyImportTests(unittest.TestCase):
    def test_import_passes_the_original_spotify_title_separately_from_the_file(self):
        screen = SOURCE.with_name("ImportView.swift").read_text(encoding="utf-8")
        self.assertRegex(screen, r"\.start\(\.spotifyCSV\(file,\s*title:\s*playlist\.title\)\)")

    def test_selected_playlist_preserves_order_and_excludes_private_fields(self):
        self.assertTrue(SOURCE.is_file(), "Missing local Spotify export reader")
        if not shutil.which("swiftc"):
            self.skipTest("Requires a Swift 6 toolchain")
        with tempfile.TemporaryDirectory() as directory:
            main = pathlib.Path(directory) / "main.swift"
            main.write_text(r'''
import Foundation

// Exercise the Russian branch of the app's localization function in this standalone build.
func L(_ english: String, _ russian: String) -> String { russian }

for problem in [SpotifyExport.Problem.unreadable, .noSongs, .tooLarge, .playlistTooLarge] {
    precondition(problem.localizedDescription.range(of: "[А-Яа-я]", options: .regularExpression) != nil)
}

let fixture = #"""
{"playlists":[
  {"name":"Road / Trips","items":[
    {"track":{"artistName":"Группа","trackName":"Дождь","trackUri":"secret"}},
    {"track":null,"episode":{"episodeName":"Podcast"}},null,
    {"track":{"artistName":" A, B ","trackName":"Say \"hi\"\nnow"},"addedDate":"private"},
    {"track":{"artistName":"Группа","trackName":"Дождь"}},
    {"track":{"artistName":3,"trackName":"Bad"}}
  ]},
  {"name":"Road / Trips","items":[{"localTrack":{"artistName":"Else","trackName":"Other","path":"private"}}]}
],"email":"private"}
"""#
let source = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
defer { try? FileManager.default.removeItem(at: source) }
try (Data([0xef, 0xbb, 0xbf]) + Data(fixture.utf8)).write(to: source)
let lists = try SpotifyExport.read(source)
precondition(lists.count == 2 && lists[0].title == lists[1].title)
precondition(lists[0].title == "Road / Trips")
precondition(lists[0].count == 3 && lists[0].skipped == 3)
precondition(lists[1].count == 1 && lists[1].skipped == 0)
let csv = try lists[0].writeTemporaryCSV()
defer { try? FileManager.default.removeItem(at: csv.deletingLastPathComponent()) }
precondition(csv.deletingPathExtension().lastPathComponent != lists[0].title)
precondition(csv.deletingLastPathComponent().deletingLastPathComponent().standardizedFileURL.path
             == FileManager.default.temporaryDirectory.standardizedFileURL.path)
let content = try String(contentsOf: csv, encoding: .utf8)
precondition(content == """
Artist,Title
"Группа","Дождь"
"A, B","Say ""hi"" now"
"Группа","Дождь"
""")
let library = try SpotifyExport.parse(Data(#"{"tracks":[{"artist":"A","track":"B","uri":"secret"},{}]}"#.utf8))
precondition(library.count == 1 && library[0].count == 1 && library[0].skipped == 1)
for invalid in ["{", "{}", "[]", #"{"tracks":[null,{"artist":" ","track":"x"}]}"#,
                #"{"playlists":[{"name":"Empty","items":[{"episode":{}}]}]}"#] {
    precondition((try? SpotifyExport.parse(Data(invalid.utf8))) == nil)
}
do {
    _ = try SpotifyExport.parse(Data(repeating: 32, count: 25 * 1024 * 1024 + 1))
    preconditionFailure("Accepted an oversized export")
} catch SpotifyExport.Problem.tooLarge {}
''', encoding="utf-8")
            binary = pathlib.Path(directory) / "spotify"
            subprocess.run(
                ["swiftc", "-swift-version", "6", str(SOURCE), str(main), "-o", str(binary)],
                check=True,
            )
            subprocess.run([str(binary)], check=True)


if __name__ == "__main__":
    unittest.main()
