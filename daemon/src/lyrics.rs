//! Letra de la pista activa: archivo local, caché, LRCLIB y NetEase. Proceso puntual.
//! La parte local repite `sesion/lyrics.py`, que sigue siendo el respaldo sin binario.

use std::collections::HashSet;
use std::ffi::CString;
use std::fs::File;
use std::io::{BufRead, Read};
use std::os::fd::{AsRawFd, FromRawFd};
use std::os::unix::fs::{DirBuilderExt, PermissionsExt};
use std::path::{Path, PathBuf};
use std::time::{Duration, Instant};

use crate::json::{self, Value};
use crate::sys::{self, Env};

const MAX_BYTES: usize = 256 * 1024;
const MAX_LRC_TEXT: usize = 4 * MAX_BYTES;
const MAX_REQUEST: u64 = 64 * 1024;
const MAX_RESPONSE: usize = 2 << 20;
const MAX_LINES: usize = 3000;
const MAX_CACHE_FILES: usize = 500;
const NEGATIVE_TTL: Duration = Duration::from_secs(86400);
const TOTAL: Duration = Duration::from_secs(12);
const STEP: Duration = Duration::from_secs(5);
/// Duración a partir de la cual no parece una canción.
const MAX_SONG: f64 = 1200.0;
const CLOSE: f64 = 3.0;
const MISMATCH: f64 = 12.0;
const EMPTY_PREFIX: &str = "{\"state\":\"empty\"";

const LRCLIB_GET: &str = "https://lrclib.net/api/get";
const LRCLIB_SEARCH: &str = "https://lrclib.net/api/search";
const NETEASE_SEARCH: &str = "https://music.163.com/api/search/get";
const NETEASE_LYRIC: &str = "https://music.163.com/api/song/lyric";
const USER_AGENT: &str = concat!("MNTG/", env!("MNTG_VERSION"), " (https://github.com/Brimx/MNTG)");

#[derive(Debug, Clone, PartialEq)]
pub struct Line {
    pub time: f64,
    pub text: String,
}

#[derive(Default)]
struct Response {
    state: &'static str,
    lines: Vec<Line>,
    synced: bool,
    source: &'static str,
    reason: &'static str,
    instrumental: bool,
}

impl Response {
    fn state(state: &'static str) -> Self {
        Self { state, ..Self::default() }
    }

    fn json(&self) -> String {
        let lines: Vec<String> = self
            .lines
            .iter()
            .map(|l| format!("{{\"time\":{},\"text\":{}}}", l.time, json::quote(&l.text)))
            .collect();
        let mut out = format!(
            "{{\"state\":\"{}\",\"lines\":[{}],\"synced\":{},\"source\":\"{}\"",
            self.state,
            lines.join(","),
            self.synced,
            self.source
        );
        if !self.reason.is_empty() {
            out.push_str(&format!(",\"reason\":\"{}\"", self.reason));
        }
        if self.instrumental {
            out.push_str(",\"instrumental\":true");
        }
        out.push('}');
        out
    }
}

pub fn run(env: &Env) -> Result<(), String> {
    // Red de seguridad: termina aunque la petición nunca llegue o el disco no responda.
    unsafe { libc::alarm(TOTAL.as_secs() as u32 + 2) };
    let mut line = String::new();
    std::io::stdin()
        .lock()
        .take(MAX_REQUEST)
        .read_line(&mut line)
        .map_err(|e| e.to_string())?;
    let request = json::parse(&line)?;
    println!("{}", handle(&request, env));
    Ok(())
}

pub fn handle(request: &Value, env: &Env) -> String {
    let deadline = Instant::now() + TOTAL;
    if request.as_object().is_none() {
        return Response::state("error").json();
    }
    let mut local = local(request, env);
    if local.state == "error" {
        local.reason = "local";
    }
    let provider = match text(request, "provider") {
        "" | "auto" => "auto",
        "lrclib" => "lrclib",
        "netease" => "netease",
        // Un valor desconocido no autoriza a enviar nada.
        _ => "local",
    };
    if local.state == "ready" || provider == "local" {
        return local.json();
    }
    let queries = queries(request);
    let Some(first) = queries.first() else {
        return local.json();
    };
    let cache = cache_dir(env);
    let key = format!(
        "{provider}\n{}\n{}\n{}\n{}",
        fold(&first.artist),
        fold(&first.title),
        fold(&first.album),
        first.duration.round()
    );
    if let Some(found) = cache.as_deref().and_then(|dir| cached(dir, &key)) {
        return found;
    }
    let net = Net { env, deadline, cache: cache.as_deref() };
    let (mut response, definitive) = online(&net, provider, &queries);
    if response.state == "empty" && local.state == "error" {
        return local.json();
    }
    if response.state == "error" {
        response.reason = "network";
    }
    let out = response.json();
    if definitive {
        if let Some(dir) = cache.as_deref() {
            store(dir, &key, &out);
        }
    }
    out
}

fn text<'a>(request: &'a Value, key: &str) -> &'a str {
    request.get(key).and_then(Value::as_str).unwrap_or("")
}

