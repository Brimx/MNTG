//! `org.freedesktop.ScreenSaver` de hypridle: la cookie vive ligada a esta conexión.

use std::os::fd::AsRawFd;
use std::time::Duration;

use rustbus::connection::{ll_conn::force_finish_on_error, Timeout};
use rustbus::message_builder::{MarshalledMessage, MessageType};
use rustbus::{MessageBuilder, RpcConn};

const SCREENSAVER: &str = "org.freedesktop.ScreenSaver";
const SCREENSAVER_PATH: &str = "/org/freedesktop/ScreenSaver";
const BUS: &str = "org.freedesktop.DBus";
const BUS_PATH: &str = "/org/freedesktop/DBus";
const NO_AUTO_START: u8 = 0x2;
const LIMIT: Timeout = Timeout::Duration(Duration::from_millis(800));

fn text<E: std::fmt::Debug>(error: E) -> String {
    format!("D-Bus: {error:?}")
}

fn message(destination: &str, path: &str, interface: &str, member: &str) -> MarshalledMessage {
    let mut msg = MessageBuilder::new()
        .call(member)
        .on(path)
        .with_interface(interface)
        .at(destination)
        .build();
    msg.flags |= NO_AUTO_START;
    msg
}

pub struct ScreenSaver {
    bus: RpcConn,
    pid: u32,
    owner: Option<String>,
    pub cookie: Option<u32>,
}

impl ScreenSaver {
    /// Usa `DBUS_SESSION_BUS_ADDRESS`, que el daemon ya ha validado.
    pub fn connect(pid: u32) -> Result<Self, String> {
        let bus = RpcConn::session_conn(LIMIT).map_err(text)?;
        // rustbus abre el socket sin CLOEXEC: hyprlock no debe heredar esta conexión.
        for fd in [bus.conn().send.as_raw_fd(), bus.conn().recv.as_raw_fd()] {
            if unsafe { libc::fcntl(fd, libc::F_SETFD, libc::FD_CLOEXEC) } < 0 {
                return Err("D-Bus: no se pudo aislar la conexión".into());
            }
        }
        Ok(Self { bus, pid, owner: None, cookie: None })
    }

    fn call(&mut self, mut msg: MarshalledMessage) -> Result<MarshalledMessage, String> {
        let serial = self
            .bus
            .send_message(&mut msg)
            .map_err(text)?
            .write(LIMIT)
            .map_err(force_finish_on_error)
            .map_err(text)?;
        let reply = self.bus.wait_response(serial, LIMIT).map_err(text)?;
        if matches!(reply.typ, MessageType::Error) {
            return Err(format!("D-Bus: {}", reply.dynheader.error_name.unwrap_or_default()));
        }
        Ok(reply)
    }

    fn owner(&mut self) -> Result<String, String> {
        if let Some(owner) = &self.owner {
            return Ok(owner.clone());
        }
        let mut msg = message(BUS, BUS_PATH, BUS, "GetNameOwner");
        msg.body.push_param(SCREENSAVER).map_err(text)?;
        let owner: String = self.call(msg)?.body.parser().get().map_err(text)?;
        let mut msg = message(BUS, BUS_PATH, BUS, "GetConnectionUnixProcessID");
        msg.body.push_param(owner.as_str()).map_err(text)?;
        let pid: u32 = self.call(msg)?.body.parser().get().map_err(text)?;
        if pid != self.pid {
            return Err("ScreenSaver pertenece a otro proceso".into());
        }
        self.owner = Some(owner.clone());
        Ok(owner)
    }

    fn service(&mut self, member: &str) -> Result<MarshalledMessage, String> {
        let owner = self.owner()?;
        Ok(message(&owner, SCREENSAVER_PATH, SCREENSAVER, member))
    }

    pub fn inhibit(&mut self, wanted: bool) -> Result<(), String> {
        if wanted && self.cookie.is_none() {
            let mut msg = self.service("Inhibit")?;
            msg.body.push_param("MNTG").map_err(text)?;
            msg.body.push_param("Vigilia o audio").map_err(text)?;
            self.cookie = Some(self.call(msg)?.body.parser().get().map_err(text)?);
        } else if let (false, Some(cookie)) = (wanted, self.cookie) {
            let mut msg = self.service("UnInhibit")?;
            msg.body.push_param(cookie).map_err(text)?;
            self.call(msg)?;
            self.cookie = None;
        }
        Ok(())
    }

    pub fn locked(&mut self) -> Result<bool, String> {
        let msg = self.service("GetActive")?;
        self.call(msg)?.body.parser().get().map_err(text)
    }
}
