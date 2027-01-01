"""Import only Spotify subscriptions and require an unambiguous channel choice."""
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1] / 'LastWave'


class ArtistImportTests(unittest.TestCase):
    def test_artists_can_be_imported_even_with_an_empty_library(self):
        src = (ROOT / 'Features/Library/SavedArtistsView.swift').read_text(encoding="utf-8")
        self.assertIn('ArtistImportView()', src)
        self.assertIn('Импорт из Spotify',src)
        importer = (ROOT / 'Features/Library/ArtistImportView.swift').read_text(encoding='utf-8')
        self.assertIn('.fileImporter(', importer)
        self.assertIn('scope: .artists', importer)
        self.assertNotIn('.setSaved(.artist(artist), false)', importer)

    @unittest.skipUnless(shutil.which("swiftc"), 'Requires Swift 6')
    def test_artist_import(self):
        with tempfile.TemporaryDirectory() as d:
            main = Path(d)/'main.swift'
            main.write_text(CASES,encoding='utf-8')
            files = ['Contracts/Catalog', 'Services/Storage/TextPattern', 'Services/Import/SongMatcher',
                     'Features/Accounts/SpotifyExport','Services/Import/ArtistImport']
            out = Path(d)/'artist_test'
            subprocess.run(['swiftc','-swift-version','6',*[str(ROOT/(f+'.swift')) for f in files],
                            str(main),'-o',str(out)],check=True)
            subprocess.run([str(out)],check=True,timeout=25)


CASES = r'''
import Foundation
func L(_ en: String, _ ru: String) -> String { en }
let fixture = #"{"artists":[{"name":"  Sun   Ray  "},{"artist":"SUn Ray"},"Луна",{"name":"  "},null,{"name":42}],"tracks":[{"artist":"Never Follow"}]}"#
let data = Data([0xef,0xbb,0xbf])+Data(fixture.utf8)
let parsed = try ArtistImport.parse(data)
precondition(parsed == ["Sun Ray","Луна"])
let url = URL(fileURLWithPath:CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("sample.json")
try data.write(to:url)
let read = try ArtistImport.read(url)
precondition(read == parsed)
for source in ["{}", "[]", #"{"artists":[]}"#, #"{"tracks":[{"artist":"Band"}]}"#, #"{"artists":[{"name":"\u0000"}]}"#] {
    precondition((try? ArtistImport.parse(Data(source.utf8))) == nil)
}
let good = ArtistSummary(id:"1",name:"Лум")
let similar = ArtistSummary(id:"2",name:"Лумм")
let sameName = ArtistSummary(id:"3",name:"Лум")
let bad = ArtistSummary(id:"",name:"Лум")
let hit = ArtistImport.Match(name:"LUM",page:SearchResults(topResult:.artist(good),artists:[bad,similar,good]))
precondition(hit.options.map(\.id) == ["1","2"])
precondition(hit.choice == good)
let blank = ArtistImport.Match(name:"LUM", page:SearchResults(artists:[similar]))
precondition(blank.choice == nil)
var ambiguous = ArtistImport.Match(name:"Лум", page:SearchResults(artists:[good, sameName]))
precondition(ambiguous.choice == nil && ambiguous.options.count == 2)
ambiguous.selectedID = "3"
precondition(ambiguous.choice == sameName)
for (target,wrong) in [("+44","44"),("P!nk","Pnk"),("Back Beat","Backbeat")] {
    let candidate = ArtistSummary(id:"wrong", name:wrong)
    precondition(ArtistImport.Match(name:target,page:SearchResults(artists:[candidate])).choice == nil, target)
}
let picks = [hit,hit,blank,ambiguous]
precondition(ArtistImport.additions(picks, saved:[good]) == [sameName])
precondition(ArtistImport.additions(picks, saved:[]) == [good, sameName])
precondition(ArtistImport.additions(picks, saved:[good, sameName]).isEmpty)
'''