// ---------------------------------------------------------------- archivos locales

fn parts(path: &str) -> impl Iterator<Item = &str> {
    path.split('/').filter(|p| !p.is_empty() && *p != ".")
}

fn absolute(value: &str) -> Option<PathBuf> {
    // Como pathlib: exactamente dos barras iniciales son otra raíz.
    let double = value.starts_with("//") && !value.starts_with("///");
    if !value.starts_with('/') || double || value.contains('\0') || parts(value).any(|p| p == "..") {
        return None;
    }
    Some(PathBuf::from(format!("/{}", parts(value).collect::<Vec<_>>().join("/"))))
}

fn directory(env: &Env, key: &str) -> Option<PathBuf> {
    let value = sys::get(env, key);
    match value.strip_prefix("~/") {
        Some(rest) => {
            let home = sys::get(env, "HOME").trim_end_matches('/');
            absolute(&format!("{home}/{}", rest.trim_start_matches('/')))
        }
        None => absolute(value),
    }
}

fn track_path(url: &str) -> Option<PathBuf> {
    let url: String = url.chars().filter(|c| !matches!(c, '\t' | '\r' | '\n')).collect();
    let rest = url.trim_end_matches(|c| c <= ' ').strip_prefix("file://")?;
    let (host, tail) = rest.split_at(rest.find(['/', '?', '#']).unwrap_or(rest.len()));
    if !(host.is_empty() || host.eq_ignore_ascii_case("localhost")) {
        return None;
    }
    let (tail, fragment) = tail.split_once('#').unwrap_or((tail, ""));
    let (path, query) = tail.split_once('?').unwrap_or((tail, ""));
    if !query.is_empty() || !fragment.is_empty() {
        return None;
    }
    let path = String::from_utf8(percent_decode(path)).ok()?;
    if path.ends_with('/') {
        return None;
    }
    absolute(&path)
}

fn percent_decode(text: &str) -> Vec<u8> {
    let bytes = text.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        let hex = |at: usize| bytes.get(at).and_then(|&b| (b as char).to_digit(16));
        match (bytes[i], hex(i + 1), hex(i + 2)) {
            (b'%', Some(high), Some(low)) => {
                out.push((high * 16 + low) as u8);
                i += 3;
            }
            (byte, ..) => {
                out.push(byte);
                i += 1;
            }
        }
    }
    out
}

/// `with_suffix` de pathlib: los puntos iniciales no abren una extensión.
fn with_suffix(path: &Path, suffix: &str) -> PathBuf {
    let name = path.file_name().and_then(|n| n.to_str()).unwrap_or("");
    let lead = name.len() - name.trim_start_matches('.').len();
    let stem = name[lead..].rfind('.').map_or(name, |i| &name[..lead + i]);
    path.with_file_name(format!("{stem}{suffix}"))
}

fn filename(value: &str) -> &str {
    let name = value.trim();
    if matches!(name, "." | "..") || name.contains(['/', '\0']) {
        ""
    } else {
        name
    }
}

fn candidates(request: &Value, env: &Env) -> Vec<PathBuf> {
    let mut found = Vec::new();
    let track = track_path(text(request, "url"));
    let mut add = |path: PathBuf| {
        if Some(&path) != track.as_ref() && !found.contains(&path) {
            found.push(path);
        }
    };
    if let (Some(track), Some(music)) = (&track, directory(env, "MNTG_MUSIC_DIR")) {
        if *track != music && track.starts_with(&music) {
            for suffix in [".lrc", ".txt"] {
                add(with_suffix(track, suffix));
            }
        }
    }
    let title = filename(text(request, "title"));
    let artist = filename(text(request, "artist"));
    if let Some(directory) = directory(env, "MNTG_LYRICS_DIR") {
        if !title.is_empty() {
            let full = format!("{artist} - {title}");
            let stems = if artist.is_empty() { vec![title] } else { vec![full.as_str(), title] };
            for stem in stems {
                for suffix in [".lrc", ".txt"] {
                    add(directory.join(format!("{stem}{suffix}")));
                }
            }
        }
    }
    found
}

fn open_at(directory: Option<&File>, name: &str, flags: i32) -> std::io::Result<File> {
    let name = CString::new(name)?;
    let dir = directory.map_or(libc::AT_FDCWD, |d| d.as_raw_fd());
    let fd = unsafe { libc::openat(dir, name.as_ptr(), flags | libc::O_CLOEXEC) };
    if fd < 0 {
        return Err(std::io::Error::last_os_error());
    }
    Ok(unsafe { File::from_raw_fd(fd) })
}

enum ReadError {
    Missing,
    Invalid,
}

impl From<std::io::Error> for ReadError {
    fn from(error: std::io::Error) -> Self {
        match error.raw_os_error() {
            Some(libc::ENOENT | libc::ENOTDIR | libc::ELOOP | libc::ENAMETOOLONG) => Self::Missing,
            _ => Self::Invalid,
        }
    }
}

