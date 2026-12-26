//! Curl falso en un directorio temporal: sin red. Las letras son inventadas.

use super::*;

const SYNCED: &str = r#"{"duration":200,"syncedLyrics":"[00:01.00]uno\n[00:02.50]dos","plainLyrics":"uno\ndos","instrumental":false}"#;
const PLAIN: &str = r#"{"duration":200,"syncedLyrics":null,"plainLyrics":"llana uno\nllana dos","instrumental":false}"#;
const INSTRUMENTAL: &str = r#"{"duration":200,"syncedLyrics":null,"plainLyrics":null,"instrumental":true}"#;
const SONGS: &str = r#"{"code":200,"result":{"songs":[
 {"id":1,"name":"Cancion (cover)","duration":200000,"artists":[{"name":"Banda"}]},
 {"id":2,"name":"Canción","duration":300000,"artists":[{"name":"Banda"}]},
 {"id":3,"name":"Canción","duration":200000,"artists":[{"name":"Otra persona"}]},
 {"id":4,"name":"Canción","duration":201000,"artists":[{"name":"Banda"}]}]}}"#;
const NETEASE: &str =
    r#"{"code":200,"lrc":{"lyric":"[00:00.00] 作词 : Alguien\n[00:00.00-1] Composer: Alguien\n[00:03.00]tres\n[00:04:10]cuatro"}}"#;

const FAKE: &str = r#"#!/bin/sh
for a; do url=$a; done
case $url in
  https://lrclib.net/api/get) n=get ;;
  https://lrclib.net/api/search) n=search ;;
  https://music.163.com/api/search/get) n=nsearch ;;
  *) n=nlyric ;;
esac
echo "$n" >> "$T/calls"
printf '%s\0' "$@" >> "$T/args"
[ -f "$T/sleep.$n" ] && exec sleep 30
cat "$T/body.$n" 2>/dev/null
printf '\n%s' "$(cat "$T/code.$n" 2>/dev/null || echo 404)"
"#;

struct Fixture(PathBuf);

impl Fixture {
    fn new() -> Self {
        let out = std::process::Command::new("mktemp").arg("-d").output().unwrap();
        let fixture = Self(String::from_utf8(out.stdout).unwrap().trim().into());
        // Lo escribe un proceso aparte para no heredar el descriptor en otro fork (ETXTBSY).
        let written = std::process::Command::new("sh")
            .args(["-c", "printf %s \"$1\" > \"$0\" && chmod 700 \"$0\""])
            .arg(fixture.0.join("curl"))
            .arg(FAKE)
            .status()
            .unwrap();
        assert!(written.success());
        fixture
    }

    fn env(&self) -> Env {
        let dir = self.0.to_str().unwrap();
        [("T", dir), ("HOME", dir), ("MNTG_TEST", "1"), ("MNTG_TEST_BIN", dir), ("PATH", "/usr/bin:/bin")]
            .into_iter()
            .map(|(k, v)| (k.to_string(), v.to_string()))
            .collect()
    }

    fn set(&self, name: &str, body: &str) {
        std::fs::write(self.0.join(name), body).unwrap();
    }

    fn ok(&self, name: &str, body: &str) {
        self.set(&format!("body.{name}"), body);
        self.set(&format!("code.{name}"), "200");
    }

    fn calls(&self) -> Vec<String> {
        let calls = std::fs::read_to_string(self.0.join("calls")).unwrap_or_default();
        let _ = std::fs::remove_file(self.0.join("calls"));
        calls.lines().map(str::to_string).collect()
    }

    fn entries(&self) -> Vec<PathBuf> {
        let listing = std::fs::read_dir(self.0.join(".cache/mntg/lyrics"));
        listing.map_or_else(|_| Vec::new(), |l| l.map(|e| e.unwrap().path()).filter(|p| p.extension().is_some_and(|x| x == "json")).collect())
    }

    fn ask(&self, fields: &str) -> Value {
        let request = json::parse(&format!("{{{fields}}}")).unwrap();
        json::parse(&handle(&request, &self.env())).unwrap()
    }
}

impl Drop for Fixture {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.0);
    }
}

