//! Gestos de borde y tap de cuatro dedos del touchpad físico ASCP1200.
//! Mismo reconocedor y constantes que `sesion/adapters/gestures.py`.

use std::collections::BTreeMap;
use std::ffi::CString;
use std::fs::File;
use std::io::{self, Read};
use std::os::fd::{AsRawFd, FromRawFd, OwnedFd};
use std::os::unix::ffi::OsStrExt;
use std::os::unix::fs::OpenOptionsExt;
use std::path::{Path, PathBuf};
use std::sync::mpsc::{sync_channel, SyncSender};
use std::time::{Duration, Instant};

use crate::actions;
use crate::sys::{self, Env, Event};

const EDGE: f64 = 0.05;
const STEP: i64 = 75;
const TAP_MAX_MS: f64 = 200.0;
const TAP4_MAX_MS: f64 = 600.0;
const MOVE_TOL: f64 = 0.04;
const DEBOUNCE_TAP_MS: f64 = 300.0;
const DEBOUNCE_TAP4_MS: f64 = 800.0;
const BOTTOM_SWIPE_PX: i64 = 150;
const SLIDE_DEADZONE: i64 = 40;
const DIR_RATIO: i64 = 2;

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Zone {
    Left,
    Right,
    Top,
    Bottom,
}

pub type Position = (i64, i64);
/// Contactos vivos, identificados por (slot, tracking id).
pub type Contacts = BTreeMap<(usize, i32), Position>;

struct Touch {
    origin: Position,
    dx: i64,
    dy: i64,
    max_dx: i64,
    max_dy: i64,
}

impl Touch {
    fn new(origin: Position) -> Self {
        Self { origin, dx: 0, dy: 0, max_dx: 0, max_dy: 0 }
    }

    fn moved(&mut self, position: Position) {
        self.dx = position.0 - self.origin.0;
        self.dy = position.1 - self.origin.1;
        self.max_dx = self.max_dx.max(self.dx.abs());
        self.max_dy = self.max_dy.max(self.dy.abs());
    }
}

pub struct Gestures {
    xmin: i64,
    ymin: i64,
    width: f64,
    height: f64,
    last_tap: f64,
    last_tap4: f64,
    blocked: bool,
    touches: BTreeMap<(usize, i32), Touch>,
    peak: usize,
    started: f64,
    slide_ok: bool,
    slide_position: Option<i64>,
}

impl Gestures {
    pub fn new(bounds: (i64, i64, i64, i64), active: bool) -> Self {
        let (xmin, xmax, ymin, ymax) = bounds;
        let mut gestures = Self {
            xmin,
            ymin,
            width: (xmax - xmin) as f64,
            height: (ymax - ymin) as f64,
            last_tap: f64::NEG_INFINITY,
            last_tap4: f64::NEG_INFINITY,
            blocked: false,
            touches: BTreeMap::new(),
            peak: 0,
            started: 0.0,
            slide_ok: true,
            slide_position: None,
        };
        gestures.reset(active);
        gestures
    }

    pub fn reset(&mut self, active: bool) {
        self.blocked = active;
        self.touches.clear();
        self.peak = 0;
        self.started = 0.0;
        self.slide_ok = true;
        self.slide_position = None;
    }

    fn zone(&self, position: Position) -> Option<Zone> {
        let nx = (position.0 - self.xmin) as f64 / self.width;
        let ny = (position.1 - self.ymin) as f64 / self.height;
        if nx < EDGE {
            Some(Zone::Left)
        } else if nx > 1.0 - EDGE {
            Some(Zone::Right)
        } else if ny < EDGE {
            Some(Zone::Top)
        } else if ny > 1.0 - EDGE {
            Some(Zone::Bottom)
        } else {
            None
        }
    }