/// Cada componente se abre desde su directorio padre, sin seguir enlaces.
fn read(path: &Path) -> Result<String, ReadError> {
    const DIRECTORY: i32 = libc::O_RDONLY | libc::O_DIRECTORY | libc::O_NOFOLLOW;
    let names: Vec<&str> = parts(path.to_str().ok_or(ReadError::Missing)?).collect();
    let Some((last, folders)) = names.split_last() else {
        return Ok(String::new());
    };
    let mut directory = open_at(None, "/", DIRECTORY)?;
    for part in folders {
        directory = open_at(Some(&directory), part, DIRECTORY)?;
    }
    // O_PATH permite mirar el tipo sin abrir dispositivos ni tuberías.
    let probe = open_at(Some(&directory), last, libc::O_PATH | libc::O_NOFOLLOW)?;
    if !probe.metadata()?.is_file() {
        return Ok(String::new());
    }
    let flags = libc::O_RDONLY | libc::O_NOFOLLOW | libc::O_NONBLOCK;
    let file = open_at(Some(&directory), last, flags)?;
    if !file.metadata()?.is_file() {
        return Ok(String::new());
    }
    let mut content = Vec::new();
    file.take(MAX_BYTES as u64 + 1).read_to_end(&mut content)?;
    if content.len() > MAX_BYTES || content.contains(&0) {
        return Err(ReadError::Invalid);
    }
    let content = String::from_utf8(content).map_err(|_| ReadError::Invalid)?;
    Ok(content.strip_prefix('\u{feff}').map(str::to_string).unwrap_or(content))
}

/// Los mismos separadores que `str.splitlines` de Python.
fn split_lines(content: &str) -> impl Iterator<Item = &str> {
    content.split(|c| matches!(c, '\n' | '\r' | '\x0b' | '\x0c' | '\x1c'..='\x1e' | '\u{85}' | '\u{2028}' | '\u{2029}'))
}

fn number(text: &str, max: usize) -> Option<u64> {
    let valid = !text.is_empty() && text.len() <= max && text.bytes().all(|b| b.is_ascii_digit());
    valid.then(|| text.parse().ok()).flatten()
}

/// `[m:ss.fff]` al principio de `line`: milisegundos y bytes consumidos.
/// `remote` admite además `:` antes de la fracción y el sufijo `-n` de NetEase.
fn timestamp(line: &str, remote: bool) -> Option<(u64, usize)> {
    let end = line.find(']')?;
    let mut body = line.get(1..end).filter(|_| line.starts_with('['))?;
    if remote {
        if let Some((head, tail)) = body.rsplit_once('-') {
            number(tail, 9)?;
            body = head;
        }
    }
    let (minutes, rest) = body.split_once(':')?;
    let minutes = number(minutes, if remote { 3 } else { 6 })?;
    let split = |c: char| c == '.' || (remote && c == ':');
    let (seconds, fraction) = match rest.find(split) {
        Some(i) => (&rest[..i], Some(&rest[i + 1..])),
        None => (rest, None),
    };
    if seconds.len() != 2 || number(seconds, 2)? > 59 {
        return None;
    }
    let millis = match fraction {
        Some(f) => number(f, 3)? * 10u64.pow(3 - f.len() as u32),
        None => 0,
    };
    Some((60_000 * minutes + 1000 * number(seconds, 2)? + millis, end + 1))
}

fn offset(line: &str) -> Option<i64> {
    let head = line.get(..8)?;
    if !head.eq_ignore_ascii_case("[offset:") {
        return None;
    }
    let value = line[8..].strip_suffix(']')?.trim_start();
    let digits = value.strip_prefix(['+', '-']).unwrap_or(value);
    number(digits, 9)?;
    value.parse().ok()
}

/// `None` si las marcas repetidas expanden demasiado texto.
fn parse_lrc(content: &str, remote: bool) -> Option<Vec<Line>> {
    let mut lines: Vec<(u64, &str)> = Vec::new();
    let mut shift = 0;
    let mut length = 0;
    for line in split_lines(content) {
        let line = line.trim();
        if let Some(value) = offset(line) {
            shift = value;
            continue;
        }
        let mut times = Vec::new();
        let mut position = 0;
        while let Some((time, used)) = timestamp(&line[position..], remote) {
            times.push(time);
            position += used;
        }
        let lyric = line[position..].trim();
        length += lyric.chars().count() * times.len();
        if length > MAX_LRC_TEXT {
            return None;
        }
        lines.extend(times.into_iter().map(|time| (time, lyric)));
    }
    if lines.iter().all(|(_, lyric)| lyric.is_empty()) {
        return Some(Vec::new());
    }
    lines.sort_by_key(|line| line.0);
    Some(
        lines
            .into_iter()
            .map(|(time, lyric)| Line {
                time: (time as i64 + shift).max(0) as f64 / 1000.0,
                text: lyric.to_string(),
            })
            .collect(),
    )
}

