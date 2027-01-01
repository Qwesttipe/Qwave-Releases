"""Exercise the same Foundation-only discovery model used by Home on Swift 6."""
import pathlib
import re
import shutil
import subprocess
import tempfile
import unittest


ROOT = pathlib.Path(__file__).resolve().parents[1] / "LastWave"
BROWSE = ROOT / "Features/Browse"


class HomeDiscoveryTests(unittest.TestCase):
    def test_browse_labels_are_localizable(self):
        # Catch untranslated UI literals while leaving song titles and user input alone.
        calls = r'\b(?:Button|Menu|Label|Text|tile|accessibilityLabel|navigationTitle|WaveSectionTitle|ContentUnavailableView)'
        labels = re.compile(calls + r'\s*\(\s*"([^"]+)"')
        missing = []
        for path in BROWSE.glob("*.swift"):
            for label in labels.findall(path.read_text(encoding="utf-8")):
                if label != "Qwave":
                    missing.append((path.name, label))
        self.assertEqual(missing, [])

    def test_artist_cards_and_local_mixes(self):
        source = BROWSE / "HomeDiscovery.swift"
        self.assertTrue(source.is_file(), "Missing local Home discovery model")
        if not shutil.which("swiftc"):
            self.skipTest("Requires a Swift 6 toolchain")
        with tempfile.TemporaryDirectory() as directory:
            main = pathlib.Path(directory) / "main.swift"
            main.write_text(r'''
import Foundation

let a = ArtistRef(id: "a", name: "One")
let b = ArtistRef(id: "b", name: "Two")
let c = ArtistRef(id: "c", name: "One") // distinct catalogue ID
let unnamed = ArtistRef(name: "Local")
func song(_ id: String, _ artists: [ArtistRef]) -> Track {
    Track(id: id, title: id, artists: artists, artworkURL: URL(string: "demo://cover/\(id)"))
}
let solo = song("solo", [a])
let duet = song("duet", [a, b])
let guest = song("guest", [b])
let unrelated = song("other", [c])
var episode = song("podcast", [a])
episode.podcast = PodcastRef(title: "Talk")
let saved = ArtistSummary(id: "b", name: "Two", artworkURL: URL(string: "demo://artist/b"))
let local = HomeDiscovery(saved: [saved], liked: [solo, duet], recent: [episode, solo, unrelated],
                          playlists: [[guest, duet]])
precondition(local.artists.map(\.id) == ["b", "a", "c"])
precondition(local.artists[0].artworkURL == saved.artworkURL)
precondition(local.artists[1].artworkURL == solo.artworkURL)
precondition(local.mixes.count == 1)
precondition(local.mixes[0].name == "One")
precondition(local.mixes[0].tracks.map(\.id) == ["solo", "guest", "duet"])
let neighbors = HomeDiscovery(playlists: [[solo, unrelated, song("second", [a]), guest]])
precondition(neighbors.mixes.first?.tracks.map(\.id) == ["solo", "other", "second", "guest"])
let sparse = HomeDiscovery(liked: [solo, solo, episode], recent: [solo], playlists: [[unrelated]])
precondition(sparse.mixes.isEmpty)
let noPortrait = HomeDiscovery(saved: [ArtistSummary(id: "a", name: "One")], liked: [solo])
precondition(noPortrait.artists.first?.artworkURL == solo.artworkURL)
let albumsOnly = HomeDiscovery(albums: [AlbumSummary(id: "r", title: "Record", artists: [a])])
precondition(albumsOnly.artists.map(\.id) == ["a"] && albumsOnly.mixes.isEmpty)
let invalid = song("bad", [ArtistRef(id: " ", name: " ")])
precondition(HomeDiscovery(liked: [invalid, episode]).artists.isEmpty)
let byName = HomeDiscovery(recent: [song("l1", [unnamed]), song("l2", [unnamed]), song("l3", [unnamed])])
precondition(byName.artists.isEmpty && byName.mixes.count == 1)
let shelf = Shelf(id: "home", title: "", style: .cards,
                  items: [.artist(saved), .track(guest), .track(solo), .track(song("l4", [unnamed]))])
precondition(HomeDiscovery.catalogArtists(in: [shelf]).map(\.id) == ["b", "a"])
precondition(HomeDiscovery().mixes.isEmpty)

var songs: [Track] = []
for id in 0..<18 {
    let ref = ArtistRef(id: "\(id)", name: "Artist \(id)")
    for index in 0..<25 { songs.append(song("\(id)-\(index)", [ref])) }
}
let many = HomeDiscovery(playlists: [songs])
precondition(many.artists.count == 12 && many.mixes.count == 4)
precondition(many.mixes.allSatisfy { $0.tracks.count == 20 })
precondition(many.mixes == HomeDiscovery(playlists: [songs]).mixes)
''', encoding="utf-8")
            binary = pathlib.Path(directory) / "discovery"
            subprocess.run(
                ["swiftc", "-swift-version", "6", str(ROOT / "Contracts/Catalog.swift"),
                 str(source), str(main), "-o", str(binary)], check=True,
            )
            subprocess.run([str(binary)], check=True)


if __name__ == "__main__":
    unittest.main()
