"""Adapt the pinned idevice responder to publish Bonjour through iOS."""
from pathlib import Path
import sys

source = Path(sys.argv[1]) / "ffi/src/pairable_host.rs"
code = source.read_text(encoding="utf-8")


def replace(old, new):
    global code
    if code.count(old) != 1:
        raise ValueError(f"Unexpected upstream responder: {old}")
    code = code.replace(old, new)


replace("    PAIRABLE_HOST_SERVICE_TYPE, ", "    ")
replace("use mdns_sd::{ServiceDaemon, ServiceInfo};", "use std::time::Duration;")
replace(
    "    pin_callback: Option<extern",
    """    ready_callback: Option<extern "C" fn(id: *const c_char, port: u16,
        txt: *const u8, len: usize, context: *mut c_void)>,
    pin_callback: Option<extern""",
)
start = code.index("        // Advertise the pairable-host mDNS service")
end = code.index("        let socket = ", start)
code = code[:start] + """        let id = CString::new(service_identifier)
            .map_err(|_| IdeviceError::FfiInvalidString)?;
        let mut txt = Vec::new();
        for (key, value) in host_info.mdns_txt_records(id.to_str().unwrap()) {
            let entry = format!("{key}={value}");
            let len = u8::try_from(entry.len())
                .map_err(|_| IdeviceError::InternalError("Bonjour TXT entry too long".into()))?;
            txt.push(len);
            txt.extend_from_slice(entry.as_bytes());
        }
        if let Some(ready) = ready_callback {
            ready(id.as_ptr(), port, txt.as_ptr(), txt.len(), ctx.get());
        }
        let (stream, peer) = tokio::time::timeout(Duration::from_secs(45), listener.accept())
            .await
            .map_err(|_| IdeviceError::InternalError("Pairing request timed out".into()))?
            .map_err(|e| IdeviceError::InternalError(format!("accept: {e}")))?;
        let local = stream.local_addr()
            .map_err(|e| IdeviceError::InternalError(format!("local address: {e}")))?;
        if peer.ip() != local.ip() && !peer.ip().is_loopback() {
            return Err(IdeviceError::InternalError("Pairing is limited to this device".into()));
        }

""" + code[end:]
replace("struct PinCtx(*mut c_void);", """struct PinCtx(*mut c_void);
impl PinCtx {
    fn get(&self) -> *mut c_void { self.0 }
}""")
replace("        host.accept(&mut pairing_file,", "        tokio::time::timeout(Duration::from_secs(60), host.accept(&mut pairing_file,")
replace("cb(cpin.as_ptr(), ctx.0);", "cb(cpin.as_ptr(), ctx.get());")
replace("        })\n        .await?;", """        }))
        .await
        .map_err(|_| IdeviceError::InternalError("Pairing confirmation timed out".into()))??;""")
source.write_text(code, encoding="utf-8")