fn plain(content: &str) -> Vec<Line> {
    split_lines(content)
        .map(str::trim)
        .filter(|line| !line.is_empty())
        .map(|line| Line { time: -1.0, text: line.to_string() })
        .collect()
}

fn local(request: &Value, env: &Env) -> Response {
    let mut state = "empty";
    for path in candidates(request, env) {
        let synced = path.extension().is_some_and(|e| e == "lrc");
        let lines = match read(&path) {
            Ok(content) if synced => parse_lrc(&content, false),
            Ok(content) => Some(plain(&content)),
            Err(ReadError::Missing) => continue,
            Err(ReadError::Invalid) => None,
        };
        match lines {
            Some(lines) if !lines.is_empty() => {
                return Response { state: "ready", lines, synced, source: "local", ..Response::default() }
            }
            Some(_) => {}
            None => state = "error",
        }
    }
    Response::state(state)
}

// ---------------------------------------------------------------- título y artista

#[derive(Debug, Clone, PartialEq)]
pub struct Query {
    pub title: String,
    pub artist: String,
    pub album: String,
    pub duration: f64,
}

/// Minúsculas sin tildes ni puntuación, para comparar.
fn fold(text: &str) -> String {
    let mapped: String = text
        .chars()
        .take(200)
        .flat_map(char::to_lowercase)
        .filter(|c| !matches!(c, '\'' | '’' | '\u{300}'..='\u{36f}'))
        .map(|c| match c {
            'á' | 'à' | 'ä' | 'â' | 'ã' | 'å' => 'a',
            'é' | 'è' | 'ë' | 'ê' => 'e',
            'í' | 'ì' | 'ï' | 'î' => 'i',
            'ó' | 'ò' | 'ö' | 'ô' | 'õ' => 'o',
            'ú' | 'ù' | 'ü' | 'û' => 'u',
            'ñ' => 'n',
            'ç' => 'c',
            c if c.is_alphanumeric() => c,
            _ => ' ',
        })
        .collect();
    mapped.split_whitespace().collect::<Vec<_>>().join(" ")
}

/// Quita los grupos entre paréntesis o corchetes que cumplan `drop`.
fn without_groups(text: &str, drop: fn(&str) -> bool) -> String {
    let mut out = String::new();
    let mut rest = text;
    while let Some(start) = rest.find(['(', '[', '{', '（', '【']) {
        let open = rest[start..].chars().next().unwrap_or('(');
        let close = match open {
            '(' => ')',
            '[' => ']',
            '{' => '}',
            '（' => '）',
            _ => '】',
        };
        let inner = start + open.len_utf8();
        let Some(length) = rest[inner..].find(close) else { break };
        let end = inner + length + close.len_utf8();
        out.push_str(&rest[..start]);
        if !drop(&fold(&rest[inner..inner + length])) {
            out.push_str(&rest[start..end]);
        }
        rest = &rest[end..];
    }
    out.push_str(rest);
    out.split_whitespace().collect::<Vec<_>>().join(" ")
}

/// Rótulos de vídeo que no forman parte del nombre de la canción.
fn is_noise(folded: &str) -> bool {
    const NOISE: &[&str] = &[
        "official", "oficial", "music", "video", "videoclip", "clip", "audio", "lyric", "lyrics", "letra",
        "visualizer", "visualiser", "hd", "hq", "full", "4k", "1080p", "720p", "mv", "m", "v", "sub",
        "subtitulado", "color", "coded", "remastered",
    ];
    !folded.is_empty() && folded.split(' ').all(|word| NOISE.contains(&word))
}

fn is_version(folded: &str) -> bool {
    const VERSION: &[&str] = &[
        "live", "remix", "mix", "feat", "ft", "featuring", "with", "remaster", "remastered", "version",
        "edit", "mono", "stereo", "vivo", "directo", "acoustic", "acustico",
    ];
    folded.split(' ').any(|word| VERSION.contains(&word))
}

const DASHES: [&str; 3] = [" - ", " – ", " — "];

fn split_dash(title: &str) -> Option<(&str, &str)> {
    DASHES
        .iter()
        .filter_map(|dash| title.find(dash).map(|i| (i, dash.len())))
        .min()
        .map(|(i, length)| (title[..i].trim(), title[i + length..].trim()))
}

fn clean_title(title: &str) -> String {
    let mut title = without_groups(title, is_noise);
    if let Some(part) = title.split('|').map(str::trim).find(|p| !p.is_empty()) {
        title = part.to_string();
    }
    loop {
        let trimmed = title.trim_end();
        let shorter = DASHES
            .iter()
            .filter_map(|dash| trimmed.rsplit_once(dash))
            .find(|(_, tail)| is_noise(&fold(tail)))
            .map(|(head, _)| head)
            .or_else(|| {
                let (head, tail) = trimmed.rsplit_once(' ')?;
                matches!(fold(tail).as_str(), "hd" | "hq" | "4k").then_some(head)
            });
        match shorter {
            Some(head) => title = head.to_string(),
            None => return trimmed.to_string(),
        }
    }
}

