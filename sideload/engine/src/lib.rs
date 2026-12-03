//! sideload-engine as a library. The Mac app runs the `sideload-engine` program (main.rs); the
//! iPhone app links this library and calls the C functions below.
//!
//! iPhone protocol, the same JSON events as the Mac program:
//!   sideload_start(request, callback, context)
//!       request: {"apple_id","password","ipa","pairing","ip"?}  (pairing: path to pairing.plist)
//!       callback(context, event_json) for every event: status, progress, code, done, error
//!   sideload_reply(json)      the answer to a "code" event: {"code":"123456"} / {"resend":true}
//!   sideload_pack_app(app, out) -> error text or null; packs an installed .app into an .ipa
//!   sideload_free(text)       frees text returned above

pub mod core;

use std::ffi::{CStr, CString, c_char, c_void};
use std::net::IpAddr;
use std::path::PathBuf;
use std::sync::{Arc, Mutex};

use serde::Deserialize;
use serde_json::{Value, json};
use tokio::sync::mpsc;

pub type EventCallback = extern "C" fn(context: *mut c_void, event_json: *const c_char);

#[derive(Deserialize)]
struct Request {
    apple_id: String,
    password: String,
    ipa: String,
    pairing: String,
    ip: Option<String>,
}

/// Where replies for the install in progress go.
static REPLY: Mutex<Option<mpsc::UnboundedSender<String>>> = Mutex::new(None);

struct Context(*mut c_void);
// The Swift side keeps the context alive until "done" or "error" and handles calls on any thread.
unsafe impl Send for Context {}
unsafe impl Sync for Context {}

fn text(ptr: *const c_char) -> String {
    if ptr.is_null() {
        return String::new();
    }
    unsafe { CStr::from_ptr(ptr) }.to_string_lossy().into_owned()
}

/// Starts an install on a background thread and returns at once.
#[unsafe(no_mangle)]
pub extern "C" fn sideload_start(request: *const c_char, callback: EventCallback, context: *mut c_void) {
    let request = text(request);
    let context = Arc::new(Context(context));
    let emit: Arc<dyn Fn(Value) + Send + Sync> = {
        let context = context.clone();
        Arc::new(move |v: Value| {
            if let Ok(s) = CString::new(v.to_string()) {
                callback(context.0, s.as_ptr());
            }
        })
    };
    let (tx, rx) = mpsc::unbounded_channel();
    *REPLY.lock().unwrap() = Some(tx);

    std::thread::spawn(move || {
        let fail = |message: String| emit(json!({"event": "error", "message": message}));
        let req: Request = match serde_json::from_str(&request) {
            Ok(r) => r,
            Err(_) => return fail("Something was missing. Please try again.".into()),
        };
        let pairing = match std::fs::read(&req.pairing) {
            Ok(p) => p,
            Err(_) => return fail("Sideload isn't set up for this iPhone yet. Set it up from your Mac first.".into()),
        };
        let ip: IpAddr = req
            .ip
            .as_deref()
            .unwrap_or(core::LOOPBACK_DEVICE)
            .parse()
            .unwrap_or_else(|_| core::LOOPBACK_DEVICE.parse().unwrap());
        let runtime = match tokio::runtime::Builder::new_multi_thread().enable_all().build() {
            Ok(r) => r,
            Err(e) => return fail(format!("Couldn't start: {e}")),
        };
        let _ = rustls::crypto::ring::default_provider().install_default();
        // Once per launch: a second install in the same session must not set it up again.
        static INIT: std::sync::OnceLock<Result<(), String>> = std::sync::OnceLock::new();
        if let Err(e) = INIT.get_or_init(|| isideload::init().map_err(|e| core::plain(&e))) {
            return fail(format!("Couldn't start: {e}"));
        }
        let result = runtime.block_on(core::install(
            PathBuf::from(req.ipa),
            req.apple_id,
            req.password,
            core::Target::Network { ip, pairing },
            emit.clone(),
            Arc::new(tokio::sync::Mutex::new(rx)),
        ));
        if let Err(message) = result {
            fail(message);
        }
        drop(context);
    });
}

/// Passes the person's answer (the code from Apple) to the install in progress.
#[unsafe(no_mangle)]
pub extern "C" fn sideload_reply(json: *const c_char) {
    let line = text(json);
    if let Some(tx) = REPLY.lock().unwrap().as_ref() {
        let _ = tx.send(line);
    }
}

/// Packs an installed app folder into an .ipa. Returns null when it worked, or the error text
/// (free it with `sideload_free`).
#[unsafe(no_mangle)]
pub extern "C" fn sideload_pack_app(app_dir: *const c_char, out_ipa: *const c_char) -> *mut c_char {
    match core::pack_app(&PathBuf::from(text(app_dir)), &PathBuf::from(text(out_ipa))) {
        Ok(()) => std::ptr::null_mut(),
        Err(e) => CString::new(e).map(CString::into_raw).unwrap_or(std::ptr::null_mut()),
    }
}

/// An app file's name, version, bundle ID and size as JSON (free with `sideload_free`); its
/// icon is written to `icon_out`. On failure: {"error": "..."}.
#[unsafe(no_mangle)]
pub extern "C" fn sideload_app_info(ipa: *const c_char, icon_out: *const c_char) -> *mut c_char {
    let value = match core::app_info(&PathBuf::from(text(ipa)), &PathBuf::from(text(icon_out))) {
        Ok(v) => v,
        Err(e) => json!({ "error": e }),
    };
    CString::new(value.to_string()).map(CString::into_raw).unwrap_or(std::ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "C" fn sideload_free(text: *mut c_char) {
    if !text.is_null() {
        drop(unsafe { CString::from_raw(text) });
    }
}
