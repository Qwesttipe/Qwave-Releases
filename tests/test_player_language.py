"""Audit user-facing SwiftUI labels on hosts without an iOS SDK."""
import re
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1] / "LastWave"
FOLDERS = ["DesignSystem"] + [
    f"Features/{feature}" for feature in ("Player", "Stats", "Podcasts", "Jam", "Recognition")
]

# Check static labels, including conditional titles, at their UI boundary.
# Skip symbol names, tags, storage keys, and media titles supplied by users.
LABEL = re.compile(
    r'\b(?:Text|Button|Menu|Label|Toggle|Picker|TextField|WaveSectionTitle|'
    r'accessibilityLabel|accessibilityHint|accessibilityValue|navigationTitle|'
    r'heading|message|graph|row|label)\(\s*'
    r'(?:[\w.]+(?: == \.\w+)? \? )?"([^"]+)"'
    r'|\b(?:title|hint|footer|label):\s*"([^"]+)"'
)


class PlayerLanguage(unittest.TestCase):
    def test_ui_labels_do_not_bypass_language_selection(self):
        for folder in FOLDERS:
            for path in (ROOT / folder).glob("*.swift"):
                if path.name == "Navigation.swift":
                    continue
                with self.subTest(view=path.name):
                    labels = [
                        direct or named for direct, named in LABEL.findall(path.read_text(encoding="utf-8"))
                    ]
                    self.assertEqual([
                        label for label in labels
                        if label != "Qwave"
                        and re.search(r"[a-zA-Zа-яА-Я]", re.sub(r"\\\([^)]*\)", "", label))
                    ], [])

    def test_explicit_duration_and_date_formats_follow_app_language(self):
        # A plain .formatted(...) uses the system locale even if the user
        # switched languages in the app. Clock digits alone have no words.
        for folder in FOLDERS:
            for path in (ROOT / folder).glob("*.swift"):
                if path.name == "Navigation.swift":
                    continue
                with self.subTest(view=path.name):
                    lines = path.read_text(encoding="utf-8").splitlines()
                    self.assertEqual([
                        line.strip() for line in lines
                        if re.search(r"\.formatted\((?:\.units|\.dateTime|Date\.FormatStyle|date:)", line)
                        and ".locale(" not in line
                    ], [])


if __name__ == "__main__":
    unittest.main()