/// «Artista - Canción» publicado por un canal: separa cuando el artista no es tal.
fn split_artist(artist: &str, title: String, url: &str) -> (String, String) {
    let artist = artist.trim();
    let artist = artist.strip_suffix("- Topic").map_or(artist, str::trim_end).to_string();
    let Some((left, right)) = split_dash(&title) else {
        return (artist, title);
    };
    if left.is_empty() || right.is_empty() || is_version(&fold(right)) {
        return (artist, title);
    }
    let compact = |s: &str| fold(s).replace(' ', "");
    let channel = compact(&artist);
    let mut name = channel.as_str();
    for word in ["vevo", "official", "oficial", "music"] {
        name = name.strip_suffix(word).unwrap_or(name);
    }
    let same = name.chars().count() >= 3 && (compact(left).contains(name) || name == compact(left));
    let channelish = artist.is_empty()
        || name != channel
        || fold(&artist)
            .split(' ')
            .any(|w| matches!(w, "records" | "lyrics" | "letras" | "channel" | "tv" | "recordings"));
    let host = url.split("://").nth(1).and_then(|r| r.split(['/', '?']).next()).unwrap_or("");
    let video = matches!(host, "youtube.com" | "www.youtube.com" | "m.youtube.com" | "youtu.be");
    if same || channelish || video {
        (left.to_string(), right.trim_matches(['"', '“', '”']).trim().to_string())
    } else {
        (artist, title)
    }
}

/// Segundo intento: sin versiones ni colaboraciones.
fn loosen(query: &Query) -> Query {
    let cut = |text: &str, marks: &[&str]| {
        let lower = text.to_ascii_lowercase();
        let end = marks.iter().filter_map(|m| lower.find(m)).min().unwrap_or(text.len());
        text[..end].trim().to_string()
    };
    let mut title = without_groups(&query.title, is_version);
    if let Some((head, tail)) = split_dash(&title) {
        if is_version(&fold(tail)) {
            title = head.to_string();
        }
    }
    Query {
        title: cut(&title, &[" feat.", " feat ", " ft.", " ft "]),
        artist: cut(&query.artist, &[" feat.", " feat ", " ft.", " ft ", ", "]),
        album: String::new(),
        duration: query.duration,
    }
}

/// Vacío si no hay nada razonable que buscar.
fn queries(request: &Value) -> Vec<Query> {
    let tidy = |key: &str| {
        let spaced: String = text(request, key)
            .chars()
            .take(300)
            .map(|c| if c.is_control() { ' ' } else { c })
            .collect();
        spaced.split_whitespace().collect::<Vec<_>>().join(" ")
    };
    let duration = match request.get("duration") {
        Some(Value::Number(n)) if n.is_finite() && *n > 0.0 => *n,
        _ => 0.0,
    };
    let url = text(request, "url");
    if duration > MAX_SONG || url.contains("twitch.tv/") || url.contains("youtube.com/live/") {
        return Vec::new();
    }
    let (artist, title) = split_artist(&tidy("artist"), clean_title(&tidy("title")), url);
    let first = Query { title, artist, album: tidy("album"), duration };
    if first.title.is_empty() || first.artist.is_empty() {
        return Vec::new();
    }
    let second = loosen(&first);
    let differs = second.title != first.title || second.artist != first.artist;
    let mut all = vec![first];
    if differs && !second.title.is_empty() && !second.artist.is_empty() {
        all.push(second);
    }
    all
}

// ---------------------------------------------------------------- red

struct Net<'a> {
    env: &'a Env,
    deadline: Instant,
    cache: Option<&'a Path>,
}

/// El proveedor no respondió de forma utilizable: su ausencia no es definitiva.
#[derive(Debug)]
struct Failed;

impl Net<'_> {
    /// `Ok(None)`: el proveedor respondió que no existe.
    fn get(&self, provider: &str, url: &str, params: &[(&str, &str)]) -> Result<Option<Value>, Failed> {
        let cooldown = self.cache.map(|dir| dir.join(format!("cooldown-{provider}")));
        let until = cooldown.as_deref().and_then(|p| std::fs::read_to_string(p).ok());
        if until.and_then(|t| t.trim().parse::<f64>().ok()).is_some_and(|t| t > sys::wall()) {
            return Err(Failed);
        }
        let limit = self.deadline.saturating_duration_since(Instant::now()).min(STEP);
        if limit < Duration::from_millis(300) {
            return Err(Failed);
        }
        let mut curl = sys::command(self.env, "/usr/bin/curl");
        // -q debe ir primero: ignora el .curlrc del usuario.
        curl.args(["-q", "--silent", "--get", "--proto", "=https", "--max-time"])
            .arg(format!("{:.1}", limit.as_secs_f64()))
            .args(["--max-filesize", &MAX_RESPONSE.to_string()])
            .args(["--write-out", "\n%{http_code} %header{retry-after}"]);
        if provider == "netease" {
            curl.args(["--referer", "https://music.163.com/"]);
        }
        curl.args(["--user-agent", USER_AGENT]);
        for (name, value) in params {
            // Con «nombre=» delante, curl nunca trata el valor como opción ni como @archivo.
            curl.arg("--data-urlencode").arg(format!("{name}={value}"));
        }
        curl.args(["--", url]);
        sys::child_setup(&mut curl, false, libc::SIGKILL, None);
        let output = sys::run(&mut curl, limit).map_err(|_| Failed)?;
        let (body, status) = output.rsplit_once('\n').ok_or(Failed)?;
        let (code, retry) = status.split_once(' ').unwrap_or((status, ""));
        match code {
            "200" if body.len() <= MAX_RESPONSE => json::parse(body).map(Some).map_err(|_| Failed),
            "404" => Ok(None),
            "429" | "503" => {
                if let Some(path) = &cooldown {
                    let until = sys::wall() + retry_after(retry, sys::wall());
                    let _ = sys::write_atomic(path, &temporary(path), until.to_string().as_bytes(), 0o600);
                }
                Err(Failed)
            }
            _ => Err(Failed),
        }
    }
}

