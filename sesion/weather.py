"""Clima local opcional con Open-Meteo, caché de 30 min y sin servicio residente.

No usa IP ni GPS: la localidad se elige manualmente. Si la red falla conserva
la última lectura marcada como antigua; desactivado no realiza peticiones.
"""
import argparse
import json
import os
import re
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

VERSION = 1
TTL_SECONDS = 30 * 60
MAX_RESPONSE = 512 * 1024
FORECAST_URL = "https://api.open-meteo.com/v1/forecast"
GEOCODE_URL = "https://geocoding-api.open-meteo.com/v1/search"
USER_AGENT = "MNTG/0.1 (local shell weather)"


def config_home(env=None):
    env = os.environ if env is None else env
    return Path(env.get("XDG_CONFIG_HOME") or (Path(env.get("HOME") or Path.home()) / ".config"))


def cache_home(env=None):
    env = os.environ if env is None else env
    return Path(env.get("XDG_CACHE_HOME") or (Path(env.get("HOME") or Path.home()) / ".cache"))


def settings_path(env=None):
    env = os.environ if env is None else env
    if env.get("MNTG_WEATHER_PREFS"):
        return Path(env["MNTG_WEATHER_PREFS"])
    return config_home(env) / "mntg" / "weather.json"


def cache_path(env=None):
    return cache_home(env) / "mntg" / "weather.json"


def validate_location(location):
    if not isinstance(location, dict):
        raise ValueError("Localidad inválida")
    name = location.get("name")
    latitude, longitude = location.get("latitude"), location.get("longitude")
    timezone = location.get("timezone", "auto")
    if not isinstance(name, str) or not name.strip() or len(name) > 96 or not name.isprintable():
        raise ValueError("Nombre de localidad inválido")
    if isinstance(latitude, bool) or not isinstance(latitude, (int, float)) or not -90 <= latitude <= 90:
        raise ValueError("Latitud inválida")
    if isinstance(longitude, bool) or not isinstance(longitude, (int, float)) or not -180 <= longitude <= 180:
        raise ValueError("Longitud inválida")
    if not isinstance(timezone, str) or (timezone != "auto" and
                                        not re.fullmatch(r"[A-Za-z0-9_+./-]{1,64}", timezone)):
        raise ValueError("Zona horaria inválida")
    return {"name": name.strip(), "latitude": round(float(latitude), 4),
            "longitude": round(float(longitude), 4), "timezone": timezone}


def validate_settings(data):
    if not isinstance(data, dict) or data.get("version") != VERSION:
        raise ValueError("Preferencias de clima inválidas")
    enabled = data.get("enabled", False)
    if type(enabled) is not bool:
        raise ValueError("Estado de clima inválido")
    location = data.get("location")
    if location is not None:
        location = validate_location(location)
    return {"version": VERSION, "enabled": enabled, "location": location}


def load_settings(env=None):
    path = settings_path(env)
    try:
        return validate_settings(json.loads(path.read_text(encoding="utf-8")))
    except FileNotFoundError:
        return {"version": VERSION, "enabled": False, "location": None}
    except (OSError, ValueError) as error:
        raise ValueError(f"Preferencias de clima inválidas: {error}") from error


def _write(path, text, mode=0o600):
    path = Path(path)
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    fd, name = tempfile.mkstemp(prefix=f".{path.name}.", dir=path.parent)
    temporary = Path(name)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as output:
            os.fchmod(output.fileno(), mode)
            output.write(text)
        temporary.replace(path)
    except BaseException:
        temporary.unlink(missing_ok=True)
        raise


def save_settings(settings, env=None):
    clean = validate_settings(settings)
    _write(settings_path(env), json.dumps(clean, ensure_ascii=False, indent=2, sort_keys=True) + "\n")
    return clean


def load_cache(env=None, location=None):
    path = cache_path(env)
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return None
    if not isinstance(data, dict) or data.get("version") != VERSION:
        return None
    try:
        cached_location = validate_location(data.get("location"))
    except ValueError:
        return None
    if location is not None and cached_location != location:
        return None
    if not isinstance(data.get("fetched_at"), (int, float)) or not isinstance(data.get("reading"), dict):
        return None
    return {"version": VERSION, "location": cached_location,
            "fetched_at": data["fetched_at"], "reading": data["reading"]}


def _download(url):
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT, "Accept": "application/json"})
    with urllib.request.urlopen(request, timeout=6) as response:
        if response.status != 200:
            raise OSError(f"HTTP {response.status}")
        payload = response.read(MAX_RESPONSE + 1)
    if len(payload) > MAX_RESPONSE:
        raise ValueError("Respuesta demasiado grande")
    return json.loads(payload.decode("utf-8"))


def _number(value):
    return value if type(value) in (int, float) else None


def _numbers(values, limit):
    if not isinstance(values, list):
        return []
    return [round(value, 2) if type(value) in (int, float) else None for value in values[:limit]]


def _normalize_forecast(data):
    if not isinstance(data, dict):
        raise ValueError("Respuesta de clima inválida")
    current = data.get("current")
    hourly = data.get("hourly")
    daily = data.get("daily")
    if not isinstance(current, dict) or not isinstance(hourly, dict) or not isinstance(daily, dict):
        raise ValueError("Respuesta de clima incompleta")
    # Las horas llegan desde medianoche en la zona de la localidad.
    times = hourly.get("time") or []
    current_hour = str(current.get("time") or "")[:13]
    start = next((i for i, t in enumerate(times) if str(t)[:13] == current_hour), 0)

    def hours(key):
        series = hourly.get(key)
        return series[start:start + 24] if isinstance(series, list) else []

    return {
        "current": {
            "time": current.get("time"), "temperature": _number(current.get("temperature_2m")),
            "apparent": _number(current.get("apparent_temperature")),
            "humidity": _number(current.get("relative_humidity_2m")),
            "code": _number(current.get("weather_code")),
            "wind": _number(current.get("wind_speed_10m")),
        },
        "hourly": {
            "time": hours("time"),
            "temperature": _numbers(hours("temperature_2m"), 24),
            "code": hours("weather_code"),
            "precipitation": hours("precipitation_probability"),
        },
        "daily": {
            "time": daily.get("time", [])[:7],
            "code": daily.get("weather_code", [])[:7],
            "maximum": _numbers(daily.get("temperature_2m_max"), 7),
            "minimum": _numbers(daily.get("temperature_2m_min"), 7),
        },
    }


