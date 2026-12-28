import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
from rice import me


def write(text):
    handle = tempfile.NamedTemporaryFile("w", suffix=".toml", delete=False)
    handle.write(text)
    handle.close()
    return handle.name


class LoadTest(unittest.TestCase):
    def test_missing_file_gives_defaults_and_says_so(self):
        profile, problems = me.load("/nonexistent/me.toml")
        self.assertEqual(profile, {"football": {"clubs": [], "leagues": [], "colors": {}}, "chess": {"players": []}})
        self.assertIn("does not exist", problems[0])

    def test_broken_toml_gives_defaults(self):
        profile, problems = me.load(write('[football]\nclubs = ["Barcelona"\n'))
        self.assertEqual(profile["football"]["clubs"], [])
        self.assertIn("cannot be read", problems[0])

    def test_values_are_read_and_missing_keys_filled(self):
        profile, problems = me.load(write('[football]\nclubs = ["Barcelona", "Chelsea"]\n'))
        self.assertEqual(problems, [])
        self.assertEqual(profile["football"]["clubs"], ["Barcelona", "Chelsea"])
        self.assertEqual((profile["football"]["leagues"], profile["chess"]["players"]), ([], []))

    def test_wrong_types_fall_back_and_are_reported(self):
        profile, problems = me.load(write('[football]\nclubs = "Barcelona"\n[chess]\nplayers = 3\n'))
        self.assertEqual((profile["football"]["clubs"], profile["chess"]["players"]), ([], []))
        self.assertEqual(len(problems), 2)

    def test_unknown_keys_and_club_colors_are_kept(self):
        profile, problems = me.load(write('[weather]\ncity = "Pune"\n[football.colors]\nArsenal = ["ef0107", "ffffff"]\n'))
        self.assertEqual(problems, [])
        self.assertEqual((profile["weather"], profile["football"]["colors"]), ({"city": "Pune"}, {"Arsenal": ["ef0107", "ffffff"]}))


if __name__ == "__main__":
    unittest.main()