    pub fn frame(&mut self, now: f64, contacts: &Contacts, click: bool, emit: &mut dyn FnMut(&'static str)) {
        if click {
            self.reset(!contacts.is_empty());
            return;
        }
        if contacts.is_empty() {
            if !self.touches.is_empty() {
                self.release(now, emit);
            }
            self.reset(false);
            return;
        }
        if self.blocked {
            return;
        }
        if self.touches.is_empty() {
            self.started = now;
        }
        self.peak = self.peak.max(contacts.len());
        for (&key, &position) in contacts {
            self.touches.entry(key).or_insert_with(|| Touch::new(position)).moved(position);
        }
        if self.touches.len() == 1 {
            self.slide(emit);
        }
    }

    fn slide(&mut self, emit: &mut dyn FnMut(&'static str)) {
        let Some(touch) = self.touches.values().next() else { return };
        let zone = self.zone(touch.origin);
        let (negative, positive) = match zone {
            Some(Zone::Left) => ("volume-up", "volume-down"),
            Some(Zone::Right) => ("brightness-up", "brightness-down"),
            Some(Zone::Top) => ("seek-backward", "seek-forward"),
            _ => return,
        };
        if !self.slide_ok {
            return;
        }
        let (primary, secondary) = if zone == Some(Zone::Top) {
            (touch.dx, touch.dy)
        } else {
            (touch.dy, touch.dx)
        };
        if secondary.abs() > 20 && secondary.abs() * DIR_RATIO > primary.abs() {
            self.slide_ok = false;
            return;
        }
        let Some(mut position) = self.slide_position else {
            if primary.abs() >= SLIDE_DEADZONE {
                self.slide_position = Some(primary);
            }
            return;
        };
        while primary - position <= -STEP {
            emit(negative);
            position -= STEP;
        }
        while primary - position >= STEP {
            emit(positive);
            position += STEP;
        }
        self.slide_position = Some(position);
    }

    fn release(&mut self, now: f64, emit: &mut dyn FnMut(&'static str)) {
        let elapsed = now - self.started;
        if self.touches.len() == 1 {
            let Some(touch) = self.touches.values().next() else { return };
            let zone = self.zone(touch.origin);
            let tap = match zone {
                Some(Zone::Left) => Some("mute"),
                Some(Zone::Top) => Some("overview"),
                Some(Zone::Bottom) => Some("play-pause"),
                _ => None,
            };
            if zone == Some(Zone::Bottom)
                && touch.dx.abs() >= BOTTOM_SWIPE_PX
                && touch.dx.abs() >= DIR_RATIO * touch.dy.abs()
            {
                emit(if touch.dx > 0 { "next" } else { "previous" });
            } else if let Some(action) = tap {
                if elapsed < TAP_MAX_MS
                    && self.slide_position.is_none()
                    && self.is_tap(touch)
                    && now - self.last_tap > DEBOUNCE_TAP_MS
                {
                    self.last_tap = now;
                    emit(action);
                }
            }
        } else if self.peak == 4
            && self.touches.len() == 4
            && elapsed < TAP4_MAX_MS
            && now - self.last_tap4 > DEBOUNCE_TAP4_MS
            && self.touches.values().all(|t| self.zone(t.origin).is_none() && self.is_tap(t))
        {
            self.last_tap4 = now;
            emit("play-pause");
        }
    }

    fn is_tap(&self, touch: &Touch) -> bool {
        (touch.max_dx as f64 / self.width).max(touch.max_dy as f64 / self.height) < MOVE_TOL
    }
}

pub const EV_SYN: u16 = 0;
pub const EV_KEY: u16 = 1;
pub const EV_ABS: u16 = 3;
pub const SYN_REPORT: u16 = 0;
pub const SYN_DROPPED: u16 = 3;
pub const BTN_LEFT: u16 = 0x110;
pub const ABS_MT_SLOT: u16 = 0x2f;
pub const ABS_MT_POSITION_X: u16 = 0x35;
pub const ABS_MT_POSITION_Y: u16 = 0x36;
pub const ABS_MT_TRACKING_ID: u16 = 0x39;

#[derive(Clone, Copy)]
pub struct Slot {
    pub tracking: i32,
    pub x: i32,
    pub y: i32,
}

impl Default for Slot {
    fn default() -> Self {
        Self { tracking: -1, x: 0, y: 0 }
    }
}

/// Estado del protocolo multitáctil tipo B, reconstruido evento a evento.
pub struct Tracker {
    pub slots: Vec<Slot>,
    pub current: usize,
    pub click: bool,
    dropped: bool,
}

impl Tracker {
    pub fn new(count: usize) -> Self {
        Self { slots: vec![Slot::default(); count], current: 0, click: false, dropped: false }
    }

    pub fn contacts(&self) -> Contacts {
        self.slots
            .iter()
            .enumerate()
            .filter(|(_, s)| s.tracking >= 0)
            .map(|(i, s)| ((i, s.tracking), (s.x as i64, s.y as i64)))
            .collect()
    }

    /// Procesa un evento. `true`: el núcleo perdió eventos y hay que resincronizar.
    pub fn event(
        &mut self,
        now: f64,
        kind: u16,
        code: u16,
        value: i32,
        gestures: &mut Gestures,
        emit: &mut dyn FnMut(&'static str),
    ) -> bool {
        if self.dropped {
            // Tras SYN_DROPPED todo es incompleto hasta el siguiente SYN_REPORT.
            if kind == EV_SYN && code == SYN_REPORT {
                self.dropped = false;
                return true;
            }
            return false;
        }
        match (kind, code) {
            (EV_SYN, SYN_DROPPED) => self.dropped = true,
            (EV_SYN, SYN_REPORT) => gestures.frame(now, &self.contacts(), self.click, emit),
            (EV_KEY, BTN_LEFT) => self.click = value != 0,
            (EV_ABS, ABS_MT_SLOT) => self.current = value.max(0) as usize,
            (EV_ABS, _) => {
                if let Some(slot) = self.slots.get_mut(self.current) {
                    match code {
                        ABS_MT_TRACKING_ID => slot.tracking = value,
                        ABS_MT_POSITION_X => slot.x = value,
                        ABS_MT_POSITION_Y => slot.y = value,
                        _ => {}
                    }
                }
            }
            _ => {}
        }
        false
    }
}

#[repr(C)]
#[derive(Default)]
struct AbsInfo {
    value: i32,
    minimum: i32,
    maximum: i32,
    fuzz: i32,
    flat: i32,
    resolution: i32,
}

const fn ioc_read(number: u64, size: usize) -> libc::c_ulong {
    ((2u64 << 30) | ((size as u64) << 16) | ((b'E' as u64) << 8) | number) as libc::c_ulong
}

fn ioctl<T: ?Sized>(file: &File, request: libc::c_ulong, data: &mut T) -> io::Result<()> {
    let pointer = (data as *mut T).cast::<u8>();
    if unsafe { libc::ioctl(file.as_raw_fd(), request as _, pointer) } < 0 {
        return Err(io::Error::last_os_error());
    }
    Ok(())
}

fn absinfo(file: &File, code: u16) -> io::Result<AbsInfo> {
    let mut info = AbsInfo::default();
    ioctl(file, ioc_read(0x40 + code as u64, std::mem::size_of::<AbsInfo>()), &mut info)?;
    Ok(info)
}

/// Lee del núcleo el estado completo: slots, posiciones y botón.
fn synchronize(file: &File, tracker: &mut Tracker) -> io::Result<()> {
    let count = tracker.slots.len();
    for code in [ABS_MT_TRACKING_ID, ABS_MT_POSITION_X, ABS_MT_POSITION_Y] {
        let mut request = vec![0i32; count + 1];
        request[0] = code as i32;
        let size = request.len() * 4;
        ioctl(file, ioc_read(0x0a, size), request.as_mut_slice())?;
        for (slot, &value) in tracker.slots.iter_mut().zip(&request[1..]) {
            match code {
                ABS_MT_TRACKING_ID => slot.tracking = value,
                ABS_MT_POSITION_X => slot.x = value,
                _ => slot.y = value,
            }
        }
    }
    tracker.current = absinfo(file, ABS_MT_SLOT)?.value.max(0) as usize;
    let mut keys = [0u8; 96];
    ioctl(file, ioc_read(0x18, keys.len()), &mut keys)?;
    tracker.click = keys[BTN_LEFT as usize / 8] & (1 << (BTN_LEFT % 8)) != 0;
    Ok(())
}

fn input_roots(env: &Env) -> (PathBuf, PathBuf) {
    let test = sys::get(env, "MNTG_TEST_INPUT");
    if !sys::get(env, "MNTG_TEST").is_empty() && !test.is_empty() {
        return (Path::new(test).join("sys"), Path::new(test).join("dev"));
    }
    ("/sys/class/input".into(), "/dev/input".into())
}

pub fn find_touchpad(sysfs: &Path, dev: &Path) -> Option<PathBuf> {
    let mut events: Vec<_> = std::fs::read_dir(sysfs)
        .ok()?
        .filter_map(|e| e.ok())
        .map(|e| e.file_name())
        .filter(|n| n.as_bytes().starts_with(b"event"))
        .collect();
    events.sort();
    events.into_iter().find_map(|event| {
        let device = sysfs.join(&event).join("device").canonicalize().ok()?;
        let name = std::fs::read_to_string(device.join("name")).ok()?.trim().to_lowercase();
        (name.starts_with("ascp1200:")
            && name.ends_with(" touchpad")
            && !device.components().any(|c| c.as_os_str() == "virtual"))
        .then(|| dev.join(&event))
    })
}

fn active_tty(env: &Env) -> bool {
    let expected = sys::get(env, "MNTG_TTY");
    !expected.is_empty()
        && std::fs::read_to_string("/sys/class/tty/tty0/active").is_ok_and(|tty| tty.trim() == expected)
}

/// Un único consumidor mantiene el orden sin bloquear la lectura del dispositivo.
fn dispatcher(env: Env) -> SyncSender<(Instant, &'static str)> {
    let (sender, receiver) = sync_channel::<(Instant, &'static str)>(12);
    std::thread::spawn(move || {
        for (when, action) in receiver {
            if when.elapsed() > Duration::from_millis(600) || !active_tty(&env) {
                continue;
            }
            if let Err(e) = actions::perform(&env, action) {
                eprintln!("Falló {action}: {e}");
            }
        }
    });
    sender
}

/// Espera a que aparezca o cambie un nodo de entrada, sin sondear.
fn wait_for_device(dev: &Path, stop: &Event) {
    let watch = CString::new(dev.as_os_str().as_bytes()).ok().and_then(|path| unsafe {
        let fd = libc::inotify_init1(libc::IN_CLOEXEC);
        if fd < 0 {
            return None;
        }
        let owned = OwnedFd::from_raw_fd(fd);
        (libc::inotify_add_watch(fd, path.as_ptr(), libc::IN_CREATE | libc::IN_ATTRIB) >= 0).then_some(owned)
    });
    match watch {
        Some(fd) => {
            let _ = sys::poll(&[stop.fd(), fd.as_raw_fd()], None);
            // udev ajusta permisos justo después de crear el nodo.
            stop.wait(Duration::from_millis(300));
        }
        None => {
            stop.wait(Duration::from_secs(3));
        }
    }
}

fn read_device(env: &Env, path: &Path, stop: &Event, send: &SyncSender<(Instant, &'static str)>) -> io::Result<()> {
    let mut file = std::fs::OpenOptions::new()
        .read(true)
        .custom_flags(libc::O_NONBLOCK)
        .open(path)?;
    let slots = absinfo(&file, ABS_MT_SLOT)?;
    let (x, y) = (absinfo(&file, ABS_MT_POSITION_X)?, absinfo(&file, ABS_MT_POSITION_Y)?);
    if slots.maximum < 0 || slots.maximum > 63 || x.maximum <= x.minimum || y.maximum <= y.minimum {
        return Err(io::Error::other("Ejes multitáctiles o slots no disponibles"));
    }
    let mut tracker = Tracker::new(slots.maximum as usize + 1);
    synchronize(&file, &mut tracker)?;
    let bounds = (x.minimum as i64, x.maximum as i64, y.minimum as i64, y.maximum as i64);
    let mut gestures = Gestures::new(bounds, !tracker.contacts().is_empty());
    let mut emit = |action: &'static str| {
        if active_tty(env) {
            let _ = send.try_send((Instant::now(), action));
        }
    };
    let size = std::mem::size_of::<libc::input_event>();
    let mut buffer = vec![0u8; size * 64];
    loop {
        let ready = sys::poll(&[stop.fd(), file.as_raw_fd()], None)?;
        if ready[0] {
            return Ok(());
        }
        let n = match file.read(&mut buffer) {
            Ok(0) => return Err(io::Error::other("Dispositivo cerrado")),
            Ok(n) => n,
            Err(e) if e.kind() == io::ErrorKind::WouldBlock => continue,
            Err(e) => return Err(e),
        };
        for raw in buffer[..n].chunks_exact(size) {
            // input_event es un registro plano sin punteros.
            let event: libc::input_event = unsafe { std::ptr::read_unaligned(raw.as_ptr().cast()) };
            let now = event.time.tv_sec as f64 * 1000.0 + event.time.tv_usec as f64 / 1000.0;
            if tracker.event(now, event.type_, event.code, event.value, &mut gestures, &mut emit) {
                // Descarta lo encolado y toma el estado actual del núcleo.
                while matches!(file.read(&mut vec![0u8; size * 64]), Ok(n) if n > 0) {}
                synchronize(&file, &mut tracker)?;
                gestures.reset(!tracker.contacts().is_empty());
                break;
            }
        }
    }
}

pub fn run(env: &Env, stop: &Event) -> Result<(), String> {
    let send = dispatcher(env.clone());
    let (sysfs, dev) = input_roots(env);
    let mut announced = false;
    while !stop.is_set() {
        let Some(path) = find_touchpad(&sysfs, &dev) else {
            if !announced {
                eprintln!("Sin touchpad físico ASCP1200, a la espera");
                announced = true;
            }
            wait_for_device(&dev, stop);
            continue;
        };
        announced = false;
        if let Err(e) = read_device(env, &path, stop, &send) {
            eprintln!("{}: {e}", path.display());
            stop.wait(Duration::from_secs(2));
        }
    }
    Ok(())
}
