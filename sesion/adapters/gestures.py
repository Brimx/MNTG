#!/usr/bin/python3
"""Gestos de borde y tap de cuatro dedos del touchpad físico ASCP1200."""

import os
from pathlib import Path
from queue import Queue, Full
import subprocess
import sys
from threading import Thread
import time

# Al ejecutarse como adaptador/gestures.py, la raíz de sesión debe estar en sys.path.
sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from actions import perform  # noqa: E402

import libevdev  # noqa: E402

EDGE = 0.05
STEP = 75
TAP_MAX_MS = 200
TAP4_MAX_MS = 600
MOVE_TOL = 0.04
DEBOUNCE_TAP_MS = 300
DEBOUNCE_TAP4_MS = 800
BOTTOM_SWIPE_PX = 150
SLIDE_DEADZONE = 40
DIR_RATIO = 2
TR = libevdev.EV_ABS.ABS_MT_TRACKING_ID
X = libevdev.EV_ABS.ABS_MT_POSITION_X
Y = libevdev.EV_ABS.ABS_MT_POSITION_Y
TAPS = {"left": "mute", "top": "overview", "bottom": "play-pause"}
SLIDES = {
    "left": ("volume-up", "volume-down"),
    "right": ("brightness-up", "brightness-down"),
    "top": ("seek-backward", "seek-forward"),
}


def log(message):
    print(message, file=sys.stderr, flush=True)


def active_tty():
    try:
        return Path("/sys/class/tty/tty0/active").read_text().strip() == os.environ["MNTG_TTY"]
    except (KeyError, OSError):
        return False


def dispatcher():
    # Un único consumidor mantiene el orden sin bloquear la lectura de libevdev.
    pending = Queue(maxsize=12)

    def consume():
        while True:
            when, action = pending.get()
            if time.monotonic() - when > .6 or not active_tty():
                continue
            try:
                perform(action)
            except (KeyError, ValueError, OSError, subprocess.SubprocessError) as error:
                log(f"Falló {action}: {type(error).__name__}")

    def enqueue(action):
        if not active_tty():
            return
        try:
            pending.put_nowait((time.monotonic(), action))
        except Full:
            pass

    Thread(target=consume, daemon=True).start()
    return enqueue


class Touch:
    def __init__(self, position):
        self.origin = position
        self.dx = self.dy = self.max_dx = self.max_dy = 0

    def move(self, position):
        self.dx = position[0] - self.origin[0]
        self.dy = position[1] - self.origin[1]
        self.max_dx = max(self.max_dx, abs(self.dx))
        self.max_dy = max(self.max_dy, abs(self.dy))


