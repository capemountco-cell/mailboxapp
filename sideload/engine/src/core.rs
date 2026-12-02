//! The work both versions of Sideload share: sign in to Apple, sign an .ipa with the user's own
//! Apple ID and install it on an iPhone.
//!
//! On the Mac the iPhone is reached through the cable (or Wi-Fi) with usbmuxd. On the iPhone
//! itself, Sideload reaches its own phone through LocalDevVPN, which loops 10.7.0.1 back to the
//! device, using the pairing file the Mac version placed in the app.

use std::io::{Read, Write};
use std::net::IpAddr;
use std::path::{Path, PathBuf};
use std::sync::Arc;

use idevice::{
    IdeviceService,
    lockdown::LockdownClient,
    pairing_file::PairingFile,
    provider::{IdeviceProvider, TcpProvider},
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
use serde_json::{Value, json};
use tokio::sync::{Mutex, mpsc};

/// The address LocalDevVPN gives the iPhone's own services.
pub const LOOPBACK_DEVICE: &str = "10.7.0.1";

/// Where the iPhone is.
pub enum Target {
    /// The Mac version: the iPhone connected by cable (or found over Wi-Fi) through usbmuxd.
    /// With `pairing_into_app`, the iPhone's pairing file is placed inside the app being
    /// installed, so the iPhone version of Sideload can reach its own phone afterwards.
    Usbmuxd { pairing_into_app: bool },
    /// The iPhone version: its own phone, through LocalDevVPN, with the given pairing file.
    Network { ip: IpAddr, pairing: Vec<u8> },
}

#[derive(Deserialize, Default)]
pub struct CodeReply {
    pub code: Option<String>,
    #[serde(default)]
    pub resend: bool,
    #[serde(default)]
    pub devices: bool,
}

/// Replies the person gives while the install runs (the code Apple sends).
pub type Replies = Arc<Mutex<mpsc::UnboundedReceiver<String>>>;

/// Runs one install. Every step is reported through `emit` as a JSON event:
/// `status`, `progress`, `code` (then waits for a reply), and finally `done`.
/// An error comes back as the message to show.
pub async fn install(
    ipa: PathBuf,
    apple_id: String,
    password: String,
    target: Target,
    emit: Arc<dyn Fn(Value) + Send + Sync>,
    replies: Replies,
) -> Result<(), String> {
    let status = |text: &str| emit(json!({"event": "status", "text": text}));
    if !ipa.exists() {
        return Err("The app file couldn't be found.".into());
    }

    // Find the iPhone first, so nobody signs in only to learn it can't be reached.
    status("Looking for your iPhone…");
    match target {
        Target::Usbmuxd { pairing_into_app } => {
            let mut usbmuxd = UsbmuxdConnection::default()
                .await
                .map_err(|_| "Couldn't talk to your iPhone. Connect it with a cable and unlock it.".to_string())?;
            let devices = usbmuxd.get_devices().await.unwrap_or_default();
            // A cable connection is faster and more reliable; use Wi-Fi when that's all there is.
            let device = devices
                .iter()
                .find(|d| matches!(d.connection_type, Connection::Usb))
                .or_else(|| devices.first())
                .ok_or("No iPhone found. The first time, connect it with a cable, unlock it and tap Trust.")?;
            let over_usb = matches!(device.connection_type, Connection::Usb);
            let addr = UsbmuxdAddr::from_env_var().map_err(|e| format!("Couldn't reach your iPhone: {e}"))?;
            let provider = device.to_provider(addr, "Sideload");

            let ipa = if pairing_into_app {
                let pairing = provider
                    .get_pairing_file()
                    .await
                    .map_err(|e| format!("Couldn't read this iPhone's pairing: {e}"))?
                    .serialize()
                    .map_err(|e| format!("Couldn't read this iPhone's pairing: {e}"))?;
                with_pairing_file(&ipa, &pairing).map_err(|e| format!("Couldn't prepare Sideload for iPhone: {e}"))?
            } else {
                ipa
            };

            sign_and_install(&provider, ipa, apple_id, password, emit.clone(), replies).await?;
            // After a cable install, let the iPhone be found over Wi-Fi too (the same setting as
            // Finder's "Show this iPhone when on Wi-Fi"). The iPhone version needs this as well.
            if over_usb || pairing_into_app {
                let _ = enable_wifi(&provider).await;
            }
        }
        Target::Network { ip, pairing } => {
            let pairing_file = PairingFile::from_bytes(&pairing)
                .map_err(|_| "The pairing file isn't valid. Set Sideload up again from your Mac.".to_string())?;
            let provider = TcpProvider { addr: ip, scope_id: None, pairing_file, label: "Sideload".into() };
            // A quick check before signing in: is LocalDevVPN on?
            LockdownClient::connect(&provider).await.map_err(|_| {
                "Couldn't reach this iPhone. Open LocalDevVPN, tap Connect, then come back and try again.".to_string()
            })?;
            sign_and_install(&provider, ipa, apple_id, password, emit.clone(), replies).await?;
        }
    }
    emit(json!({"event": "done"}));
    Ok(())
}

async fn sign_and_install(
    provider: &impl IdeviceProvider,
    ipa: PathBuf,
    apple_id: String,
    password: String,
    emit: Arc<dyn Fn(Value) + Send + Sync>,
    replies: Replies,
) -> Result<(), String> {
    emit(json!({"event": "status", "text": "Signing in to your Apple ID…"}));
    let ask_emit = emit.clone();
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
        ask_emit(json!({"event": "code", "to": to, "retry": params.unknown}));
        let line = replies.lock().await.recv().await.unwrap_or_default();
        let reply: CodeReply = serde_json::from_str(&line).unwrap_or_default();
        if reply.devices {
            return Ok(TwoFactorCallbackResponse::SendToDevices);
        }
        if reply.resend && !params.unknown {
            return Ok(TwoFactorCallbackResponse::ResendCode);
        }
        Ok(TwoFactorCallbackResponse::SubmitCode(reply.code.unwrap_or_default().trim().to_string()))
    };
    let anisette = RemoteV3AnisetteProvider::default()
        .map_err(|e| format!("Couldn't start Apple sign-in: {e}"))?
        .set_serial_number("2".to_string());
    let mut account = AppleAccount::builder(&apple_id)
        .anisette_provider(anisette)
        .login(&password, ask_code)
        .await
        .map_err(|e| format!("Apple ID sign-in failed. Check your email and password. ({e})"))?;

    emit(json!({"event": "status", "text": "Preparing your free developer certificate…"}));
    let dev_session = DeveloperSession::from_account(&mut account)
        .await
        .map_err(|e| format!("Couldn't set up signing with this Apple ID: {e}"))?;

    // One button, no questions: use the first team, and make room for a new certificate if
    // Apple's limit is reached.
    let mut sideloader =
        SideloaderBuilder::<MaxCertsCallbackBox, ExtensionsBehaviorCallbackBox>::new(dev_session, apple_id.clone())
            .team_selection(TeamSelection::First)
            .max_certs_behavior(MaxCertsBehavior::Revoke)
            .storage(Box::new(KeyringStorage::new("Sideload".to_string())))
            .machine_name("Sideload".to_string())
            .build();

    emit(json!({"event": "status", "text": "Signing the app and installing it…"}));
    let progress_emit = emit.clone();
    let progress = move |p: f32| {
        progress_emit(json!({"event": "progress", "value": p}));
        std::future::ready(())
    };
    sideloader
        .install_app(provider, ipa, false, Some(progress), None)
        .await
        .map(|_| ())
        .map_err(|e| format!("Install didn't finish: {e}"))
}