const SONG: &str = r#""title":"Canción","artist":"Banda","duration":200"#;

fn state(value: &Value) -> (&str, &str, bool, usize) {
    (
        text(value, "state"),
        text(value, "source"),
        value.get("synced").and_then(Value::as_bool).unwrap(),
        value.get("lines").and_then(Value::as_array).unwrap().len(),
    )
}

#[test]
fn lrclib_exact_then_cache() {
    let f = Fixture::new();
    f.ok("get", SYNCED);
    assert_eq!(state(&f.ask(SONG)), ("ready", "lrclib", true, 2));
    assert_eq!(f.calls(), ["get"]);
    assert_eq!(state(&f.ask(SONG)), ("ready", "lrclib", true, 2));
    assert!(f.calls().is_empty());
    let entry = &f.entries()[0];
    let mode = |p: &Path| std::fs::metadata(p).unwrap().permissions().mode() & 0o777;
    assert_eq!((mode(entry), mode(entry.parent().unwrap())), (0o600, 0o700));
}

#[test]
fn search_after_404_prefers_synced_and_close_duration() {
    let f = Fixture::new();
    f.ok(
        "search",
        r#"[{"duration":260,"syncedLyrics":"[00:01]lejos"},
            {"duration":200,"plainLyrics":"llana"},
            {"duration":208,"syncedLyrics":"[00:01]a ocho"},
            {"duration":202,"syncedLyrics":"[00:01]a dos"}]"#,
    );
    let found = f.ask(SONG);
    assert_eq!(text(&found.get("lines").unwrap().as_array().unwrap()[0], "text"), "a dos");
    assert_eq!(f.calls(), ["get", "search"]);
}

