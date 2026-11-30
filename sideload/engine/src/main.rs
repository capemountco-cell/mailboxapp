//! sideload-engine — signs an .ipa with the user's own Apple ID and installs it on the
//! iPhone connected by cable. It talks to the Sideload app in JSON lines:
//!
//!   stdin, first line:   {"apple_id": "...", "password": "..."}
//!   stdout events:       {"event":"status","text":"..."}
//!                        {"event":"progress","value":0.42}
//!                        {"event":"code","to":"your devices"}   (waits for a reply on stdin)
//!                        {"event":"done"}
//!                        {"event":"error","message":"..."}
//!   stdin, after "code": {"code":"123456"}  or  {"resend":true}  or  {"devices":true}
//!
//! Usage: sideload-engine <path to .ipa>

use std::io::{BufRead, Write};
use std::path::PathBuf;

use idevice::{
    IdeviceService,
    lockdown::LockdownClient,
    provider::IdeviceProvider,
    usbmuxd::{Connection, UsbmuxdAddr, UsbmuxdConnection},
};
use isideload::{
    anisette::remote_v3::RemoteV3AnisetteProvider,
    auth::apple_account::{AppleAccount, TwoFactorCallbackParams, TwoFactorCallbackResponse},
    dev::developer_session::DeveloperSession,
    sideload::{SideloaderBuilder, TeamSelection, builder::MaxCertsBehavior},
    util::{
        callbacks::{ExtensionsBehaviorCallbackBox, MaxCertsCallbackBox},
        keyring_storage::KeyringStorage,
    },
};
use serde::Deserialize;
use serde_json::json;

#[derive(Deserialize)]
struct Login {
    apple_id: String,
    password: String,
}

#[derive(Deserialize, Default)]
struct CodeReply {
    code: Option<String>,
    #[serde(default)]
    resend: bool,
    #[serde(default)]
    devices: bool,
}

fn emit(v: serde_json::Value) {
    let mut out = std::io::stdout().lock();
    let _ = writeln!(out, "{v}");
    let _ = out.flush();
}

fn status(text: &str) {
    emit(json!({"event": "status", "text": text}));
}

fn fail(message: impl std::fmt::Display) -> ! {
    emit(json!({"event": "error", "message": message.to_string()}));
    std::process::exit(1);
}

fn read_line() -> String {
    let mut line = String::new();
    if std::io::stdin().lock().read_line(&mut line).unwrap_or(0) == 0 {
        fail("Sideload closed before finishing.");
    }
    line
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

    let ipa = PathBuf::from(std::env::args().nth(1).unwrap_or_else(|| fail("No app file given.")));
    if !ipa.exists() {
        fail("The Mailbox app file couldn't be found.");
    }
    let login: Login = serde_json::from_str(&read_line()).unwrap_or_else(|_| fail("Missing Apple ID."));

    // Find the iPhone first, so nobody signs in only to learn the cable isn't connected.
    status("Looking for your iPhone…");
    let mut usbmuxd = UsbmuxdConnection::default()
        .await
        .unwrap_or_else(|_| fail("Couldn't talk to your iPhone. Connect it with a cable and unlock it."));
    let devices = usbmuxd.get_devices().await.unwrap_or_default();
    // A cable connection is faster and more reliable; use Wi-Fi when that's all there is.
    let Some(device) = devices
        .iter()
        .find(|d| matches!(d.connection_type, Connection::Usb))
        .or_else(|| devices.first())
    else {
        fail("No iPhone found. The first time, connect it with a cable, unlock it and tap Trust.");
    };
    let over_usb = matches!(device.connection_type, Connection::Usb);
    let addr = UsbmuxdAddr::from_env_var().unwrap_or_else(|e| fail(format!("Couldn't reach your iPhone: {e}")));
    let provider = device.to_provider(addr, "Sideload");

    status("Signing in to your Apple ID…");
    let ask_code = async |params: TwoFactorCallbackParams| {
        let to = if params.sms {
            params
                .numbers
                .iter()
                .find(|n| Some(n.id) == params.selected_number_id)
                .map(|n| n.number_with_dial_code.clone())
                .unwrap_or_else(|| "your phone".to_string())
        } else {
            "your Apple devices".to_string()
        };
        emit(json!({"event": "code", "to": to, "retry": params.unknown}));
        let reply: CodeReply = serde_json::from_str(&read_line()).unwrap_or_default();
        if reply.devices {
            return Ok(TwoFactorCallbackResponse::SendToDevices);
        }
        if reply.resend && !params.unknown {
            return Ok(TwoFactorCallbackResponse::ResendCode);
        }
        Ok(TwoFactorCallbackResponse::SubmitCode(reply.code.unwrap_or_default().trim().to_string()))
    };
    let anisette = RemoteV3AnisetteProvider::default()
        .unwrap_or_else(|e| fail(format!("Couldn't start Apple sign-in: {e}")))
        .set_serial_number("2".to_string());
    let mut account = AppleAccount::builder(&login.apple_id)
        .anisette_provider(anisette)
        .login(&login.password, ask_code)
        .await
        .unwrap_or_else(|e| fail(format!("Apple ID sign-in failed. Check your email and password. ({e})")));

    status("Preparing your free developer certificate…");
    let dev_session = DeveloperSession::from_account(&mut account)
        .await
        .unwrap_or_else(|e| fail(format!("Couldn't set up signing with this Apple ID: {e}")));

    // One button, no questions: use the first team, and make room for a new certificate if
    // Apple's limit is reached.
    let mut sideloader = SideloaderBuilder::<MaxCertsCallbackBox, ExtensionsBehaviorCallbackBox>::new(
        dev_session,
        login.apple_id.clone(),
    )
    .team_selection(TeamSelection::First)
    .max_certs_behavior(MaxCertsBehavior::Revoke)
    .storage(Box::new(KeyringStorage::new("Sideload".to_string())))
    .machine_name("Sideload".to_string())
    .build();

    status("Signing Mailbox and installing it on your iPhone…");
    let progress = |p: f32| {
        emit(json!({"event": "progress", "value": p}));
        std::future::ready(())
    };
    match sideloader.install_app(&provider, ipa, false, Some(progress), None).await {
        Ok(_) => {
            // After a cable install, let the iPhone be found over Wi-Fi too (the same setting as
            // Finder's "Show this iPhone when on Wi-Fi"), so renewing next week needs no cable.
            if over_usb {
                let _ = enable_wifi(&provider).await;
            }
            emit(json!({"event": "done", "wifi": true}))
        }
        Err(e) => fail(format!("Install didn't finish: {e}")),
    }
}

/// Turns on the iPhone's Wi-Fi connections for this Mac. Best effort: a failure here never
/// affects the install itself.
async fn enable_wifi(provider: &impl IdeviceProvider) -> Result<(), idevice::IdeviceError> {
    let mut lockdown = LockdownClient::connect(provider).await?;
    let pairing = provider.get_pairing_file().await?;
    lockdown.start_session(&pairing).await?;
    lockdown
        .set_value("EnableWifiConnections", true.into(), Some("com.apple.mobile.wireless_lockdown"))
        .await
}
