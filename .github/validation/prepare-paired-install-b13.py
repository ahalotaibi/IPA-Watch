# Pinned upstream Rust bridge, avoiding the upstream generic AFC raw-handle cast.
from pathlib import Path
import sys
p = Path(sys.argv[1]) / "ffi/src/afc.rs"
s = p.read_text()
assert "pub struct AfcClientHandle(pub AfcClient);" in s
assert "ipa_watch_stage_signed_package" not in s
s += r'''
/// Stream only a local, already signed IPA into its allocated PublicStaging path.
/// Uses the safe Rust AFC descriptor, never the generic C file-handle casts.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ipa_watch_stage_signed_package(
    client: *mut AfcClientHandle,
    local: *const libc::c_char,
    remote: *const libc::c_char,
) -> *mut IdeviceFfiError {
    use std::io::Read;
    if client.is_null() || local.is_null() || remote.is_null() {
        return ffi_err!(IdeviceError::FfiInvalidArg);
    }
    let local = match unsafe { std::ffi::CStr::from_ptr(local) }.to_str() {
        Ok(s) => s, Err(_) => return ffi_err!(IdeviceError::FfiInvalidArg),
    };
    let remote = match unsafe { std::ffi::CStr::from_ptr(remote) }.to_str() {
        Ok(s) => s, Err(_) => return ffi_err!(IdeviceError::FfiInvalidArg),
    };
    let id = remote.strip_prefix("PublicStaging/IPAWatch-").and_then(|s| s.strip_suffix(".ipa"));
    if !id.is_some_and(|s| s.len() == 36 && s.bytes().all(|b| b.is_ascii_hexdigit() || b == b'-')) {
        return ffi_err!(IdeviceError::FfiInvalidArg);
    }
    let mut input = match std::fs::File::open(local) {
        Ok(f) => f, Err(_) => return ffi_err!(IdeviceError::FfiInvalidArg),
    };
    let total = match input.metadata() {
        Ok(m) if m.is_file() && m.len() > 0 && m.len() <= 1073741824 => m.len(),
        _ => return ffi_err!(IdeviceError::FfiInvalidArg),
    };
    let result = run_sync_local(async {
        let afc = unsafe { &mut (*client).0 };
        let mut fd = afc.open(remote, idevice::afc::opcode::AfcFopenMode::WrOnly).await?;
        let mut buffer = vec![0u8; 65536];
        let mut written = 0u64;
        let outcome = tokio::time::timeout(std::time::Duration::from_secs(180), async {
            while written < total {
                let limit = usize::min(buffer.len(), (total - written) as usize);
                let n = input.read(&mut buffer[..limit])
                    .map_err(|_| IdeviceError::InternalError("Could not read staged IPA".into()))?;
                if n == 0 { return Err(IdeviceError::InternalError("Incomplete IPA".into())); }
                fd.write_entire(&buffer[..n]).await?;
                written += n as u64;
            }
            Ok::<(), IdeviceError>(())
        }).await;
        let close = tokio::time::timeout(std::time::Duration::from_secs(15), fd.close()).await
            .map_err(|_| IdeviceError::InternalError("IPA staging close timed out".into()))
            .and_then(|r| r);
        match outcome {
            Ok(Ok(())) => close,
            Ok(Err(e)) => Err(e),
            Err(_) => Err(IdeviceError::InternalError("IPA staging timed out".into())),
        }
    });
    match result {
        Ok(_) => null_mut(),
        Err(e) => ffi_err!(e),
    }
}
'''
p.write_text(s)

proxy = Path(sys.argv[1]) / "ffi/src/installation_proxy.rs"
source = proxy.read_text()
assert "pub struct InstallationProxyClientHandle(pub InstallationProxyClient);" in source
assert "ipa_watch_submit_signed_package" not in source
source += r'''
/// Submit an already signed IPA using the normal iOS installation service.
/// Timeout means the result is unverified, never retry automatically.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ipa_watch_submit_signed_package(
    client: *mut InstallationProxyClientHandle,
    remote: *const libc::c_char,
    upgrade: bool,
) -> *mut IdeviceFfiError {
    if client.is_null() || remote.is_null() {
        return ffi_err!(IdeviceError::FfiInvalidArg);
    }
    let path = match unsafe { std::ffi::CStr::from_ptr(remote) }.to_str() {
        Ok(s) => s, Err(_) => return ffi_err!(IdeviceError::FfiInvalidArg),
    };
    let id = path.strip_prefix("PublicStaging/IPAWatch-").and_then(|s| s.strip_suffix(".ipa"));
    if !id.is_some_and(|s| s.len() == 36 && s.bytes().all(|b| b.is_ascii_hexdigit() || b == b'-')) {
        return ffi_err!(IdeviceError::FfiInvalidArg);
    }
    let result = run_sync_local(async {
        let service = unsafe { &mut (*client).0 };
        tokio::time::timeout(std::time::Duration::from_secs(180), async {
            if upgrade { service.upgrade(path, None).await }
            else { service.install(path, None).await }
        }).await.map_err(|_| IdeviceError::InternalError("Install result timed out".into()))?
    });
    match result {
        Ok(_) => null_mut(),
        Err(e) => ffi_err!(e),
    }
}
'''
proxy.write_text(source)