#[test]
fn provider_order_plain_fallback_and_choice() {
    let f = Fixture::new();
    f.ok("get", PLAIN);
    f.ok("search", "[]");
    f.ok("nsearch", SONGS);
    f.ok("nlyric", NETEASE);
    let found = f.ask(SONG);
    assert_eq!(state(&found), ("ready", "netease", true, 2));
    assert_eq!(f.calls(), ["get", "search", "nsearch", "nlyric"]);
    // La candidata elegida es la única sin versión, de otro artista o de otra duración.
    let args = std::fs::read_to_string(f.0.join("args")).unwrap();
    assert!(args.contains("id=4\0") && !args.contains("id=2\0"));

    assert_eq!(state(&f.ask(&format!(r#"{SONG},"provider":"lrclib""#))), ("ready", "lrclib", false, 2));
    assert_eq!(f.calls(), ["get", "search"]);
    assert_eq!(state(&f.ask(&format!(r#"{SONG},"provider":"netease""#))), ("ready", "netease", true, 2));
    assert_eq!(f.calls(), ["nsearch", "nlyric"]);

    // Sin nada en NetEase queda la letra simple de LRCLIB.
    let g = Fixture::new();
    g.ok("get", PLAIN);
    g.ok("search", "[]");
    g.ok("nsearch", r#"{"code":200,"result":{"songs":[]}}"#);
    assert_eq!(state(&g.ask(SONG)), ("ready", "lrclib", false, 2));
}

#[test]
fn instrumental_is_respected_unless_search_has_lyrics() {
    let f = Fixture::new();
    f.ok("get", INSTRUMENTAL);
    f.ok("search", "[]");
    let found = f.ask(SONG);
    assert_eq!(state(&found), ("empty", "lrclib", false, 0));
    assert_eq!(found.get("instrumental").and_then(Value::as_bool), Some(true));
    assert_eq!(f.calls(), ["get", "search"]);
    let g = Fixture::new();
    g.ok("get", INSTRUMENTAL);
    g.ok("search", &format!("[{SYNCED}]"));
    assert_eq!(state(&g.ask(SONG)), ("ready", "lrclib", true, 2));
}

#[test]
fn definitive_absence_is_cached_for_a_day() {
    let f = Fixture::new();
    f.ok("search", "[]");
    f.ok("nsearch", r#"{"code":200,"result":{}}"#);
    assert_eq!(state(&f.ask(SONG)), ("empty", "", false, 0));
    assert_eq!(f.calls(), ["get", "search", "nsearch"]);
    f.ask(SONG);
    assert!(f.calls().is_empty());
    let day_old = std::time::SystemTime::now() - NEGATIVE_TTL - Duration::from_secs(5);
    File::options().write(true).open(&f.entries()[0]).unwrap().set_modified(day_old).unwrap();
    f.ask(SONG);
    assert_eq!(f.calls().len(), 3);
}

#[test]
fn rate_limit_is_remembered_and_not_cached() {
    let f = Fixture::new();
    f.set("code.get", "429 600");
    f.ok("nsearch", r#"{"code":200,"result":{}}"#);
    let found = f.ask(SONG);
    assert_eq!((text(&found, "state"), text(&found, "reason")), ("error", "network"));
    assert_eq!(f.calls(), ["get", "nsearch"]);
    f.ask(SONG);
    assert_eq!(f.calls(), ["nsearch"]);
    assert!(f.entries().is_empty());
}

#[test]
fn retry_after_accepts_seconds_and_dates() {
    assert_eq!(retry_after("120", 0.0), 120.0);
    assert_eq!(retry_after("Sun, 06 Nov 1994 08:49:37 GMT", 784111700.0), 77.0);
    assert_eq!(retry_after("pronto", 0.0), 60.0);
    assert_eq!(retry_after("999999999", 0.0), 86400.0);
}

#[test]
fn broken_oversized_and_deep_responses_are_errors() {
    let big = "x".repeat(9 << 20);
    let medium = format!("\"{}\"", "x".repeat(MAX_RESPONSE));
    let deep = "[".repeat(100_000);
    for body in ["{\"syncedLyrics\":", "<html>", &big, &medium, &deep] {
        let f = Fixture::new();
        f.ok("get", body);
        let found = f.ask(&format!(r#"{SONG},"provider":"lrclib""#));
        assert_eq!(text(&found, "state"), "error", "{}", &body[..5]);
        assert!(f.entries().is_empty());
    }
    let f = Fixture::new();
    f.ok("nsearch", r#"{"code":-460}"#);
    assert_eq!(text(&f.ask(&format!(r#"{SONG},"provider":"netease""#)), "state"), "error");
}

#[test]
fn timeouts_respect_the_total_limit() {
    let f = Fixture::new();
    for name in ["get", "nsearch"] {
        f.set(&format!("sleep.{name}"), "");
    }
    let started = Instant::now();
    let found = f.ask(SONG);
    assert_eq!((text(&found, "state"), text(&found, "reason")), ("error", "network"));
    assert!(started.elapsed() < TOTAL + Duration::from_secs(1));
    assert_eq!(f.calls(), ["get", "nsearch"]);
}

#[test]
fn local_files_win_and_local_never_uses_network() {
    let f = Fixture::new();
    f.ok("get", SYNCED);
    let mut env = f.env();
    env.insert("MNTG_LYRICS_DIR".into(), f.0.to_str().unwrap().into());
    for provider in ["local", "valor-raro"] {
        let found = f.ask(&format!(r#"{SONG},"provider":"{provider}""#));
        assert_eq!(state(&found), ("empty", "", false, 0));
    }
    assert!(f.calls().is_empty() && f.entries().is_empty());
    f.set("Banda - Canción.lrc", "[offset:500]\n[00:01.00][00:03.00]local\n");
    let request = json::parse(&format!("{{{SONG}}}")).unwrap();
    assert_eq!(
        handle(&request, &env),
        r#"{"state":"ready","lines":[{"time":1.5,"text":"local"},{"time":3.5,"text":"local"}],"synced":true,"source":"local"}"#
    );
    assert!(f.calls().is_empty());

    f.set("Banda - Canción.lrc", "\0");
    let broken = json::parse(&handle(&request, &{
        let mut env = env.clone();
        env.insert("MNTG_TEST_BIN".into(), "/nonexistent".into());
        env
    }))
    .unwrap();
    assert_eq!(text(&broken, "state"), "error");
}

#[test]
fn hostile_metadata_reaches_curl_only_as_data() {
    let f = Fixture::new();
    for title in [r"-o/etc/x", "@/etc/passwd", r#"a \"b\" 'c' $(id);|"#, r"linea\n--config\r\u0000fin"] {
        f.ask(&format!(r#""title":"{title}","artist":"@/etc/shadow","album":"-K","provider":"lrclib""#));
    }
    let args = std::fs::read_to_string(f.0.join("args")).unwrap();
    let args: Vec<&str> = args.split('\0').collect();
    for (i, arg) in args.iter().enumerate() {
        assert!(!arg.contains("/etc") || args[i - 1] == "--data-urlencode", "{arg:?}");
        if args[i.saturating_sub(1)] == "--data-urlencode" {
            let (name, value) = arg.split_once('=').unwrap();
            assert!(["track_name", "artist_name", "album_name", "duration"].contains(&name));
            assert!(!value.contains(char::is_control));
        }
    }
    assert!(args.contains(&"track_name=@/etc/passwd") && args.contains(&"=https"));
}

#[test]
fn browser_titles_are_cleaned() {
    let query = |artist: &str, title: &str, url: &str| {
        let request = json::parse(&format!(
            r#"{{"artist":{},"title":{},"url":{}}}"#,
            json::quote(artist),
            json::quote(title),
            json::quote(url)
        ))
        .unwrap();
        queries(&request).iter().map(|q| format!("{} / {}", q.artist, q.title)).collect::<Vec<_>>()
    };
    let youtube = "https://www.youtube.com/watch?v=x";
    for (artist, title, url, expected) in [
        ("Banda - Topic", "Canción", "", "Banda / Canción"),
        ("Banda", "Banda - Canción (Official Video Remastered)", "", "Banda / Canción"),
        ("BandaVEVO", "Banda - Canción (Official Music Video)", "", "Banda / Canción"),
        ("Banda", "Banda - Canción [Official Audio] [4K]", "", "Banda / Canción"),
        ("Canal Lyrics", "Banda – Canción (Lyrics) | Canal", "", "Banda / Canción"),
        ("7nubes", "Banda - Canción (Visualizer) HD", youtube, "Banda / Canción"),
        ("Banda", "Canción - Remastered 2011", "", "Banda / Canción - Remastered 2011"),
        ("Banda", "Parte - Todo", "https://music.youtube.com/watch?v=x", "Banda / Parte - Todo"),
    ] {
        assert_eq!(query(artist, title, url)[0], expected, "{title}");
    }
    assert_eq!(
        query("Banda", "Canción (Live) (feat. Otra)", ""),
        ["Banda / Canción (Live) (feat. Otra)", "Banda / Canción"]
    );
    assert_eq!(query("Banda", "Canción - Remastered 2011", "")[1], "Banda / Canción");
    assert!(query("Banda", "", "").is_empty());
    assert!(query("", "Canción", "").is_empty());
    assert!(query("Banda", "Directo", "https://www.twitch.tv/banda").is_empty());
    let long = json::parse(r#"{"title":"Mezcla","artist":"Banda","duration":3600}"#).unwrap();
    assert!(queries(&long).is_empty());
}

#[test]
fn second_attempt_only_after_the_first_finds_nothing() {
    let f = Fixture::new();
    f.ok("search", "[]");
    f.ask(r#""title":"Canción (Remix)","artist":"Banda","provider":"lrclib""#);
    assert_eq!(f.calls(), ["get", "search", "get", "search"]);
}

#[test]
fn prune_keeps_the_newest_entries() {
    let f = Fixture::new();
    for i in 0..5u64 {
        f.set(&format!("{i}.json"), "");
        let at = std::time::SystemTime::UNIX_EPOCH + Duration::from_secs(1000 + i);
        File::options().write(true).open(f.0.join(format!("{i}.json"))).unwrap().set_modified(at).unwrap();
    }
    prune(&f.0, 2);
    let left: Vec<bool> = (0..5).map(|i| f.0.join(format!("{i}.json")).exists()).collect();
    assert_eq!(left, [false, false, false, true, true]);
}

#[test]
fn surrogate_pairs_survive_json() {
    assert_eq!(json::parse(r#""\ud83c\udfb5""#).unwrap(), Value::Str("🎵".into()));
}
