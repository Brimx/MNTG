//! Casos portados de test_energy.py, test_gestures.py y test_recording.py.
//! Solo ejecutables falsos en un directorio temporal: nada toca la sesión real.

use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::time::{Duration, Instant};

use crate::energy::{Locker, Policy, System};
use crate::gestures::*;
use crate::recording::{self, Phase, Recording};
use crate::sys::{self, Env};
use crate::{audio, json, monitor};

struct Folder(PathBuf);

impl Folder {
    fn new() -> Self {
        let out = Command::new("mktemp").arg("-d").output().unwrap();
        Self(String::from_utf8(out.stdout).unwrap().trim().into())
    }
    fn path(&self, name: &str) -> PathBuf {
        self.0.join(name)
    }
    fn read(&self, name: &str) -> String {
        std::fs::read_to_string(self.path(name)).unwrap_or_default()
    }
    /// Lo escribe un proceso aparte: otro hilo que haga fork no retiene el descriptor.
    fn script(&self, name: &str, body: &str) {
        use std::io::Write;
        let mut child = Command::new("sh")
            .args(["-c", "cat > \"$0\" && chmod 700 \"$0\""])
            .arg(self.path(name))
            .stdin(Stdio::piped())
            .spawn()
            .unwrap();
        write!(child.stdin.take().unwrap(), "#!/bin/sh\n{body}\n").unwrap();
        assert!(child.wait().unwrap().success());
    }
    fn env(&self) -> Env {
        let dir = self.0.to_string_lossy().into_owned();
        [
            ("XDG_RUNTIME_DIR", dir.as_str()),
            ("MNTG_RECORD_DIR", &dir),
            ("MNTG_TEST_BIN", &dir),
            ("MNTG_TEST", "1"),
            ("HOME", &dir),
            ("T", &dir),
            ("PATH", "/usr/bin:/bin"),
        ]
        .into_iter()
        .map(|(k, v)| (k.to_string(), v.to_string()))
        .collect()
    }
}

impl Drop for Folder {
    fn drop(&mut self) {
        use std::os::unix::fs::PermissionsExt;
        let _ = std::fs::set_permissions(&self.0, std::fs::Permissions::from_mode(0o700));
        let _ = std::fs::remove_dir_all(&self.0);
    }
}

fn wait_for(mut what: impl FnMut() -> bool) {
    let deadline = Instant::now() + Duration::from_secs(5);
    while !what() {
        assert!(Instant::now() < deadline, "plazo agotado");
        std::thread::sleep(Duration::from_millis(5));
    }
}

// ---------------------------------------------------------------- energía

#[derive(Default)]
struct Fake {
    cookie: bool,
    now: f64,
    locked: Vec<bool>,
    support: String,
    inhibit_error: bool,
    locks: usize,
    dpms: Vec<bool>,
    logins: Vec<(String, bool)>,
}

impl System for Fake {
    fn inhibit(&mut self, wanted: bool) -> Result<(), String> {
        if self.inhibit_error {
            return Err("inhibidor no disponible".into());
        }
        self.cookie = wanted;
        Ok(())
    }
    fn applied(&self) -> bool {
        self.cookie
    }
    fn locked(&mut self) -> Result<bool, String> {
        Ok(if self.locked.len() > 1 { self.locked.remove(0) } else { self.locked.first() == Some(&true) })
    }
    fn lock(&mut self) -> Result<(), String> {
        self.locks += 1;
        Ok(())
    }
    fn dpms(&mut self, on: bool) -> Result<(), String> {
        self.dpms.push(on);
        Ok(())
    }
    fn login(&mut self, method: &str, _: &[&str], interactive: bool) -> Result<String, String> {
        self.logins.push((method.into(), interactive));
        Ok(self.support.clone())
    }
    fn clock(&self) -> f64 {
        self.now
    }
    fn wall(&self) -> f64 {
        1000.0
    }
}

fn policy() -> Policy<Fake> {
    Policy::new(Fake { now: 10.0, support: "s \"yes\"".into(), ..Fake::default() })
}

fn status(p: &Policy<Fake>) -> json::Value {
    json::parse(&p.status()).unwrap()
}

