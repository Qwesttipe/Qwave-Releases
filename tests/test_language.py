import shutil, subprocess, tempfile, unittest
from pathlib import Path

app = Path(__file__).resolve().parents[1] / "LastWave"
language = app / "App/QwaveLanguage.swift"

class Localization(unittest.TestCase):
    def test_release(self):
        for code in ("en", "ru"):
            self.assertTrue((app / f"Resources/{code}.lproj/InfoPlist.strings").is_file())
        self.assertIn(".id(interfaceLanguage)", (app / "App/LastWaveApp.swift").read_text(encoding="utf-8"))
        self.assertIn("QwaveLanguage.current", (app / "Services/YouTube/InnerTube.swift").read_text(encoding="utf-8"))
        self.assertTrue(language.is_file())

    def test_spotify_titles(self):
        swift = (app / "Services/Import/PlaylistImporter.swift").read_text(encoding="utf-8")
        self.assertIn("case .spotifyCSV(let url, let title):", swift)
        self.assertIn("list.title = title", swift)

    @unittest.skipUnless(shutil.which("swiftc"), "Requires Swift")
    def test_switch_and_plural(self):
        with tempfile.TemporaryDirectory() as d:
            main = Path(d) / "main.swift"
            main.write_text('''import Foundation
let key = "QwaveInterfaceLanguage"
let defaults = UserDefaults.standard
defaults.set("ru", forKey: key)
precondition(L("Hello", "Привет") == "Привет")
precondition(localizedCollectionTitle("My Mix 4") == "Мой микс 4")
precondition(localizedCollectionTitle("TV Girl Mix") == "TV Girl: микс")
precondition(localizedCollectionTitle("BONES") == "BONES")
precondition(localizedCollectionTitle("TV Girl RADIO") == "TV Girl: радио")
precondition([0,1,2,5,11,12,14,21,24,112].map { LCount($0, "а","б","в") }.joined() == "вабввввабв")
defaults.set("en", forKey: key)
precondition(L("Hello", "Привет") == "Hello")
precondition(localizedCollectionTitle("Мой микс 4") == "My Mix 4")
precondition(localizedCollectionTitle("BONES: микс") == "BONES Mix")
precondition(localizedCollectionTitle("Quick picks") == "Quick picks")
precondition(localizedCollectionTitle("Микс дня 3") == "Daily Mix 3")
defaults.removeObject(forKey: key)
''', encoding="utf-8")
            exe = Path(d) / "language-test"
            subprocess.run(["swiftc", "-swift-version", "6", str(language), str(main), "-o", str(exe)], check=True)
            subprocess.run([str(exe)], check=True)