/// Segundos de espera de `Retry-After`: número o fecha HTTP.
fn retry_after(value: &str, now: f64) -> f64 {
    let value = value.trim();
    let seconds = value.parse::<f64>().ok().or_else(|| http_date(value).map(|at| at - now));
    seconds.filter(|s| s.is_finite()).unwrap_or(60.0).clamp(0.0, 86400.0)
}

/// «Sun, 06 Nov 1994 08:49:37 GMT» en segundos Unix.
fn http_date(value: &str) -> Option<f64> {
    let words: Vec<&str> = value.split_whitespace().collect();
    let [_, day, month, year, clock, "GMT"] = words[..] else { return None };
    let month = "JanFebMarAprMayJunJulAugSepOctNovDec".find(month).filter(|_| month.len() == 3)? as i64 / 3 + 1;
    let year = number(year, 4)? as i64 - i64::from(month <= 2);
    let era = year / 400;
    let yoe = year - era * 400;
    let doy = (153 * ((month + 9) % 12) + 2) / 5 + number(day, 2)? as i64 - 1;
    let days = era * 146097 + yoe * 365 + yoe / 4 - yoe / 100 + doy - 719468;
    let mut seconds = 0;
    for part in clock.split(':') {
        seconds = seconds * 60 + number(part, 2)? as i64;
    }
    Some((days * 86400 + seconds) as f64)
}

enum Found {
    Synced(Vec<Line>),
    Plain(Vec<Line>),
    Instrumental,
    Nothing,
}

fn online(net: &Net, provider: &str, queries: &[Query]) -> (Response, bool) {
    type Search = fn(&Net, &Query) -> (Found, bool);
    let providers: &[(&str, Search)] = match provider {
        "lrclib" => &[("lrclib", lrclib)],
        "netease" => &[("netease", netease)],
        _ => &[("lrclib", lrclib), ("netease", netease)],
    };
    let ready = |lines, synced, source| Response { state: "ready", lines, synced, source, ..Response::default() };
    let mut fallback = None;
    let mut complete = true;
    for &(source, search) in providers {
        for query in queries {
            let (found, definitive) = search(net, query);
            complete &= definitive;
            match found {
                Found::Synced(lines) => return (ready(lines, true, source), true),
                Found::Instrumental => {
                    let response = Response { source, instrumental: true, ..Response::state("empty") };
                    return (response, definitive);
                }
                Found::Plain(lines) => {
                    fallback.get_or_insert_with(|| ready(lines, false, source));
                    break;
                }
                Found::Nothing if !definitive => break,
                Found::Nothing => {}
            }
        }
    }
    match fallback {
        Some(response) => (response, complete),
        None => (Response::state(if complete { "empty" } else { "error" }), complete),
    }
}

fn seconds(value: &Value, key: &str) -> f64 {
    match value.get(key) {
        Some(Value::Number(n)) if *n > 0.0 => *n,
        _ => 0.0,
    }
}

fn apart(a: f64, b: f64) -> f64 {
    if a > 0.0 && b > 0.0 {
        (a - b).abs()
    } else {
        0.0
    }
}

fn bounded(mut lines: Vec<Line>) -> Vec<Line> {
    lines.truncate(MAX_LINES);
    lines
}

fn remote_synced(raw: &str) -> Vec<Line> {
    bounded(parse_lrc(raw, true).unwrap_or_default())
}

fn lrclib(net: &Net, query: &Query) -> (Found, bool) {
    let duration = query.duration.round().to_string();
    let mut params = vec![("track_name", query.title.as_str()), ("artist_name", query.artist.as_str())];
    let search = params.clone();
    if !query.album.is_empty() {
        params.push(("album_name", &query.album));
    }
    if query.duration > 0.0 {
        params.push(("duration", &duration));
    }
    let mut definitive = true;
    let mut candidates = Vec::new();
    match net.get("lrclib", LRCLIB_GET, &params) {
        Ok(Some(body)) => {
            let synced = !remote_synced(text(&body, "syncedLyrics")).is_empty();
            let close = apart(query.duration, seconds(&body, "duration")) <= CLOSE;
            candidates.push(body);
            if synced && close {
                return (pick(&candidates, query.duration), true);
            }
        }
        Ok(None) => {}
        Err(Failed) => return (Found::Nothing, false),
    }
    match net.get("lrclib", LRCLIB_SEARCH, &search) {
        Ok(Some(body)) => candidates.extend(body.as_array().unwrap_or(&[]).iter().cloned()),
        Ok(None) => {}
        Err(Failed) => definitive = false,
    }
    (pick(&candidates, query.duration), definitive)
}

