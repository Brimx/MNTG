import json
import stat
from pathlib import Path
import tempfile
import unittest

import pickers
import weather


FORECAST = {
    "current": {"time": "2026-12-21T00:00", "temperature_2m": 24.5, "apparent_temperature": 26.0,
                "relative_humidity_2m": 70, "weather_code": 1, "wind_speed_10m": 8.2},
    "hourly": {"time": ["h1", "h2"], "temperature_2m": [24.0, 23.5], "weather_code": [1, 2],
               "precipitation_probability": [10, 20]},
    "daily": {"time": ["d1"], "weather_code": [1], "temperature_2m_max": [31.0], "temperature_2m_min": [22.0]},
}
LOCATION = {"name": "Valledupar", "latitude": 10.4631, "longitude": -73.2532, "timezone": "America/Bogota"}


class WeatherTest(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.env = {"HOME": str(self.root), "XDG_CONFIG_HOME": str(self.root / "config"),
                    "XDG_CACHE_HOME": str(self.root / "cache")}
        self.urls = []

    def fetcher(self, payload=None, fail=None):
        def fetch(url):
            self.urls.append(url)
            if fail:
                raise fail
            return payload
        return fetch

    def test_disabled_and_unconfigured_never_touch_network(self):
        result = weather.handle({"action": "get"}, self.env, now=1000, fetcher=self.fetcher(FORECAST))
        self.assertFalse(result["enabled"])
        self.assertIsNone(result["reading"])
        self.assertEqual(self.urls, [])
        with self.assertRaisesRegex(ValueError, "localidad"):
            weather.handle({"action": "set", "enabled": True}, self.env)
        self.assertNotIn("action", {})

    def test_configure_fetch_cache_and_stale_fallback(self):
        result = weather.handle({"action": "set", "enabled": True, "location": LOCATION}, self.env)
        self.assertTrue(result["enabled"] and result["configured"])
        self.assertEqual(self.urls, [])
        fetched = weather.handle({"action": "get"}, self.env, now=1000, fetcher=self.fetcher(FORECAST))
        self.assertEqual(len(self.urls), 1)
        self.assertFalse(fetched["stale"])
        self.assertEqual(fetched["reading"]["current"]["temperature"], 24.5)
        self.assertEqual(fetched["reading"]["daily"]["maximum"], [31.0])
        self.assertIn("latitude=10.4631", self.urls[0])
        self.assertIn("timezone=America%2FBogota", self.urls[0])
        cached = weather.handle({"action": "get"}, self.env, now=1100, fetcher=self.fetcher(fail=OSError("red")))
        self.assertEqual(len(self.urls), 1)
        self.assertFalse(cached["stale"])
        self.assertEqual(cached["fetched_at"], 1000)
        stale = weather.handle({"action": "get"}, self.env, now=3000, fetcher=self.fetcher(fail=OSError("red")))
        self.assertTrue(stale["stale"])
        self.assertEqual(stale["reading"]["current"]["temperature"], 24.5)
        self.assertIn("red", stale["error"])
        path = weather.cache_path(self.env)
        self.assertEqual(stat.S_IMODE(path.stat().st_mode), 0o600)
        cleared = weather.handle({"action": "clear"}, self.env, now=3000, fetcher=self.fetcher(FORECAST))
        self.assertIsNone(cleared["reading"])

    def test_location_change_during_request_discards_response(self):
        weather.handle({"action": "set", "enabled": True, "location": LOCATION}, self.env)
        other = {"name": "Bogotá", "latitude": 4.711, "longitude": -74.0721, "timezone": "America/Bogota"}

        def fetch(url):
            weather.handle({"action": "set", "location": other}, self.env)
            return FORECAST
        result = weather.handle({"action": "get"}, self.env, now=1000, fetcher=fetch)
        self.assertEqual(result["location"]["name"], "Bogotá")
        self.assertIsNone(result["reading"])
        self.assertIsNone(weather.load_cache(self.env, other))

    def test_next_hours_continue_into_tomorrow(self):
        times = [f"2026-12-{21+i//24}T{i%24:02d}:00" for i in range(48)]
        payload = dict(FORECAST, current={"time": "2026-12-21T23:45"},
                       hourly={"time": times, "temperature_2m": list(range(48)),
                               "precipitation_probability": list(range(48))})
        hourly = weather.fetch_forecast(LOCATION, self.fetcher(payload))["hourly"]
        self.assertEqual(hourly["time"], times[23:47])
        self.assertEqual(hourly["precipitation"][0], 23)
        self.assertEqual(hourly["temperature"][-1], 46)
        self.assertEqual(hourly["code"], [])

    def test_location_survives_private_runtime(self):
        env = dict(self.env, MNTG_WEATHER_PREFS=str(self.root / "persist/weather.json"))
        weather.handle({"action":"set", "enabled":True, "location":LOCATION}, env)
        new = dict(env, XDG_CONFIG_HOME=str(self.root / "other"), XDG_CACHE_HOME=str(self.root / "cache2"))
        self.assertEqual(weather.status(new)["location"], LOCATION)
        self.assertIsNone(weather.status(new)["reading"])
        self.assertFalse(weather.status(self.env)["enabled"])

    def test_search_and_validation(self):
        payload = {"results": [
            {"name": "Valledupar", "latitude": 10.4631, "longitude": -73.2532, "timezone": "America/Bogota",
             "admin1": "Cesar", "country": "Colombia"},
            {"name": "Malo", "latitude": 999, "longitude": 0}]}
        results = weather.handle({"action": "search", "query": "Valledupar"},
                                 self.env, fetcher=self.fetcher(payload))
        self.assertEqual(len(results["results"]), 1)
        self.assertEqual(results["results"][0]["region"], "Cesar · Colombia")
        self.assertIn("name=Valledupar", self.urls[0])
        for location in ({"name": "", "latitude": 0, "longitude": 0},
                         {"name": "X", "latitude": 91, "longitude": 0},
                         {"name": "X", "latitude": 0, "longitude": 181},
                         {"name": "X", "latitude": 0, "longitude": 0, "timezone": "bad timezone"}):
            with self.assertRaises(ValueError, msg=location):
                weather.handle({"action": "set", "location": location}, self.env)
        with self.assertRaises(ValueError):
            weather.handle({"action": "search", "query": ""}, self.env)
        with self.assertRaises(ValueError):
            weather.handle({"action": "other"}, self.env)
        self.assertFalse(weather.settings_path(self.env).exists())

    def test_normalization_rejects_incomplete_response_and_pickers_route(self):
        with self.assertRaises(ValueError):
            weather.fetch_forecast(LOCATION, fetcher=self.fetcher({"current": {}}))
        response = pickers.respond(json.dumps({"kind": "weather", "action": "status"}), env=self.env)
        self.assertTrue(response["ok"])
        self.assertFalse(response["data"]["enabled"])


if __name__ == "__main__":
    unittest.main()