def fetch_forecast(location, fetcher=_download):
    query = {
        "latitude": location["latitude"], "longitude": location["longitude"],
        "current": "temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,wind_speed_10m",
        "hourly": "temperature_2m,weather_code,precipitation_probability",
        "daily": "weather_code,temperature_2m_max,temperature_2m_min",
        "timezone": location["timezone"], "forecast_days": 7,
    }
    url = FORECAST_URL + "?" + urllib.parse.urlencode(query)
    return _normalize_forecast(fetcher(url))


def search_locations(name, fetcher=_download):
    if not isinstance(name, str) or not name.strip() or len(name) > 96:
        raise ValueError("Consulta de localidad inválida")
    url = GEOCODE_URL + "?" + urllib.parse.urlencode(
        {"name": name.strip(), "count": 5, "language": "es", "format": "json"})
    data = fetcher(url)
    if not isinstance(data, dict):
        raise ValueError("Respuesta de geocodificación inválida")
    results = []
    for item in data.get("results") or []:
        if not isinstance(item, dict):
            continue
        try:
            location = validate_location({
                "name": item.get("name"), "latitude": item.get("latitude"),
                "longitude": item.get("longitude"), "timezone": item.get("timezone") or "auto"})
        except ValueError:
            continue
        label = " · ".join(part for part in (item.get("admin1"), item.get("country")) if part)
        results.append({**location, "region": label})
    return results


def _view(settings, cache, now, stale, error=None):
    return {
        "enabled": settings["enabled"],
        "configured": settings["location"] is not None,
        "location": settings["location"],
        "reading": cache["reading"] if cache else None,
        "fetched_at": cache["fetched_at"] if cache else None,
        "stale": bool(stale),
        "error": error,
    }


def status(env=None, *, now=None, fetcher=_download):
    env = os.environ if env is None else env
    clock = time.time() if now is None else now
    settings = load_settings(env)
    cache = load_cache(env, settings["location"]) if settings["enabled"] else None
    stale = bool(cache and clock - cache["fetched_at"] >= TTL_SECONDS)
    return _view(settings, cache, clock, stale)


def get_weather(env=None, *, now=None, fetcher=_download):
    env = os.environ if env is None else env
    clock = time.time() if now is None else now
    settings = load_settings(env)
    if not settings["enabled"] or settings["location"] is None:
        cache = load_cache(env, settings["location"]) if settings["enabled"] else None
        return _view(settings, cache, clock, False)
    location = settings["location"]
    cache = load_cache(env, location)
    if cache and clock - cache["fetched_at"] < TTL_SECONDS:
        return _view(settings, cache, clock, False)
    try:
        reading = fetch_forecast(location, fetcher)
    except (OSError, ValueError, urllib.error.URLError) as error:
        if cache:
            return _view(settings, cache, clock, True, str(error))
        return _view(settings, None, clock, False, str(error))
    current_settings = load_settings(env)
    if not current_settings["enabled"] or current_settings["location"] != location:
        return replay_status(env, clock=clock)
    entry = {"version": VERSION, "location": location, "fetched_at": clock, "reading": reading}
    _write(cache_path(env), json.dumps(entry, ensure_ascii=False, indent=2, sort_keys=True) + "\n")
    return _view(current_settings, entry, clock, False)


def replay_status(env, *, clock):
    settings = load_settings(env)
    cache = load_cache(env, settings["location"]) if settings["enabled"] else None
    stale = bool(cache and clock - cache["fetched_at"] >= TTL_SECONDS)
    return _view(settings, cache, clock, stale)


def handle(request, env=None, *, now=None, fetcher=_download):
    env = os.environ if env is None else env
    action = request.get("action")
    if action == "status":
        return status(env, now=now, fetcher=fetcher)
    if action == "get":
        return get_weather(env, now=now, fetcher=fetcher)
    if action == "search":
        return {"results": search_locations(request.get("query"), fetcher)}
    if action == "set":
        settings = load_settings(env)
        previous = settings["location"]
        enabled = request.get("enabled", settings["enabled"])
        if type(enabled) is not bool:
            raise ValueError("Estado de clima inválido")
        location = request.get("location")
        if location is not None:
            location = validate_location(location)
        elif "location" in request:
            location = None
        else:
            location = settings["location"]
        if enabled and location is None:
            raise ValueError("Falta la localidad")
        saved = save_settings({"version": VERSION, "enabled": enabled, "location": location}, env)
        if previous != location:
            try:
                cache_path(env).unlink(missing_ok=True)
            except OSError:
                pass
        return status(env, now=now, fetcher=fetcher) if saved else status(env)
    if action == "clear":
        cache_path(env).unlink(missing_ok=True)
        return status(env, now=now, fetcher=fetcher)
    raise ValueError("Operación de clima inválida")


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="action", required=True)
    sub.add_parser("status")
    sub.add_parser("get")
    args = parser.parse_args(argv)
    try:
        data = handle({"action": args.action})
        print(json.dumps(data, ensure_ascii=False))
        return 0
    except (OSError, ValueError) as error:
        print(f"Clima: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