/// Turns on the iPhone's Wi-Fi connections. Best effort: a failure here never affects the install.
async fn enable_wifi(provider: &impl IdeviceProvider) -> Result<(), idevice::IdeviceError> {
    let mut lockdown = LockdownClient::connect(provider).await?;
    let pairing = provider.get_pairing_file().await?;
    lockdown.start_session(&pairing).await?;
    lockdown
        .set_value("EnableWifiConnections", true.into(), Some("com.apple.mobile.wireless_lockdown"))
        .await
}

/// A copy of the .ipa with `pairing.plist` added inside the app, which the iPhone version of
/// Sideload reads on first launch. Signing happens afterwards, so the file is covered by it.
pub fn with_pairing_file(ipa: &Path, pairing: &[u8]) -> Result<PathBuf, String> {
    let file = std::fs::File::open(ipa).map_err(|e| e.to_string())?;
    let mut archive = zip::ZipArchive::new(file).map_err(|e| e.to_string())?;
    // The app folder: the first "Payload/<name>.app/" entry.
    let app_dir = (0..archive.len())
        .filter_map(|i| archive.name_for_index(i).map(str::to_string))
        .find_map(|name| {
            let rest = name.strip_prefix("Payload/")?;
            let end = rest.find(".app/")?;
            Some(format!("Payload/{}.app/", &rest[..end]))
        })
        .ok_or("No app inside the file")?;

    let out_path = std::env::temp_dir().join("Sideload-with-pairing.ipa");
    let out = std::fs::File::create(&out_path).map_err(|e| e.to_string())?;
    let mut writer = zip::ZipWriter::new(out);
    let pairing_name = format!("{app_dir}pairing.plist");
    for i in 0..archive.len() {
        let entry = archive.by_index_raw(i).map_err(|e| e.to_string())?;
        if entry.name() == pairing_name {
            continue;
        }
        writer.raw_copy_file(entry).map_err(|e| e.to_string())?;
    }
    writer
        .start_file(pairing_name, zip::write::SimpleFileOptions::default())
        .map_err(|e| e.to_string())?;
    writer.write_all(pairing).map_err(|e| e.to_string())?;
    writer.finish().map_err(|e| e.to_string())?;
    Ok(out_path)
}