fn flag(p: &Policy<Fake>, key: &str) -> bool {
    status(p).get(key).unwrap().as_bool().unwrap()
}

#[test]
fn awake_default_is_indefinite() {
    let mut p = policy();
    p.action("awake", "").unwrap();
    assert!(flag(&p, "awake"));
    assert_eq!(status(&p).get("awake_until"), Some(&json::Value::Null));
    p.action("awake", "").unwrap();
    assert!(!flag(&p, "awake"));
}

#[test]
fn awake_expires_and_audio_remains() {
    let mut p = policy();
    p.action("awake", "30m").unwrap();
    assert_eq!(status(&p).get("awake_until").unwrap().as_i64(), Some(2800));
    p.audio = true;
    p.system.now = 1810.0;
    p.tick().unwrap();
    assert!(!flag(&p, "awake") && flag(&p, "audio") && p.deadline.is_none());
    p.audio = false;
    p.apply().unwrap();
    assert!(!p.system.cookie);
}

#[test]
fn manual_lock_preempts_awake_but_keeps_audio() {
    let mut p = policy();
    p.action("awake", "until").unwrap();
    p.audio = true;
    for action in ["idle-lock", "idle-off", "idle-suspend"] {
        p.action(action, "").unwrap();
    }
    assert!(p.system.locks == 0 && p.system.dpms.is_empty());
    p.action("lock", "").unwrap();
    assert_eq!(p.system.locks, 1);
    assert!(!flag(&p, "awake") && flag(&p, "audio"));
}

#[test]
fn failing_to_release_awake_never_blocks_locking() {
    let mut p = policy();
    p.system.inhibit_error = true;
    p.action("lock", "").unwrap();
    assert_eq!(p.system.locks, 1);
    assert_eq!(p.error.as_deref(), Some("inhibidor no disponible"));
}

#[test]
fn locker_process_is_not_confirmation() {
    let mut p = policy();
    p.action("lock-suspend", "").unwrap();
    p.tick().unwrap();
    assert!(p.system.logins.is_empty());
    p.system.now = 14.0;
    assert!(p.tick().unwrap_err().contains("no confirmó"));
    assert!(p.system.logins.is_empty() && p.pending.is_none());
}

#[test]
fn rechecks_compositor_before_suspension() {
    let mut p = policy();
    p.action("lock-suspend", "").unwrap();
    p.system.locked = vec![true, false];
    assert!(p.tick().unwrap_err().contains("No hay bloqueo"));
    assert_eq!(p.system.logins, [("CanSuspend".to_string(), false)]);
}

#[test]
fn suspend_accepts_challenge_only_manually() {
    let mut p = policy();
    p.system.locked = vec![true];
    p.system.support = "s \"challenge\"".into();
    p.action("idle-suspend", "").unwrap();
    assert!(p.tick().unwrap_err().contains("autorización"));
    p.system.logins.clear();
    p.action("lock-suspend", "").unwrap();
    p.tick().unwrap();
    assert_eq!(p.system.logins[1], ("SuspendWithFlags".to_string(), true));
}

#[test]
fn resume_cancels_unconfirmed_suspend_and_restores_displays() {
    let mut p = policy();
    p.action("idle-suspend", "").unwrap();
    p.action("resume", "").unwrap();
    p.system.locked = vec![true];
    p.tick().unwrap();
    assert_eq!(p.system.dpms, [true]);
    assert!(p.system.logins.is_empty());
}

#[test]
fn unavailable_inhibitor_and_unknown_duration() {
    let mut p = policy();
    p.system.inhibit_error = true;
    assert!(p.action("awake", "1h").unwrap_err().contains("no disponible"));
    assert!(!flag(&p, "awake"));
    let mut p = policy();
    assert!(p.action("awake", "para-siempre").unwrap_err().contains("desconocida"));
    assert!(!flag(&p, "awake"));
}

