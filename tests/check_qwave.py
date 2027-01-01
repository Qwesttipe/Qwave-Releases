"""Local build-contract checks. Run with Python 3 and PyYAML."""
import unittest
from pathlib import Path
import yaml

root = Path(__file__).resolve().parents[1]
app = root / 'LastWave'
project = yaml.safe_load((root / "project.yml").read_text(encoding="utf-8"))

def source(name):
    return (app / name).read_text(encoding="utf-8")

class Qwave(unittest.TestCase):
    def test_identity(self):
        self.assertEqual(project["name"], "Qwave")
        self.assertEqual(list(project["targets"]), ["Qwave"])
        self.assertEqual(list(project["schemes"]), ["Qwave"])
        target = project["targets"]["Qwave"]
        self.assertEqual(target["settings"]["base"]["PRODUCT_BUNDLE_IDENTIFIER"], "io.github.qwesttipe.qwave")
        self.assertEqual(target["info"]["properties"]["CFBundleDisplayName"], "Qwave")
        self.assertNotIn("entitlements", target)
        self.assertNotIn("dependencies", target)
        self.assertEqual(project["settings"]["base"]["MARKETING_VERSION"], "0.2.31")
        self.assertEqual(project["settings"]["base"]["CURRENT_PROJECT_VERSION"], "6")
        self.assertEqual(project["options"]["deploymentTarget"]["iOS"], "17.0")

    def test_player(self):
        properties = next(iter(project["targets"].values()))["info"]["properties"]
        self.assertEqual(properties["UIBackgroundModes"], ["audio"])
        controls = source("Audio/SystemControls.swift")
        for piece in ("AVAudioSession.sharedInstance()", "setCategory(.playback", "MPNowPlayingInfoCenter.default()", "MPRemoteCommandCenter.shared()", "pauseCommand", "playCommand", "nextTrackCommand"):
            self.assertTrue(piece in controls, piece)
        self.assertIn("SystemControls", source("Audio/PlayerEngine.swift"))
        self.assertNotIn("NSSupportsLiveActivities", properties)
        self.assertFalse("NowPlayingBridge(" in source("App/AppServices.swift"))
        self.assertNotIn("WidgetPreviewScreen", source("Features/Root/RootView.swift"))
        self.assertFalse((app / "LiveActivity/WidgetPreviewScreen.swift").exists())

    def test_music(self):
        services = source("App/AppServices.swift")
        self.assertTrue("let catalog = YouTubeCatalog(" in services)
        self.assertEqual(services.count("resolver: youTube,"), 2)
        for word in ("FallbackStreamResolver", "AddonStore", "AddonStreamResolver", "AddonManaging"):
            self.assertFalse(word in services, word)
        self.assertFalse(".addons" in source("DesignSystem/Navigation.swift"))
        settings = source("Features/Settings/SettingsView.swift")
        for word in ("AppIconPicker()", "settings.liveActivities", "showsCanvas", ".addons", "Lossless"):
            self.assertFalse(word in settings, word)
        self.assertFalse('flag("showsCanvas", true)' in source("Contracts/AppSettings.swift"))

    def test_matching_without_addons(self):
        matcher = app / "Services/Import/SongMatcher.swift"
        self.assertTrue(matcher.is_file(), "SongFinder needs the shared matcher")
        for symbol in ("struct SongIdentity", "enum SongMatcher"):
            self.assertIn(symbol, matcher.read_text(encoding="utf-8"))
        self.assertFalse((app / "Services/Addons").exists())
        self.assertNotIn("AddonTrack", matcher.read_text(encoding="utf-8"))

    def test_release_routes(self):
        self.assertNotIn("qwaveCheck", source("DesignSystem/Navigation.swift"))
        self.assertFalse((app / "Features/Settings/QwaveCheckView.swift").exists())
        self.assertIn("HomeRecommendations(", source("Features/Browse/HomeView.swift"))
        self.assertIn("Route.artist(artist)", source("Features/Browse/HomeRecommendations.swift"))
        self.assertIn("QwaveInterfaceLanguage", source("Features/Settings/SettingsView.swift"))

    def test_public_project_link(self):
        import re
        page = source("Features/Settings/SettingsView.swift")
        project = re.search(r'let project = URL\(string: "([^"]+)"', page).group(1)
        self.assertEqual(project, "https://github.com/Qwesttipe/Qwave-Releases")

    def test_credits(self):
        self.assertIn("GNU GENERAL PUBLIC LICENSE", (root / "LICENSE").read_text(encoding="utf-8"))
        self.assertIn("LastWave-Native", (root / "UPSTREAM_NOTICES.md").read_text(encoding="utf-8"))

if __name__ == "__main__":
    unittest.main(verbosity=2)