/// Primero sincronizada, luego duración a ±3 s y por último la más cercana.
fn pick(candidates: &[Value], duration: f64) -> Found {
    let mut best: Option<((bool, bool, f64), bool, Vec<Line>)> = None;
    let mut instrumental = false;
    for candidate in candidates {
        let difference = apart(duration, seconds(candidate, "duration"));
        if difference > MISMATCH {
            continue;
        }
        let mut lines = remote_synced(text(candidate, "syncedLyrics"));
        let synced = !lines.is_empty();
        if !synced {
            lines = bounded(plain(text(candidate, "plainLyrics")));
        }
        if lines.is_empty() {
            instrumental |= candidate.get("instrumental").and_then(Value::as_bool) == Some(true);
            continue;
        }
        let rank = (!synced, difference > CLOSE, difference);
        if best.as_ref().is_none_or(|b| rank < b.0) {
            best = Some((rank, synced, lines));
        }
    }
    match best {
        Some((_, true, lines)) => Found::Synced(lines),
        Some((_, false, lines)) => Found::Plain(lines),
        None if instrumental => Found::Instrumental,
        None => Found::Nothing,
    }
}

/// Parecido 0–100 sin importar el orden de las palabras.
fn similarity(a: &str, b: &str) -> f64 {
    let sorted = |s: &str| {
        let mut words: Vec<&str> = s.split(' ').collect();
        words.sort_unstable();
        words.join(" ").chars().collect::<Vec<char>>()
    };
    let (a, b) = (sorted(a), sorted(b));
    if a.is_empty() || b.is_empty() {
        return 0.0;
    }
    // Subsecuencia común más larga con una sola fila.
    let mut row = vec![0usize; b.len() + 1];
    for x in &a {
        let mut diagonal = 0;
        for (j, y) in b.iter().enumerate() {
            let above = row[j + 1];
            row[j + 1] = if x == y { diagonal + 1 } else { above.max(row[j]) };
            diagonal = above;
        }
    }
    200.0 * row[b.len()] as f64 / (a.len() + b.len()) as f64
}

/// Identificadores aceptables de una búsqueda, de mejor a peor. El catálogo abunda en versiones.
fn netease_songs(query: &Query, body: &Value) -> Vec<u64> {
    let core = |s: &str| fold(&without_groups(s, |_| true));
    let (title, artist) = (core(&query.title), core(&query.artist));
    let songs = body.get("result").and_then(|r| r.get("songs")).and_then(Value::as_array);
    let mut scored = Vec::new();
    let mut seen = HashSet::new();
    for song in songs.unwrap_or(&[]) {
        let name = text(song, "name");
        let lower = name.to_lowercase();
        let Some(Value::Number(id)) = song.get("id") else { continue };
        if *id < 1.0 || ["原唱", "翻唱", "cover"].iter().any(|m| lower.contains(m)) || !seen.insert(*id as u64) {
            continue;
        }
        let name = core(name);
        let title_score = similarity(&title, &name);
        if title_score < 88.0 {
            continue;
        }
        let mut artist_score: f64 = 0.0;
        for entry in song.get("artists").and_then(Value::as_array).unwrap_or(&[]) {
            let other = core(text(entry, "name"));
            if other.is_empty() {
                continue;
            }
            artist_score = artist_score.max(similarity(&artist, &other));
            let padded = (format!(" {artist} "), format!(" {other} "));
            if !artist.is_empty() && (padded.1.contains(&padded.0) || padded.0.contains(&padded.1)) {
                artist_score = artist_score.max(90.0);
            }
        }
        let difference = apart(query.duration, seconds(song, "duration") / 1000.0);
        if artist_score >= 80.0 && difference <= MISMATCH {
            scored.push((title_score + artist_score - difference, *id as u64));
        }
    }
    scored.sort_by(|a, b| b.0.total_cmp(&a.0));
    scored.into_iter().map(|s| s.1).collect()
}

fn is_credit(line: &str) -> bool {
    const PREFIXES: &[&str] = &["作词", "作曲", "编曲", "制作人", "混音", "母带", "和声", "录音", "监制", "出品", "统筹"];
    const LABELS: &[&str] = &[
        "词", "曲", "lyricist", "composer", "producer", "arranger", "writer", "written by", "composed by",
        "produced by", "mixed by", "mastered by", "by",
    ];
    PREFIXES.iter().any(|p| line.starts_with(p))
        || line
            .split_once([':', '：'])
            .is_some_and(|(label, _)| LABELS.contains(&label.trim().to_lowercase().as_str()))
}