/// Packs an installed app folder (`Something.app`) into an .ipa, so the iPhone version of
/// Sideload can renew itself: it signs and installs its own copy again.
pub fn pack_app(app_dir: &Path, out: &Path) -> Result<(), String> {
    let name = app_dir.file_name().and_then(|n| n.to_str()).ok_or("Bad app folder")?.to_string();
    let file = std::fs::File::create(out).map_err(|e| e.to_string())?;
    let mut writer = zip::ZipWriter::new(file);
    let options = zip::write::SimpleFileOptions::default().unix_permissions(0o755);
    let mut stack = vec![app_dir.to_path_buf()];
    while let Some(dir) = stack.pop() {
        let rel = dir.strip_prefix(app_dir).map_err(|e| e.to_string())?;
        let zdir = format!("Payload/{name}/{}", rel.to_string_lossy());
        writer
            .add_directory(zdir.trim_end_matches('/').to_string() + "/", options)
            .map_err(|e| e.to_string())?;
        for entry in std::fs::read_dir(&dir).map_err(|e| e.to_string())? {
            let entry = entry.map_err(|e| e.to_string())?;
            let path = entry.path();
            let kind = entry.file_type().map_err(|e| e.to_string())?;
            if kind.is_dir() {
                stack.push(path);
            } else if kind.is_file() {
                let rel = path.strip_prefix(app_dir).map_err(|e| e.to_string())?;
                writer
                    .start_file(format!("Payload/{name}/{}", rel.to_string_lossy()), options)
                    .map_err(|e| e.to_string())?;
                let mut bytes = Vec::new();
                std::fs::File::open(&path)
                    .and_then(|mut f| f.read_to_end(&mut bytes))
                    .map_err(|e| e.to_string())?;
                writer.write_all(&bytes).map_err(|e| e.to_string())?;
            }
        }
    }
    writer.finish().map_err(|e| e.to_string())?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn packs_an_app_and_adds_the_pairing_file() {
        let dir = std::env::temp_dir().join("sideload-test");
        let _ = std::fs::remove_dir_all(&dir);
        let app = dir.join("Sideload.app");
        std::fs::create_dir_all(app.join("Frameworks")).unwrap();
        std::fs::write(app.join("Info.plist"), b"info").unwrap();
        std::fs::write(app.join("Frameworks/lib.dylib"), b"lib").unwrap();

        let ipa = dir.join("Sideload.ipa");
        pack_app(&app, &ipa).unwrap();
        let with = with_pairing_file(&ipa, b"pairing").unwrap();

        let mut zip = zip::ZipArchive::new(std::fs::File::open(with).unwrap()).unwrap();
        let mut names: Vec<String> = zip.file_names().map(str::to_string).collect();
        names.sort();
        assert!(names.contains(&"Payload/Sideload.app/Info.plist".to_string()), "{names:?}");
        assert!(names.contains(&"Payload/Sideload.app/Frameworks/lib.dylib".to_string()), "{names:?}");
        let mut pairing = String::new();
        zip.by_name("Payload/Sideload.app/pairing.plist").unwrap().read_to_string(&mut pairing).unwrap();
        assert_eq!(pairing, "pairing");
    }
}