#[test]
fn audio_includes_capture_without_window() {
    assert!(!crate::energy::audio_streaming(r#"[{"corked":true}]"#).unwrap());
    assert!(!crate::energy::audio_streaming(r#"[{"corked":false,"mute":true}]"#).unwrap());
    assert!(crate::energy::audio_streaming(r#"[{"corked":false,"mute":false}]"#).unwrap());
    assert!(crate::energy::audio_streaming("roto").is_err());
}

#[test]
fn crashed_locker_is_restarted_with_limit() {
    let dir = Folder::new();
    dir.script("hyprlock", "echo x >> \"$T/starts\"; exec /usr/bin/sleep 20");
    let mut locker = Locker::new(dir.env(), dir.path("hyprlock.conf"), None);
    locker.start().unwrap();
    for _ in 0..=3 {
        let fd = locker.watched().unwrap();
        // Simula la caída del cliente de bloqueo que este test ha lanzado.
        unsafe { libc::syscall(libc::SYS_pidfd_send_signal, fd, libc::SIGKILL, 0, 0) };
        assert!(sys::readable(fd, Duration::from_secs(2)));
        match locker.check() {
            Ok(()) => assert!(locker.running()),
            Err(e) => assert!(e.contains("repetidamente")),
        }
    }
    assert!(!locker.running());
    assert_eq!(dir.read("starts").lines().count(), 4);
}

#[test]
fn unlock_does_not_restart_and_early_death_is_an_error() {
    let dir = Folder::new();
    dir.script("hyprlock", "echo x >> \"$T/starts\"; exec /usr/bin/sleep 0.8");
    let mut locker = Locker::new(dir.env(), dir.path("hyprlock.conf"), None);
    locker.start().unwrap();
    wait_for(|| !locker.running());
    locker.check().unwrap();
    locker.check().unwrap();
    assert_eq!(dir.read("starts").lines().count(), 1);
    dir.script("hyprlock", "exit 1");
    assert!(locker.start().unwrap_err().contains("al arrancar (código 1)"));
}

// ---------------------------------------------------------------- gestos

fn recognizer() -> Gestures {
    Gestures::new((0, 2000, 0, 1000), false)
}

fn frames(g: &mut Gestures, list: &[(f64, &[Position])]) -> Vec<&'static str> {
    let mut actions = Vec::new();
    for (now, positions) in list {
        let contacts = positions.iter().enumerate().map(|(i, &p)| ((i, i as i32), p)).collect();
        g.frame(*now, &contacts, false, &mut |a| actions.push(a));
    }
    actions
}

#[test]
fn edge_taps_and_debounce() {
    let got = frames(&mut recognizer(), &[
        (0.0, &[(40, 500)]), (100.0, &[]),
        (150.0, &[(1000, 30)]), (220.0, &[]),
        (500.0, &[(1000, 30)]), (560.0, &[]),
        (1000.0, &[(1000, 970)]), (1100.0, &[]),
        (1500.0, &[(1960, 600)]), (1550.0, &[]),
    ]);
    assert_eq!(got, ["mute", "overview", "play-pause"]);
}

#[test]
fn slides_in_both_directions() {
    for (start, engage, forward, reverse, expected) in [
        ((40, 600), (40, 550), (40, 475), (40, 550), ["volume-up", "volume-down"]),
        ((1960, 600), (1960, 550), (1960, 475), (1960, 550), ["brightness-up", "brightness-down"]),
        ((1000, 30), (1050, 30), (1125, 30), (1050, 30), ["seek-forward", "seek-backward"]),
    ] {
        let got = frames(&mut recognizer(), &[
            (0.0, &[start]), (20.0, &[engage]), (40.0, &[forward]), (60.0, &[reverse]), (90.0, &[]),
        ]);
        assert_eq!(got, expected);
    }
}

#[test]
fn bottom_swipe_fires_only_on_release() {
    let mut g = recognizer();
    assert!(frames(&mut g, &[(0.0, &[(1000, 970)]), (50.0, &[(1150, 970)])]).is_empty());
    let got = frames(&mut g, &[(100.0, &[]), (400.0, &[(1000, 970)]), (450.0, &[(850, 970)]), (500.0, &[])]);
    assert_eq!(got, ["next", "previous"]);
}

#[test]
fn slide_and_return_or_click_cannot_become_tap() {
    let mut g = recognizer();
    let mut got = frames(&mut g, &[
        (0.0, &[(40, 500)]), (25.0, &[(40, 450)]), (50.0, &[(40, 500)]), (100.0, &[]),
        (500.0, &[(1000, 30)]), (525.0, &[(1060, 90)]), (550.0, &[(1000, 30)]), (600.0, &[]),
    ]);
    got.extend(frames(&mut g, &[(700.0, &[(40, 500)])]));
    let contacts = [((0, 0), (40, 500))].into_iter().collect();
    g.frame(750.0, &contacts, true, &mut |a| got.push(a));
    got.extend(frames(&mut g, &[(800.0, &[])]));
    assert!(got.is_empty(), "{got:?}");
}

#[test]
fn four_fingers_require_overlap_and_each_must_stay_in_center() {
    let center = [(500, 300), (600, 300), (700, 300), (800, 300)];
    let moved = [(500, 300), (600, 300), (700, 300), (800, 500)];
    let edge = [(500, 300), (600, 300), (700, 300), (800, 30)];
    let mut g = recognizer();
    let mut got = Vec::new();
    let first = center[..3].iter().enumerate().map(|(i, &p)| ((i, i as i32), p)).collect();
    g.frame(0.0, &first, false, &mut |a| got.push(a));
    let second = center[1..].iter().enumerate().map(|(i, &p)| ((i + 1, i as i32 + 1), p)).collect();
    g.frame(30.0, &second, false, &mut |a| got.push(a));
    g.frame(60.0, &Contacts::new(), false, &mut |a| got.push(a));
    got.extend(frames(&mut g, &[
        (0.0, &center[..3]), (50.0, &[]),
        (500.0, &center), (520.0, &moved), (550.0, &center), (600.0, &[]),
        (900.0, &edge), (950.0, &[]),
        (1200.0, &center), (1300.0, &[]),
        (1500.0, &center), (1590.0, &[]),
        (2200.0, &center), (2300.0, &[]),
    ]));
    assert_eq!(got, ["play-pause", "play-pause"]);
}

#[test]
fn slot_protocol_and_dropped_events() {
    let mut tracker = Tracker::new(5);
    let mut g = recognizer();
    let mut got = Vec::new();
    let mut emit = |a: &'static str| got.push(a);
    let mut feed = |t: &mut Tracker, g: &mut Gestures, now: f64, kind, code, value| {
        t.event(now, kind, code, value, g, &mut emit)
    };
    for (code, value) in [(ABS_MT_SLOT, 1), (ABS_MT_TRACKING_ID, 12), (ABS_MT_POSITION_X, 40), (ABS_MT_POSITION_Y, 500)] {
        feed(&mut tracker, &mut g, 0.0, EV_ABS, code, value);
    }
    feed(&mut tracker, &mut g, 0.0, EV_SYN, SYN_REPORT, 0);
    assert_eq!(tracker.contacts(), [((1, 12), (40, 500))].into_iter().collect());
    // Se pierden eventos: nada cuenta hasta el siguiente informe, que pide resincronizar.
    assert!(!feed(&mut tracker, &mut g, 1.0, EV_SYN, SYN_DROPPED, 0));
    assert!(!feed(&mut tracker, &mut g, 2.0, EV_ABS, ABS_MT_TRACKING_ID, -1));
    assert!(feed(&mut tracker, &mut g, 3.0, EV_SYN, SYN_REPORT, 0));
    assert_eq!(tracker.contacts().len(), 1);
    g.reset(true);
    // El contacto heredado no dispara nada; el siguiente toque sí.
    for (now, value) in [(10.0, None), (20.0, Some(-1)), (50.0, Some(13)), (90.0, Some(-1))] {
        if let Some(value) = value {
            feed(&mut tracker, &mut g, now, EV_ABS, ABS_MT_TRACKING_ID, value);
        }
        feed(&mut tracker, &mut g, now, EV_SYN, SYN_REPORT, 0);
    }
    assert_eq!(got, ["mute"]);
}

#[test]
fn only_the_physical_touchpad_is_found() {
    let dir = Folder::new();
    for (event, folder, name) in [
        ("event3", "virtual/input9", "ASCP1200:00 093A:3012 Touchpad"),
        ("event4", "platform/input1", "Otro Touchpad"),
        ("event7", "platform/input2", "ASCP1200:00 093A:3012 Touchpad"),
    ] {
        let device = dir.path(folder);
        std::fs::create_dir_all(&device).unwrap();
        std::fs::write(device.join("name"), name).unwrap();
        std::fs::create_dir_all(dir.path(&format!("sys/{event}"))).unwrap();
        std::os::unix::fs::symlink(&device, dir.path(&format!("sys/{event}/device"))).unwrap();
    }
    assert_eq!(find_touchpad(&dir.path("sys"), Path::new("/dev/input")), Some("/dev/input/event7".into()));
}

// ---------------------------------------------------------------- grabación

struct Bar(Child);

impl Drop for Bar {
    fn drop(&mut self) {
        sys::kill_and_wait(&mut self.0);
    }
}

fn record_setup() -> (Folder, Recording, Bar) {
    let dir = Folder::new();
    dir.script("hyprctl", r#"echo '[{"name":"eDP-1","focused":true}]'"#);
    dir.script("python3", "shift 2; printf '%s|' \"$@\" > \"$T/notice.tmp\"; mv \"$T/notice.tmp\" \"$T/notice\"");
    dir.script(
        "gpu-screen-recorder",
        r#"printf '%s ' "$@" > "$T/argv"
while [ $# -gt 1 ]; do shift; done
trap 'exit 0' INT
[ -e "$T/empty" ] && : > "$1" || printf video > "$1"
: > "$T/ready"
while :; do [ -e "$T/fail" ] && exit 1; sleep 0.02; done"#,
    );
    dir.script("slurp", "echo '-1920,20 800x600'");
    let bar = Command::new("sleep").arg("30").spawn().unwrap();
    let mut recording = Recording::new(dir.env());
    recording.set_bar(sys::pidfd(bar.id() as i32).unwrap());
    (dir, recording, Bar(bar))
}

fn started(dir: &Folder) {
    wait_for(|| dir.path("ready").exists());
    std::fs::remove_file(dir.path("ready")).unwrap();
}

fn state(dir: &Folder) -> json::Value {
    json::parse(&dir.read(recording::STATE)).unwrap()
}

fn text<'a>(value: &'a json::Value, key: &str) -> Option<&'a str> {
    value.get(key).and_then(|v| v.as_str())
}

fn notice(dir: &Folder) -> Vec<String> {
    wait_for(|| dir.path("notice").exists());
    let parts = dir.read("notice").split('|').map(String::from).collect();
    std::fs::remove_file(dir.path("notice")).unwrap();
    parts
}

#[test]
fn requires_bar_and_record_directory() {
    let (dir, _, _bar) = record_setup();
    let mut env = dir.env();
    let mut recording = Recording::new(env.clone());
    assert!(recording.handle(&["toggle"]).unwrap_err().contains("barra"));
    assert_eq!(state(&dir).get("active"), Some(&json::Value::Bool(false)));
    env.remove("MNTG_RECORD_DIR");
    let mut recording = Recording::new(env);
    let bar = Command::new("sleep").arg("30").spawn().unwrap();
    recording.set_bar(sys::pidfd(bar.id() as i32).unwrap());
    let _bar = Bar(bar);
    assert!(recording.handle(&["toggle"]).unwrap_err().contains("directorio"));
    assert_eq!(notice(&dir)[1], "La grabación falló");
    assert!(recording.handle(&["otra"]).unwrap_err().contains("inválida"));
}

#[test]
fn monitor_capture_is_silent_and_published_on_stop() {
    let (dir, mut recording, _bar) = record_setup();
    recording.handle(&["toggle"]).unwrap();
    started(&dir);
    let argv = dir.read("argv");
    assert!(argv.starts_with("-w eDP-1 -c mp4 -o ") && !argv.contains(" -a "), "{argv}");
    let now = state(&dir);
    assert_eq!(now.get("active"), Some(&json::Value::Bool(true)));
    assert!(matches!(now.get("started"), Some(json::Value::Number(_))));
    let output = PathBuf::from(text(&now, "output").unwrap());
    assert!(!output.exists());
    recording.handle(&["stop"]).unwrap();
    assert_eq!(std::fs::read(&output).unwrap(), b"video");
    let done = state(&dir);
    assert_eq!(done.get("started"), Some(&json::Value::Null));
    assert_eq!(done.get("error"), Some(&json::Value::Null));
    let sent = notice(&dir);
    let folder = dir.0.to_string_lossy();
    let output = output.to_string_lossy();
    assert_eq!(sent[..6], ["notice", "Grabación guardada", &output, &folder, "", &output]);
}

#[test]
fn settings_folder_only_replaces_the_default_one() {
    let (dir, _, bar) = record_setup();
    std::fs::create_dir_all(dir.path("config/mntg")).unwrap();
    let chosen = dir.path("elegida");
    std::fs::write(
        dir.path("config/mntg/capture.json"),
        format!("{{\"recordDir\": {}, \"notify\": false}}", json::quote(&chosen.to_string_lossy())),
    )
    .unwrap();
    let mut env = dir.env();
    env.insert("XDG_CONFIG_HOME".into(), dir.path("config").to_string_lossy().into_owned());
    let mut recording = Recording::new(env.clone());
    assert_eq!(recording.directory().unwrap(), dir.0.to_string_lossy());
    env.insert("MNTG_RECORD_DIR_DEFAULT".into(), dir.0.to_string_lossy().into_owned());
    recording = Recording::new(env);
    recording.set_bar(sys::pidfd(bar.0.id() as i32).unwrap());
    recording.handle(&["toggle"]).unwrap();
    started(&dir);
    recording.handle(&["stop"]).unwrap();
    assert_eq!(Path::new(text(&state(&dir), "output").unwrap()).parent().unwrap(), chosen);
    assert!(!dir.path("notice").exists());
}

#[test]
fn audio_opt_in_and_loss_of_bar_stops_recording() {
    let (dir, mut recording, mut bar) = record_setup();
    recording.handle(&["toggle-audio"]).unwrap();
    started(&dir);
    assert!(dir.read("argv").contains("-a default_output"));
    sys::kill_and_wait(&mut bar.0);
    recording.tick();
    assert_eq!(recording.phase, Phase::Idle);
    assert!(recording.error.is_none() && recording.output.as_ref().unwrap().is_file());
}

#[test]
fn region_starts_after_selection_and_cancel_is_silent() {
    let (dir, mut recording, _bar) = record_setup();
    recording.handle(&["toggle-region"]).unwrap();
    assert_eq!(text(&state(&dir), "phase"), Some("selecting"));
    assert_eq!(state(&dir).get("started"), Some(&json::Value::Null));
    wait_for(|| {
        recording.tick();
        recording.phase == Phase::Recording
    });
    started(&dir);
    assert!(dir.read("argv").starts_with("-w region -region 800x600+-1920+20 "));
    recording.handle(&["toggle"]).unwrap();
    notice(&dir);
    dir.script("slurp", "exit 1");
    recording.handle(&["toggle-region"]).unwrap();
    wait_for(|| {
        recording.tick();
        recording.phase == Phase::Idle
    });
    assert!(recording.error.is_none() && !dir.path("ready").exists() && !dir.path("notice").exists());
}

#[test]
fn failure_keeps_the_incomplete_file_visible() {
    let (dir, mut recording, _bar) = record_setup();
    recording.handle(&["toggle"]).unwrap();
    started(&dir);
    std::fs::write(dir.path("fail"), "").unwrap();
    wait_for(|| {
        recording.tick();
        recording.phase == Phase::Idle
    });
    let output = recording.output.clone().unwrap();
    assert!(output.to_string_lossy().ends_with("(incompleta).mp4"));
    assert_eq!(std::fs::read(&output).unwrap(), b"video");
    let error = recording.error.clone().unwrap();
    assert!(error.contains("(1)") && error.contains(&*output.to_string_lossy()));
    assert_eq!(notice(&dir)[1], "Grabación incompleta");
}

#[test]
fn empty_file_is_removed_and_rename_failure_keeps_partial() {
    let (dir, mut recording, _bar) = record_setup();
    std::fs::write(dir.path("empty"), "").unwrap();
    recording.handle(&["toggle"]).unwrap();
    started(&dir);
    recording.handle(&["stop"]).unwrap();
    assert!(recording.output.is_none() && recording.error.clone().unwrap().contains("vacío"));
    assert!(!std::fs::read_dir(&dir.0).unwrap().any(|e| e.unwrap().path().extension() == Some("partial".as_ref())));
    notice(&dir);

    std::fs::remove_file(dir.path("empty")).unwrap();
    recording.handle(&["toggle"]).unwrap();
    started(&dir);
    use std::os::unix::fs::PermissionsExt;
    std::fs::set_permissions(&dir.0, std::fs::Permissions::from_mode(0o500)).unwrap();
    recording.handle(&["stop"]).unwrap();
    std::fs::set_permissions(&dir.0, std::fs::Permissions::from_mode(0o700)).unwrap();
    let kept = recording.output.clone().unwrap();
    assert!(kept.to_string_lossy().ends_with(".partial"));
    assert_eq!(std::fs::read(&kept).unwrap(), b"video");
    assert!(recording.error.clone().unwrap().contains("No se pudo renombrar"));
}

#[test]
fn shutdown_kills_a_stuck_recorder_and_keeps_output() {
    let (dir, mut recording, _bar) = record_setup();
    dir.script(
        "gpu-screen-recorder",
        "while [ $# -gt 1 ]; do shift; done; trap '' INT; printf video > \"$1\"; : > \"$T/ready\"; exec sleep 30",
    );
    recording.handle(&["toggle"]).unwrap();
    started(&dir);
    recording.stop();
    assert_eq!(std::fs::read(recording.output.clone().unwrap()).unwrap(), b"video");
    assert!(recording.error.clone().unwrap().contains("plazo"));
}

#[test]
fn names_and_regions() {
    let name = recording::recording_name();
    let parts: Vec<&str> = name.split(' ').collect();
    assert_eq!((parts[0], parts[1].len(), parts[2].len(), parts[3].len()), ("Grabación", 10, 8, 32));
    assert_ne!(name, recording::recording_name());
    assert_eq!(recording::region_arg("0,-5 1x20\n").unwrap(), "1x20+0+-5");
    for bad in ["", "1,2 0x5", "1,2 5x05", "a,2 5x5", "1,2,5x5", "1,2 5x5 x"] {
        assert!(recording::region_arg(bad).is_err(), "{bad}");
    }
}

// ---------------------------------------------------------------- auxiliares

#[test]
fn filters_classes_addresses_and_events() {
    let v = json::parse(r#"[{"name":"eDP-1","width":1920,"disabled":false}]"#).unwrap();
    assert_eq!(v.as_array().unwrap()[0].get("width").unwrap().as_i64(), Some(1920));
    assert_eq!(json::parse(&json::quote("a\"b\n\u{1}ñ")).unwrap().as_str(), Some("a\"b\n\u{1}ñ"));
    assert!(audio::is_ruled_class("mpv"));
    assert!(audio::is_ruled_class("sekiro.exe"));
    assert!(audio::is_ruled_class("Proton-Experimental"));
    assert!(!audio::is_ruled_class("firefox"));
    assert!(audio::is_valid_address("0x55ef05b4f850"));
    assert!(!audio::is_valid_address("0x123; rm -rf /"));
    assert!(monitor::is_monitor_event("monitoradded>>HDMI-A-1\n"));
    assert!(!monitor::is_monitor_event("workspace>>2\n"));
    assert!(audio::is_audio_stream_event("Event 'new' on sink-input #42\n"));
    assert!(!audio::is_audio_stream_event("Event 'change' on card #1\n"));
}

#[test]
fn run_enforces_the_time_limit() {
    let started = Instant::now();
    let error = sys::run(Command::new("sleep").arg("5"), Duration::from_millis(100)).unwrap_err();
    assert!(error.contains("plazo") && started.elapsed() < Duration::from_secs(2));
}