class Gestures:
    def __init__(self, bounds, emit, *, active=False):
        self.xmin, self.xmax, self.ymin, self.ymax = bounds
        self.width = self.xmax - self.xmin
        self.height = self.ymax - self.ymin
        self.emit = emit
        self.last_tap = self.last_tap4 = float("-inf")
        self.reset(active)

    def reset(self, active):
        self.blocked = active
        self.touches = {}
        self.peak = 0
        self.started = 0
        self.slide_ok = True
        self.slide_position = None

    def zone(self, position):
        x, y = position
        nx = (x - self.xmin) / self.width
        ny = (y - self.ymin) / self.height
        if nx < EDGE:
            return "left"
        if nx > 1 - EDGE:
            return "right"
        if ny < EDGE:
            return "top"
        if ny > 1 - EDGE:
            return "bottom"
        return None

    def frame(self, now, contacts, *, click=False):
        if click:
            self.reset(bool(contacts))
            return
        if not contacts:
            if self.touches:
                self.release(now)
            self.reset(False)
            return
        if self.blocked:
            return
        if not self.touches:
            self.started = now
        self.peak = max(self.peak, len(contacts))
        for key, position in contacts.items():
            if key not in self.touches:
                self.touches[key] = Touch(position)
            self.touches[key].move(position)
        if len(self.touches) == 1:
            touch = next(iter(self.touches.values()))
            self.slide(touch, self.zone(touch.origin))

    def slide(self, touch, zone):
        if not self.slide_ok or zone not in SLIDES:
            return
        primary, secondary = (touch.dx, touch.dy) if zone == "top" else (touch.dy, touch.dx)
        if abs(secondary) > 20 and abs(secondary) * DIR_RATIO > abs(primary):
            self.slide_ok = False
            return
        if self.slide_position is None:
            if abs(primary) >= SLIDE_DEADZONE:
                self.slide_position = primary
            return
        negative, positive = SLIDES[zone]
        while primary - self.slide_position <= -STEP:
            self.emit(negative)
            self.slide_position -= STEP
        while primary - self.slide_position >= STEP:
            self.emit(positive)
            self.slide_position += STEP

    def release(self, now):
        elapsed = now - self.started
        if len(self.touches) == 1:
            touch = next(iter(self.touches.values()))
            zone = self.zone(touch.origin)
            if (zone == "bottom" and abs(touch.dx) >= BOTTOM_SWIPE_PX
                    and abs(touch.dx) >= DIR_RATIO * abs(touch.dy)):
                self.emit("next" if touch.dx > 0 else "previous")
            elif (zone in TAPS and elapsed < TAP_MAX_MS and self.slide_position is None
                  and self.is_tap(touch) and now - self.last_tap > DEBOUNCE_TAP_MS):
                self.last_tap = now
                self.emit(TAPS[zone])
        elif (self.peak == len(self.touches) == 4 and elapsed < TAP4_MAX_MS
              and now - self.last_tap4 > DEBOUNCE_TAP4_MS
              and all(self.zone(touch.origin) is None and self.is_tap(touch)
                      for touch in self.touches.values())):
            self.last_tap4 = now
            self.emit("play-pause")

    def is_tap(self, touch):
        return max(touch.max_dx / self.width, touch.max_dy / self.height) < MOVE_TOL


def find_touchpad():
    for event in sorted(Path("/sys/class/input").glob("event*")):
        try:
            device = (event / "device").resolve(strict=True)
            name = (device / "name").read_text().strip().casefold()
        except OSError:
            continue
        if (name.startswith("ascp1200:") and name.endswith(" touchpad")
                and "virtual" not in device.parts):
            return Path("/dev/input") / event.name
    return None


def available():
    return find_touchpad() is not None


def contacts_of(device):
    contacts = {}
    for index, slot in enumerate(device.slots):
        tracking = slot[TR]
        if tracking >= 0:
            contacts[index, tracking] = slot[X], slot[Y]
    return contacts


def read_device(device, gestures):
    while True:
        try:
            for event in device.events():
                if event.matches(libevdev.EV_SYN.SYN_REPORT):
                    now = event.sec * 1000 + event.usec / 1000
                    click = bool(device.value[libevdev.EV_KEY.BTN_LEFT])
                    gestures.frame(now, contacts_of(device), click=click)
            return
        except libevdev.device.EventsDroppedException:
            for _ in device.sync():
                pass
            gestures.reset(bool(contacts_of(device)))


def main():
    send_action = dispatcher()
    while True:
        path = find_touchpad()
        if path is None:
            log("Sin touchpad físico ASCP1200, reintento en 3 s")
            time.sleep(3)
            continue
        try:
            with path.open("rb") as fd:
                device = libevdev.Device(fd)
                ax, ay = device.absinfo[X], device.absinfo[Y]
                if (not device.num_slots or not device.has(TR) or ax is None or ay is None
                        or ax.maximum <= ax.minimum or ay.maximum <= ay.minimum):
                    raise OSError("Ejes multitáctiles o slots no disponibles")
                bounds = ax.minimum, ax.maximum, ay.minimum, ay.maximum
                gestures = Gestures(bounds, send_action, active=bool(contacts_of(device)))
                read_device(device, gestures)
        except OSError as error:
            log(f"{path}: {error}")
        time.sleep(2)


if __name__ == "__main__":
    main()
