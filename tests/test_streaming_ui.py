"""Check SwiftUI action labels and route bindings without an iOS simulator."""
import re
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1] / "LastWave"
SCREENS = (
    "DesignSystem/TrackRow", "Features/Browse/HomeView", "Features/Browse/ArtistView",
    "Features/Browse/CoverPage", "Features/Browse/SongCollectionView",
    "Features/Library/LibraryView", "Features/Library/LikedSongsView",
    "Features/Library/UserPlaylistView",
)


def source(screen):
    return (ROOT / f"{screen}.swift").read_text(encoding="utf-8")


class StreamingUI(unittest.TestCase):
    def test_no_download_actions_or_badges(self):
        for screen in SCREENS:
            with self.subTest(screen=screen):
                labels = re.findall(
                    r'\b(?:Button|Menu|Label|Text|tile|accessibilityLabel)\s*\(\s*(?:L\()?"([^"]+)"',
                    source(screen),
                )
                self.assertEqual([label for label in labels if re.search(
                    r"download|скача|загрузки", label, re.IGNORECASE
                )], [])

    def test_no_diagnostic_ui(self):
        for path in ROOT.rglob("*.swift"):
            with self.subTest(path=path):
                self.assertNotRegex(path.read_text(encoding="utf-8"), r"QwaveCheckView|qwaveCheck|Проверка в фоне")


if __name__ == "__main__":
    unittest.main()
