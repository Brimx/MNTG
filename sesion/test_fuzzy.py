import unittest

import fuzzy


class FuzzyTest(unittest.TestCase):
    def test_accents_case_and_positions(self):
        results = fuzzy.search(["Navegador web", "Música", "Correo"], "musica",
                               lambda item: item)
        self.assertEqual([entry["item"] for entry in results], ["Música"])
        self.assertEqual(results[0]["positions"], [0, 1, 2, 3, 4, 5])
        results = fuzzy.search(["Firefox", "Zen Browser", "Thunar"], "ffx", lambda item: item)
        self.assertEqual(results[0]["item"], "Firefox")
        self.assertEqual(results[0]["positions"], [0, 4, 6])
        self.assertTrue(all(0 <= pos < len(entry["item"]) for entry in results
                            for pos in entry["positions"]))

    def test_ranking_and_tiebreakers(self):
        items = ["x youtube", "YouTube", "yt", "my tube"]
        results = fuzzy.search(items, "yt", lambda item: item)
        self.assertEqual(results[0]["item"], "yt")
        self.assertEqual(results[1]["item"], "YouTube")
        names = [entry["item"] for entry in results]
        self.assertLess(names.index("YouTube"), names.index("my tube"))
        self.assertEqual(fuzzy.search(["uno", "dos"], "zz", lambda item: item), [])
        self.assertEqual([entry["item"] for entry in fuzzy.search(["uno", "dos"], "", lambda item: item)],
                         ["uno", "dos"])

    def test_multiple_terms_and_limit(self):
        items = ["melomaniac reproductor", "reproductor de video", "melomaniac"]
        results = fuzzy.search(items, "melo repro", lambda item: item)
        self.assertEqual([entry["item"] for entry in results], ["melomaniac reproductor"])
        results = fuzzy.search(items, "repro", lambda item: item, limit=1)
        self.assertEqual(len(results), 1)
        self.assertEqual(results[0]["item"], "reproductor de video")

    def test_five_thousand_items(self):
        items = [{"id": index, "text": f"elemento sintético {index} texto de prueba"}
                 for index in range(5000)]
        results = fuzzy.search(items, "elem 4999", lambda item: item["text"], limit=10)
        self.assertLessEqual(len(results), 10)
        self.assertTrue(any(entry["item"]["id"] == 4999 for entry in results))


if __name__ == "__main__":
    unittest.main()
