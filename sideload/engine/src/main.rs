//! sideload-engine — signs an .ipa with the user's own Apple ID and installs it on the
//! iPhone connected by cable. It talks to the Sideload Mac app in JSON lines:
//!
//!   stdin, first line:   {"apple_id": "...", "password": "...", "mailbox_key": "..."?, "udids": [...]?}
//!   stdout events:       {"event":"status","text":"..."}
//!                        {"event":"progress","value":0.42}
//!                        {"event":"code","to":"your devices"}   (waits for a reply on stdin)
//!                        {"event":"done"}
//!                        {"event":"error","message":"..."}
//!   stdin, after "code": {"code":"123456"}  or  {"resend":true}  or  {"devices":true}
//!
//! Usage: sideload-engine <path to .ipa> [--with-pairing]
//!        sideload-engine --info <path to .ipa> <icon.png>   (name, version, size; icon saved)
//!        sideload-engine --devices                          (the iPhones this Mac can see)
//!   --with-pairing  places this iPhone's pairing file inside the app (for Sideload for iPhone)

use std::io::{BufRead, Write};
use std::path::PathBuf;
use std::sync::Arc;

use serde::Deserialize;
use serde_json::{Value, json};
use sideload_engine::core::{self, Target};

#[derive(Deserialize)]
struct Login {
    apple_id: String,
    password: String,
    /// The Mailbox download key, placed inside Sideload for iPhone with --with-pairing.
    #[serde(default)]
    mailbox_key: Option<String>,
    /// The iPhones to install on (empty: the one connected).
    #[serde(default)]
    udids: Vec<String>,
}

fn emit(v: Value) {
    let mut out = std::io::stdout().lock();
    let _ = writeln!(out, "{v}");
    let _ = out.flush();
}

fn fail(message: impl std::fmt::Display) -> ! {
    emit(json!({"event": "error", "message": message.to_string()}));
    std::process::exit(1);
}

#[tokio::main]
async fn main() {
    let _ = rustls::crypto::ring::default_provider().install_default();
    if let Err(e) = isideload::init() {
        fail(format!("Couldn't start: {e}"));
    }
    // Details go to stderr; the app only reads the JSON events on stdout.
    let _ = tracing::subscriber::set_global_default(
        tracing_subscriber::FmtSubscriber::builder()
            .with_writer(std::io::stderr)
            .with_max_level(tracing::Level::INFO)
            .finish(),
    );

    let args: Vec<String> = std::env::args().skip(1).collect();
    // sideload-engine --info <app.ipa> <icon.png>: the app's name, version and size as one
    // JSON line, its icon written to <icon.png>. Used by the Mac app to show a chosen file.
    if args.first().map(String::as_str) == Some("--info") {
        let (Some(ipa), Some(icon)) = (args.get(1), args.get(2)) else { fail("Usage: --info <ipa> <icon>") };
        match core::app_info(&PathBuf::from(ipa), &PathBuf::from(icon)) {
            Ok(v) => emit(v),
            Err(e) => fail(e),
        }
        return;
    }
    // sideload-engine --devices: the iPhones this Mac can see, as one JSON line.
    if args.first().map(String::as_str) == Some("--devices") {
        match core::list_devices().await {
            Ok(v) => emit(v),
            Err(e) => fail(e),
        }
        return;
    }
    let ipa = PathBuf::from(args.iter().find(|a| !a.starts_with("--")).unwrap_or_else(|| fail("No app file given.")));
    let pairing_into_app = args.iter().any(|a| a == "--with-pairing");
    if !ipa.exists() {
        fail("The Mailbox app file couldn't be found.");
    }

    // Read stdin on its own thread: the first line is the login, later lines are replies.
    let (tx, rx) = tokio::sync::mpsc::unbounded_channel::<String>();
    let (login_tx, login_rx) = tokio::sync::oneshot::channel::<String>();
    std::thread::spawn(move || {
        let mut lines = std::io::stdin().lock().lines();
        let first = lines.next().and_then(Result::ok).unwrap_or_default();
        let _ = login_tx.send(first);
        for line in lines.map_while(Result::ok) {
            if tx.send(line).is_err() {
                break;
            }
        }
    });
    let login: Login = serde_json::from_str(&login_rx.await.unwrap_or_default())
        .unwrap_or_else(|_| fail("Missing Apple ID."));

    let result = core::install(
        ipa,
        login.apple_id,
        login.password,
        Target::Usbmuxd { pairing_into_app, mailbox_key: login.mailbox_key, udids: login.udids },
        Arc::new(emit),
        Arc::new(tokio::sync::Mutex::new(rx)),
    )
    .await;
    if let Err(message) = result {
        fail(message);
    }
}