fn netease_lyric(raw: &str) -> Found {
    if raw.contains("纯音乐，请欣赏") {
        return Found::Instrumental;
    }
    let keep = |line: &Line| !line.text.is_empty() && !is_credit(&line.text);
    let synced: Vec<Line> = remote_synced(raw).into_iter().filter(keep).collect();
    if !synced.is_empty() {
        return Found::Synced(synced);
    }
    let rows: Vec<Line> = bounded(plain(raw))
        .into_iter()
        .filter(|line| !line.text.starts_with('[') && keep(line))
        .collect();
    if rows.len() >= 2 {
        Found::Plain(rows)
    } else {
        Found::Nothing
    }
}

fn netease(net: &Net, query: &Query) -> (Found, bool) {
    let words = format!("{} {}", query.artist, query.title);
    let params = [("s", words.as_str()), ("type", "1"), ("offset", "0"), ("limit", "10")];
    // Responde 200 también a sus errores: el código real va en el cuerpo.
    let get = |url, params: &[(&str, &str)]| match net.get("netease", url, params) {
        Ok(Some(body)) if body.get("code").is_none_or(|c| c.as_i64() == Some(200)) => Ok(body),
        _ => Err(Failed),
    };
    let Ok(body) = get(NETEASE_SEARCH, &params) else {
        return (Found::Nothing, false);
    };
    let mut definitive = true;
    let mut fallback = Found::Nothing;
    for id in netease_songs(query, &body).into_iter().take(3) {
        let id = id.to_string();
        let params = [("os", "pc"), ("id", id.as_str()), ("lv", "-1"), ("kv", "-1"), ("tv", "-1")];
        let Ok(body) = get(NETEASE_LYRIC, &params) else {
            definitive = false;
            continue;
        };
        match netease_lyric(body.get("lrc").map_or("", |lrc| text(lrc, "lyric"))) {
            found @ (Found::Synced(_) | Found::Instrumental) => return (found, definitive),
            found @ Found::Plain(_) if matches!(fallback, Found::Nothing) => fallback = found,
            _ => {}
        }
    }
    (fallback, definitive)
}

// ---------------------------------------------------------------- caché

fn cache_dir(env: &Env) -> Option<PathBuf> {
    let base = Some(PathBuf::from(sys::get(env, "XDG_CACHE_HOME")))
        .filter(|p| p.is_absolute())
        .or_else(|| Some(PathBuf::from(sys::get(env, "HOME"))).filter(|p| p.is_absolute()).map(|p| p.join(".cache")))?;
    let dir = base.join("mntg/lyrics");
    std::fs::DirBuilder::new().recursive(true).mode(0o700).create(&dir).ok()?;
    std::fs::set_permissions(&dir, std::fs::Permissions::from_mode(0o700)).ok()?;
    Some(dir)
}

fn temporary(path: &Path) -> PathBuf {
    path.with_extension(format!("tmp{}", std::process::id()))
}

/// FNV-1a: estable entre compilaciones, a diferencia del `Hasher` estándar.
fn entry(dir: &Path, key: &str) -> PathBuf {
    let hash = key.bytes().fold(0xcbf2_9ce4_8422_2325_u64, |h, b| (h ^ u64::from(b)).wrapping_mul(0x100_0000_01b3));
    dir.join(format!("{hash:016x}.json"))
}

fn cached(dir: &Path, key: &str) -> Option<String> {
    let path = entry(dir, key);
    let mut content = String::new();
    let file = File::open(&path).ok()?;
    let age = file.metadata().ok()?.modified().ok()?.elapsed().unwrap_or_default();
    file.take(MAX_RESPONSE as u64).read_to_string(&mut content).ok()?;
    let (header, response) = content.split_once('\n')?;
    let expired = response.starts_with(EMPTY_PREFIX) && age > NEGATIVE_TTL;
    (header == json::quote(key) && !expired && json::parse(response).is_ok()).then(|| response.to_string())
}

fn store(dir: &Path, key: &str, response: &str) {
    let path = entry(dir, key);
    let data = format!("{}\n{response}", json::quote(key));
    if sys::write_atomic(&path, &temporary(&path), data.as_bytes(), 0o600).is_ok() {
        prune(dir, MAX_CACHE_FILES);
    }
}

fn prune(dir: &Path, limit: usize) {
    let Ok(listing) = std::fs::read_dir(dir) else { return };
    let mut entries: Vec<_> = listing
        .filter_map(Result::ok)
        .filter(|e| e.path().extension().is_some_and(|x| x == "json"))
        .filter_map(|e| Some((e.metadata().ok()?.modified().ok()?, e.path())))
        .collect();
    if entries.len() > limit {
        entries.sort();
        for (_, path) in &entries[..entries.len() - limit] {
            let _ = std::fs::remove_file(path);
        }
    }
}

#[cfg(test)]
#[path = "lyrics_tests.rs"]
mod tests;
