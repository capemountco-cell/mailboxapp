//! The work both versions of Sideload share: sign in to Apple, sign an .ipa with the user's own
//! Apple ID and install it on an iPhone.
//!
//! On the Mac the iPhone is reached through the cable (or Wi-Fi) with usbmuxd. On the iPhone
//! itself, Sideload reaches its own phone through its own connection (a VPN), which loops a spare Wi-Fi address back to the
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
    dev::{app_ids::AppIdsApi, developer_session::DeveloperSession, teams::TeamsApi},
    sideload::{
        SideloaderBuilder, TeamSelection,
        builder::{ExtensionsBehavior, ExtensionsBehaviorSelection, MaxCertsBehavior},
    },
    util::{
        callbacks::{ExtensionsBehaviorCallbackBox, MaxCertsCallbackBox},
        keyring_storage::KeyringStorage,
    },
};
use serde::Deserialize;
use serde_json::{Value, json};
use tokio::sync::{Mutex, mpsc};

/// The address the connection gives the iPhone's own services.
pub const LOOPBACK_DEVICE: &str = "10.7.0.1";

/// Where the iPhone is.
pub enum Target {
    /// The Mac version: the iPhone connected by cable (or found over Wi-Fi) through usbmuxd.
    /// With `pairing_into_app`, the iPhone's pairing file is placed inside the app being
    /// installed, so the iPhone version of Sideload can reach its own phone afterwards.
    /// `mailbox_key` (an old, optional Mailbox download key) is placed beside it; it isn't
    /// needed any more, since Mailbox downloads for everyone.
    /// `udids` picks the iPhones to install on; empty means the one connected (cable first).
    Usbmuxd { pairing_into_app: bool, mailbox_key: Option<String>, udids: Vec<String> },
    /// The iPhone version: its own phone, through its connection, with the given pairing file.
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
        Target::Usbmuxd { pairing_into_app, mailbox_key, udids } => {
            let mut usbmuxd = UsbmuxdConnection::default()
                .await
                .map_err(|_| "Couldn't talk to your iPhone. Connect it with a cable and unlock it.".to_string())?;
            let devices = usbmuxd
                .get_devices()
                .await
                .map_err(|e| format!("Couldn't ask this Mac which iPhones are connected. Unplug the iPhone, plug it back in and try again. ({})", plain(&e)))?;
            let chosen = pick_devices(&devices, &udids)?;
            let many = chosen.len() > 1;
            let addr = UsbmuxdAddr::from_env_var().map_err(|e| format!("Couldn't reach your iPhone: {e}"))?;
            for (i, device) in chosen.iter().enumerate() {
                let name = device_name(&device.to_provider(addr.clone(), "Sideload")).await.unwrap_or_else(|| "iPhone".into());
                if many {
                    status(&format!("{name} ({} of {})…", i + 1, chosen.len()));
                }
                let over_usb = matches!(device.connection_type, Connection::Usb);
                let provider = device.to_provider(addr.clone(), "Sideload");

                let ipa = if pairing_into_app {
                    // Sideload for iPhone reaches this iPhone over the network (through the VPN), which
                    // the iPhone only accepts once its Wi-Fi connections are on. Turn that on first.
                    if let Err(e) = enable_wifi(&provider).await {
                        tracing::warn!("Couldn't turn on Wi-Fi connections: {e}");
                        status("Couldn't change a setting on your iPhone. Keep it unlocked and try again if Sideload on the iPhone can't connect.");
                    }
                    // A pairing of its own, made now over the cable (the way on-device
                    // pairing tools make theirs): the Mac's own pairing isn't accepted over the network.
                    if !over_usb {
                        return Err("Connect your iPhone to this Mac with a cable for this step.".into());
                    }
                    status("On your iPhone: tap Trust, then enter your passcode.");
                    let pairing = new_pairing(&provider, &mut usbmuxd, &device.udid).await.map_err(|e| {
                        format!(
                            "Couldn't pair with your iPhone. Keep it unlocked, tap Trust when it asks, and try again. ({})",
                            plain(&e)
                        )
                    })?;
                    // Still paired with the Mac too? (An older Sideload could replace the Mac's pairing.)
                    if provider.get_pairing_file().await.is_err() {
                        return Err("This Mac is no longer paired with your iPhone. Unplug the iPhone, plug it back in, unlock it and tap Trust, then click Put on iPhone again.".into());
                    }
                    status("Paired. Preparing Sideload for iPhone…");
                    with_pairing_file(&ipa, &pairing, mailbox_key.as_deref()).map_err(|e| format!("Couldn't prepare Sideload for iPhone: {e}"))?
                } else {
                    ipa.clone()
                };

                sign_and_install(&provider, ipa, apple_id.clone(), password.clone(), emit.clone(), replies.clone())
                    .await
                    .map_err(|e| if many { format!("{name}: {e}") } else { e })?;
                // After a cable install, let the iPhone be found over Wi-Fi too (the same setting as
                // Finder's "Show this iPhone when on Wi-Fi"). The iPhone version needs this as well.
                if over_usb || pairing_into_app {
                    let _ = enable_wifi(&provider).await;
                }
            }
        }
        Target::Network { ip, pairing } => {
            let pairing_file = PairingFile::from_bytes(&pairing)
                .map_err(|_| "The pairing file isn't valid. Set Sideload up again from your Mac.".to_string())?;
            let provider = TcpProvider { addr: ip, scope_id: None, pairing_file, label: "Sideload".into() };
            // Check before signing in, so nobody types a code only to fail afterwards:
            // is the connection on, and does the iPhone accept this pairing?
            let mut lockdown = LockdownClient::connect(&provider).await.map_err(|_| {
                "Couldn't reach this iPhone through the connection. Turn Sideload's connection on and try again. If it stays like this, turn the connection off and on again.".to_string()
            })?;
            lockdown.start_session(&provider.pairing_file).await.map_err(|e| {
                let detail = with_causes(&e);
                if detail.contains("early eof") || detail.contains("Broken pipe") || detail.contains("reset") {
                    // From iOS 26.4 the iPhone hangs up on connections from outside its Wi-Fi network.
                    format!("This iPhone hung up on Sideload's connection. Connect it to Wi-Fi (Sideload needs Wi-Fi on iOS 26.4 and later), then try again. If it's already on Wi-Fi, turn Wi-Fi off and on, then try again. ({detail})")
                } else {
                    format!(
                        "This iPhone didn't accept Sideload's pairing. On your Mac, open the newest Sideload, connect this iPhone with a cable, unlock it, and click Put on iPhone again (tap Trust on the iPhone when it asks). Then try here once more. ({detail})"
                    )
                }
            })?;
            drop(lockdown);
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
    // Apple's sign-in server sometimes turns a request away outright (an HTTP error, not a wrong
    // password). Fresh sign-in data and another try usually get through.
    let mut login_attempt = 0;
    let mut account = loop {
        login_attempt += 1;
        // Each try uses the next sign-in helper server: when one of them is having trouble,
        // Apple answers "account information entered incorrectly" (-20970) even for the right
        // password.
        let server = ANISETTE_SERVERS[(login_attempt - 1) % ANISETTE_SERVERS.len()];
        let anisette = RemoteV3AnisetteProvider::default()
            .map_err(|e| format!("Couldn't start Apple sign-in: {e}"))?
            .set_url(server)
            .set_serial_number("2".to_string());
        match AppleAccount::builder(&apple_id).anisette_provider(anisette).login(&password, &ask_code).await {
            Ok(account) => break account,
            Err(e) => {
                let detail = plain_n(&e, 6);
                let turned_away = detail.contains("error response from grandslam")
                    || detail.contains("429")
                    || detail.contains("-20970");
                if turned_away && login_attempt < 3 {
                    tracing::warn!("Apple sign-in attempt {login_attempt} turned away: {detail}");
                    emit(json!({"event": "status", "text": "Apple is busy. Trying again…"}));
                    tokio::time::sleep(std::time::Duration::from_secs(5 * login_attempt as u64)).await;
                    continue;
                }
                return Err(login_message(&detail));
            }
        }
    };

    emit(json!({"event": "status", "text": "Preparing your free developer certificate…"}));
    // Apple's servers sometimes turn this step down for a moment right after signing in; a short
    // wait and another try (with fresh sign-in data) usually gets through.
    let mut attempt = 0;
    let mut dev_session = loop {
        attempt += 1;
        match DeveloperSession::from_account(&mut account).await {
            Ok(session) => break session,
            Err(e) if attempt < 3 => {
                tracing::warn!("Developer sign-in attempt {attempt} failed: {e}");
                emit(json!({"event": "status", "text": "Apple is busy. Trying again…"}));
                tokio::time::sleep(std::time::Duration::from_secs(4 * attempt)).await;
            }
            Err(e) => {
                let detail = plain(&e);
                return Err(if detail.contains("grandslam") {
                    format!("Apple's sign-in servers turned the request down. Wait a few minutes and try again. If it keeps happening, sign in to appleid.apple.com in a browser once to check the account, then try again. ({detail})")
                } else {
                    format!("Couldn't set up signing with this Apple ID: {detail}")
                });
            }
        }
    };

    // Sideload for iPhone carries its own connection (a VPN). Apple only allows that with a
    // paid developer account: switch it on there, and leave it out on a free account.
    // A Watch app inside the app keeps its own identifiers, which signing with your Apple ID
    // doesn't update, so the iPhone refuses the whole install. The iPhone app works without it.
    let ipa = without_watch_app(&ipa).unwrap_or(ipa);
    let (ipa, own_connection) = prepare_connection(&mut dev_session, ipa).await;

    // One button, no questions: use the first team, and make room for a new certificate if
    // Apple's limit is reached.
    let mut builder =
        SideloaderBuilder::<MaxCertsCallbackBox, ExtensionsBehaviorCallbackBox>::new(dev_session, apple_id.clone())
            .team_selection(TeamSelection::First)
            .max_certs_behavior(MaxCertsBehavior::Revoke)
            .storage(Box::new(KeyringStorage::new("Sideload".to_string())))
            .machine_name("Sideload".to_string());
    if own_connection {
        // The connection gets its own app ID and profile, carrying the VPN permission.
        builder = builder.extensions_behavior(ExtensionsBehaviorSelection::Fixed(ExtensionsBehavior::RegisterAll));
    }
    let mut sideloader = builder.build();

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
        .map_err(|e| install_error(&plain(&e)))
}

/// The first useful line of an error, without file paths or the tree drawing.
/// What to tell the person when Apple sign-in fails, from the error's own words.
/// Sign-in helper servers, tried in turn. They answer the device check Apple asks for at
/// sign-in; any one of them can have a bad day.
const ANISETTE_SERVERS: [&str; 3] = ["https://ani.iloader.app", "https://ani.sidestore.io", "https://ani.sidestore.app"];

fn login_message(detail: &str) -> String {
    if detail.contains("-20970") {
        format!("Apple couldn't check this sign-in. This usually isn't your password: Apple's sign-in check is having trouble. Wait 15 minutes and try again. If it keeps happening, sign in once at appleid.apple.com in a browser, then try again. ({detail})")
    } else if detail.contains("-20101") || detail.contains("-22406") {
        format!("Apple didn't accept that email and password. Check them and try again. ({detail})")
    } else if detail.contains("-20209") || detail.to_lowercase().contains("locked") {
        format!("Apple has locked this Apple ID for safety. Unlock it at iforgot.apple.com, then try again. ({detail})")
    } else if detail.contains("error response from grandslam") || detail.contains("429") {
        format!("Apple's sign-in server turned the request away. This usually isn't your password. Wait 10 minutes and try again. If it keeps happening, sign in once at appleid.apple.com in a browser, then try again. ({detail})")
    } else {
        format!("Apple ID sign-in failed. Check your email and password. ({detail})")
    }
}

pub fn plain(e: &impl std::fmt::Display) -> String {
    plain_n(e, 3)
}

/// The first `n` distinct lines of an error, without file paths.
pub fn plain_n(e: &impl std::fmt::Display, n: usize) -> String {
    let text = e.to_string();
    let lines: Vec<String> = text
        .lines()
        .map(|l| l.trim_start_matches(|c: char| c.is_whitespace() || "│├└╰─●|-".contains(c)).trim().to_string())
        .filter(|l| !l.is_empty() && !l.contains(".rs:") && !l.starts_with('/'))
        .collect();
    let mut seen: Vec<String> = Vec::new();
    for l in lines {
        if !seen.contains(&l) {
            seen.push(l);
        }
    }
    seen.into_iter().take(n).collect::<Vec<_>>().join(": ")
}

/// The iPhones to install on: the ones asked for, or else the one connected (cable first).
/// The same iPhone can be listed twice (cable and Wi-Fi); the cable is used then.
fn pick_devices<'a>(
    devices: &'a [idevice::usbmuxd::UsbmuxdDevice],
    udids: &[String],
) -> Result<Vec<&'a idevice::usbmuxd::UsbmuxdDevice>, String> {
    let mut unique: Vec<&idevice::usbmuxd::UsbmuxdDevice> = Vec::new();
    for d in devices.iter().filter(|d| matches!(d.connection_type, Connection::Usb)).chain(devices.iter()) {
        if !unique.iter().any(|u| u.udid == d.udid) {
            unique.push(d);
        }
    }
    if unique.is_empty() {
        return Err("This Mac can't see your iPhone. Plug it in with a cable that carries data (some cables only charge) and unlock it. Tap Trust if the iPhone asks. When it shows in the Finder sidebar, try again.".into());
    }
    if udids.is_empty() {
        return Ok(vec![unique[0]]);
    }
    let chosen: Vec<_> = unique.into_iter().filter(|d| udids.contains(&d.udid)).collect();
    if chosen.is_empty() {
        return Err("The iPhone you chose isn't connected any more. Plug it in, unlock it and choose it again.".into());
    }
    Ok(chosen)
}

/// The name the iPhone's owner gave it ("Nick's iPhone"), when it says.
async fn device_name(provider: &impl IdeviceProvider) -> Option<String> {
    let mut lockdown = LockdownClient::connect(provider).await.ok()?;
    lockdown.get_value(Some("DeviceName"), None).await.ok()?.as_string().map(str::to_string)
}

/// The iPhones this Mac can see, each once: `{"devices":[{"udid","name","wifi"}]}`.
pub async fn list_devices() -> Result<Value, String> {
    let mut usbmuxd = UsbmuxdConnection::default().await.map_err(|e| plain(&e))?;
    let devices = usbmuxd.get_devices().await.map_err(|e| plain(&e))?;
    let chosen = match pick_devices(&devices, &[]) {
        Ok(_) => {
            let mut unique: Vec<&idevice::usbmuxd::UsbmuxdDevice> = Vec::new();
            for d in devices.iter().filter(|d| matches!(d.connection_type, Connection::Usb)).chain(devices.iter()) {
                if !unique.iter().any(|u| u.udid == d.udid) {
                    unique.push(d);
                }
            }
            unique
        }
        Err(_) => Vec::new(),
    };
    let addr = UsbmuxdAddr::from_env_var().map_err(|e| e.to_string())?;
    let mut out = Vec::new();
    for d in chosen {
        let name = device_name(&d.to_provider(addr.clone(), "Sideload")).await.unwrap_or_else(|| "iPhone".into());
        out.push(json!({"udid": d.udid, "name": name, "wifi": !matches!(d.connection_type, Connection::Usb)}));
    }
    Ok(json!({"devices": out}))
}

/// An error with the reasons underneath it ("device socket io failed: received fatal alert: …"),
/// so a failed secure connection says why it failed.
pub fn with_causes(e: &(dyn std::error::Error + 'static)) -> String {
    let mut parts = vec![plain(&e)];
    let mut source = e.source();
    while let Some(inner) = source {
        let text = plain(&inner);
        if !text.is_empty() && !parts.contains(&text) {
            parts.push(text);
        }
        source = inner.source();
    }
    parts.join(": ")
}

/// What an install failure means, in words a person can act on.
fn install_error(detail: &str) -> String {
    let d = detail.to_lowercase();
    if d.contains("does not have pairing file") {
        format!("This Mac is no longer paired with your iPhone. Unplug the iPhone, plug it back in, unlock it and tap Trust (Finder may ask too), then try again. ({detail})")
    } else if d.contains("lockdown session") || d.contains("socket") {
        format!("The iPhone stopped the connection. On your Mac, open Sideload, connect this iPhone with a cable and click Put on iPhone again, then try once more. ({detail})")
    } else if d.contains("app id") {
        format!("Apple's limit on apps for this Apple ID was reached. With a free Apple ID you can have 3 apps and register 10 a week. Remove an app you installed this way, or wait a few days. ({detail})")
    } else {
        format!("Install didn't finish. ({detail})")
    }
}

/// The folder of Sideload's own connection inside the app.
const CONNECTION_DIR: &str = "/PlugIns/SideloadTunnel.appex/";
/// Apple's code for the Network Extensions (VPN) capability on an app ID.
const NETWORK_EXTENSIONS: &str = "NWEXT04537";

/// For an app that carries Sideload's own connection: on a paid developer account, registers
/// the app and the connection and switches the VPN capability on for both (returns true). On a
/// free account, or if anything fails, returns a copy without the connection (and false), so
/// the app still installs, without it.
async fn prepare_connection(dev: &mut DeveloperSession, ipa: PathBuf) -> (PathBuf, bool) {
    let Some(main_id) = connection_app_id(&ipa) else { return (ipa, false) };
    match enable_vpn_capability(dev, &main_id).await {
        Ok(()) => (ipa, true),
        Err(e) => {
            tracing::info!("Own connection not available, leaving it out: {e}");
            match without_connection(&ipa) {
                Ok(stripped) => (stripped, false),
                Err(_) => (ipa, false),
            }
        }
    }
}

/// The app's bundle identifier, if the app carries Sideload's own connection.
fn connection_app_id(ipa: &Path) -> Option<String> {
    let mut archive = zip::ZipArchive::new(std::fs::File::open(ipa).ok()?).ok()?;
    let names: Vec<String> = archive.file_names().map(str::to_string).collect();
    if !names.iter().any(|n| n.contains(CONNECTION_DIR)) {
        return None;
    }
    let info = names.iter().find(|n| {
        n.strip_prefix("Payload/")
            .and_then(|rest| rest.split_once(".app/"))
            .is_some_and(|(_, file)| file == "Info.plist")
    })?;
    let mut bytes = Vec::new();
    archive.by_name(info).ok()?.read_to_end(&mut bytes).ok()?;
    let plist = plist::Value::from_reader(std::io::Cursor::new(bytes)).ok()?;
    plist.as_dictionary()?.get("CFBundleIdentifier")?.as_string().map(str::to_string)
}

async fn enable_vpn_capability(dev: &mut DeveloperSession, main_id: &str) -> Result<(), String> {
    let team = dev
        .list_teams()
        .await
        .map_err(|e| e.to_string())?
        .into_iter()
        .next()
        .ok_or("No developer team")?;
    let main = format!("{main_id}.{}", team.team_id);
    // The app first: on a free account this is where it fails, before a second app ID is used.
    for (identifier, name) in [(main.clone(), "Sideload"), (format!("{main}.Tunnel"), "SideloadConnection")] {
        let existing = dev.list_app_ids(&team, None).await.map_err(|e| e.to_string())?;
        let app_id = match existing.app_ids.into_iter().find(|a| a.identifier == identifier) {
            Some(a) => a,
            None => dev.add_app_id(&team, name, &identifier, None).await.map_err(|e| e.to_string())?,
        };
        let enabled = app_id.features.get(NETWORK_EXTENSIONS).and_then(plist::Value::as_boolean) == Some(true);
        if !enabled {
            let mut features = plist::Dictionary::new();
            features.insert(NETWORK_EXTENSIONS.to_string(), plist::Value::Boolean(true));
            let updated = dev
                .update_app_id(&team, &app_id, features, None)
                .await
                .map_err(|e| e.to_string())?;
            if updated.features.get(NETWORK_EXTENSIONS).and_then(plist::Value::as_boolean) != Some(true) {
                return Err("VPN capability not granted".into());
            }
        }
    }
    Ok(())
}

/// A copy of the .ipa without Sideload's own connection.
/// The app without its Apple Watch app, or `None` when it has none.
fn without_watch_app(ipa: &Path) -> Option<PathBuf> {
    let is_watch = |name: &str| {
        name.strip_prefix("Payload/")
            .and_then(|rest| rest.split_once(".app/"))
            .is_some_and(|(_, inner)| inner.starts_with("Watch/"))
    };
    let mut archive = zip::ZipArchive::new(std::fs::File::open(ipa).ok()?).ok()?;
    if !archive.file_names().any(is_watch) {
        return None;
    }
    let out_path = std::env::temp_dir().join(format!("Sideload-{}.ipa", uuid::Uuid::new_v4()));
    let mut writer = zip::ZipWriter::new(std::fs::File::create(&out_path).ok()?);
    for i in 0..archive.len() {
        let entry = archive.by_index_raw(i).ok()?;
        if is_watch(entry.name()) {
            continue;
        }
        writer.raw_copy_file(entry).ok()?;
    }
    writer.finish().ok()?;
    tracing::info!("Left out the app's Apple Watch app");
    Some(out_path)
}

fn without_connection(ipa: &Path) -> Result<PathBuf, String> {
    let mut archive = zip::ZipArchive::new(std::fs::File::open(ipa).map_err(|e| e.to_string())?)
        .map_err(|e| e.to_string())?;
    let out_path = std::env::temp_dir().join("Sideload-without-connection.ipa");
    let mut writer = zip::ZipWriter::new(std::fs::File::create(&out_path).map_err(|e| e.to_string())?);
    for i in 0..archive.len() {
        let entry = archive.by_index_raw(i).map_err(|e| e.to_string())?;
        if entry.name().contains(CONNECTION_DIR) {
            continue;
        }
        writer.raw_copy_file(entry).map_err(|e| e.to_string())?;
    }
    writer.finish().map_err(|e| e.to_string())?;
    Ok(out_path)
}

/// Makes a new pairing with the iPhone (it asks "Trust This Computer?"), checks it works, turns
/// on Wi-Fi connections with it, and returns it as a pairing file.
async fn new_pairing(
    provider: &impl IdeviceProvider,
    usbmuxd: &mut UsbmuxdConnection,
    udid: &str,
) -> Result<Vec<u8>, String> {
    // Its own identity, not the Mac's: the iPhone keeps one pairing per computer identity, so
    // reusing the Mac's (from usbmuxd) replaced the Mac's own pairing and cut the Mac off.
    let _ = usbmuxd;
    let buid = uuid::Uuid::new_v4().to_string().to_uppercase();
    let host_id = uuid::Uuid::new_v4().to_string().to_uppercase();
    let mut lockdown = LockdownClient::connect(provider).await.map_err(|e| e.to_string())?;
    let mut pairing = tokio::time::timeout(
        std::time::Duration::from_secs(120),
        lockdown.pair(host_id, buid, Some("Sideload")),
    )
    .await
    .map_err(|_| "No answer from the iPhone. Did it ask to Trust this computer?".to_string())?
    .map_err(|e| e.to_string())?;
    pairing.udid = Some(udid.to_string());
    let pairing = pairing;

    // Check it before using it, and turn on Wi-Fi connections with it.
    // Checked as the iPhone will read it: written out and read back.
    let pairing = PairingFile::from_bytes(&pairing.serialize().map_err(|e| e.to_string())?)
        .map_err(|e| format!("The new pairing couldn't be read back: {}", with_causes(&e)))?;
    let mut lockdown = LockdownClient::connect(provider).await.map_err(|e| e.to_string())?;
    lockdown.start_session(&pairing).await.map_err(|e| with_causes(&e))?;
    // Without these the iPhone refuses this pairing over its connection (it drops the
    // secure session), so a failure here stops the setup instead of failing later on the iPhone.
    lockdown
        .set_value("EnableWifiConnections", true.into(), Some("com.apple.mobile.wireless_lockdown"))
        .await
        .map_err(|e| format!("Couldn't allow Sideload to connect without the cable: {e}"))?;
    if let Err(e) = lockdown
        .set_value("EnableWifiDebugging", true.into(), Some("com.apple.mobile.wireless_lockdown"))
        .await
    {
        tracing::warn!("Couldn't turn on Wi-Fi debugging: {e}");
    }
    pairing.serialize().map_err(|e| e.to_string())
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

/// A copy of the .ipa with `pairing.plist` (and `mailbox.key`, when given) added inside the
/// app, which the iPhone version of Sideload reads on first launch. Signing happens
/// afterwards, so the files are covered by it.
pub fn with_pairing_file(ipa: &Path, pairing: &[u8], mailbox_key: Option<&str>) -> Result<PathBuf, String> {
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
    let key_name = format!("{app_dir}mailbox.key");
    for i in 0..archive.len() {
        let entry = archive.by_index_raw(i).map_err(|e| e.to_string())?;
        if entry.name() == pairing_name || entry.name() == key_name {
            continue;
        }
        writer.raw_copy_file(entry).map_err(|e| e.to_string())?;
    }
    writer
        .start_file(pairing_name, zip::write::SimpleFileOptions::default())
        .map_err(|e| e.to_string())?;
    writer.write_all(pairing).map_err(|e| e.to_string())?;
    if let Some(key) = mailbox_key.map(str::trim).filter(|k| !k.is_empty()) {
        writer
            .start_file(key_name, zip::write::SimpleFileOptions::default())
            .map_err(|e| e.to_string())?;
        writer.write_all(key.as_bytes()).map_err(|e| e.to_string())?;
    }
    writer.finish().map_err(|e| e.to_string())?;
    Ok(out_path)
}

/// Packs an installed app folder (`Something.app`) into an .ipa, so the iPhone version of
/// Sideload can renew itself: it signs and installs its own copy again.
///
/// Signing added the team ID to the bundle identifiers (`co.capemount.sideload.phone.TEAMID`).
/// They're put back to the originals here, so renewing replaces this copy of Sideload instead
/// of installing a second one.
pub fn pack_app(app_dir: &Path, out: &Path) -> Result<(), String> {
    let name = app_dir.file_name().and_then(|n| n.to_str()).ok_or("Bad app folder")?.to_string();
    let team = std::fs::read(app_dir.join("Info.plist"))
        .ok()
        .and_then(|b| bundle_id(&b))
        .and_then(|id| team_suffix(&id));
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
                if let Some(team) = &team
                    && path.file_name().is_some_and(|n| n == "Info.plist")
                    && let Some(fixed) = without_team(&bytes, team)
                {
                    bytes = fixed;
                }
                writer.write_all(&bytes).map_err(|e| e.to_string())?;
            }
        }
    }
    writer.finish().map_err(|e| e.to_string())?;
    Ok(())
}

/// An app file's name, version and bundle ID, for showing it before it's installed. Its icon
/// (the largest PNG named in its Info.plist, or an AppIcon/Icon PNG) is written to `icon_out`,
/// and `icon` says whether one was found.
pub fn app_info(ipa: &Path, icon_out: &Path) -> Result<Value, String> {
    let mut archive = zip::ZipArchive::new(std::fs::File::open(ipa).map_err(|e| e.to_string())?)
        .map_err(|_| "This isn't an app file (.ipa).".to_string())?;
    let names: Vec<String> = archive.file_names().map(str::to_string).collect();
    // The main app: "Payload/<name>.app/Info.plist", not one nested inside it.
    let info_name = names
        .iter()
        .find(|n| {
            n.strip_prefix("Payload/")
                .and_then(|rest| rest.split_once(".app/"))
                .is_some_and(|(app, file)| !app.contains('/') && file == "Info.plist")
        })
        .ok_or("No app inside this file.")?
        .clone();
    let app_dir = info_name.trim_end_matches("Info.plist").to_string();
    let mut bytes = Vec::new();
    archive.by_name(&info_name).map_err(|e| e.to_string())?.read_to_end(&mut bytes).map_err(|e| e.to_string())?;
    let plist = plist::Value::from_reader(std::io::Cursor::new(bytes)).map_err(|e| e.to_string())?;
    let dict = plist.as_dictionary().ok_or("Unreadable app information.")?;
    let text = |key: &str| dict.get(key).and_then(|v| v.as_string()).map(str::to_string);
    let name = text("CFBundleDisplayName").or_else(|| text("CFBundleName")).unwrap_or_default();
    let version = text("CFBundleShortVersionString").unwrap_or_default();

    // Icon base names, e.g. "AppIcon60x60", from every place Info.plist lists them.
    let mut bases: Vec<String> = Vec::new();
    let mut collect = |v: Option<&plist::Value>| {
        if let Some(arr) = v.and_then(|v| v.as_array()) {
            bases.extend(arr.iter().filter_map(|x| x.as_string()).map(|s| s.trim_end_matches(".png").to_string()));
        }
    };
    for key in ["CFBundleIcons", "CFBundleIcons~ipad"] {
        let primary = dict.get(key).and_then(|v| v.as_dictionary()).and_then(|d| d.get("CFBundlePrimaryIcon"));
        collect(primary.and_then(|p| p.as_dictionary()).and_then(|p| p.get("CFBundleIconFiles")));
    }
    collect(dict.get("CFBundleIconFiles"));
    if let Some(file) = text("CFBundleIconFile") {
        bases.push(file.trim_end_matches(".png").to_string());
    }
    let in_app = |n: &str| n.strip_prefix(app_dir.as_str()).filter(|f| !f.contains('/') && f.ends_with(".png")).map(str::to_string);
    let mut candidates: Vec<String> = names
        .iter()
        .filter(|n| in_app(n).is_some_and(|f| bases.iter().any(|b| !b.is_empty() && f.starts_with(b.as_str()))))
        .cloned()
        .collect();
    if candidates.is_empty() {
        candidates = names
            .iter()
            .filter(|n| in_app(n).is_some_and(|f| f.starts_with("AppIcon") || f.starts_with("Icon")))
            .cloned()
            .collect();
    }
    let best = candidates
        .iter()
        .max_by_key(|n| archive.by_name(n).map(|f| f.size()).unwrap_or(0))
        .cloned();
    let mut icon = false;
    if let Some(best) = best {
        let mut png = Vec::new();
        if archive.by_name(&best).and_then(|mut f| f.read_to_end(&mut png).map_err(Into::into)).is_ok()
            && std::fs::write(icon_out, &png).is_ok()
        {
            icon = true;
        }
    }
    Ok(json!({
        "name": name,
        "version": version,
        "bundle_id": text("CFBundleIdentifier").unwrap_or_default(),
        "size": std::fs::metadata(ipa).map(|m| m.len()).unwrap_or(0),
        "icon": icon,
    }))
}

fn bundle_id(info_plist: &[u8]) -> Option<String> {
    let plist = plist::Value::from_reader(std::io::Cursor::new(info_plist)).ok()?;
    plist.as_dictionary()?.get("CFBundleIdentifier")?.as_string().map(str::to_string)
}

/// The team ID signing appended to a bundle identifier: a last part of 10 capitals and digits.
fn team_suffix(id: &str) -> Option<String> {
    let last = id.rsplit('.').next()?;
    (last.len() == 10 && last.chars().all(|c| c.is_ascii_uppercase() || c.is_ascii_digit())).then(|| last.to_string())
}

/// The Info.plist with `.TEAMID` taken out of its bundle identifier, or None if it has none.
fn without_team(info_plist: &[u8], team: &str) -> Option<Vec<u8>> {
    let mut plist = plist::Value::from_reader(std::io::Cursor::new(info_plist)).ok()?;
    let dict = plist.as_dictionary_mut()?;
    let id = dict.get("CFBundleIdentifier")?.as_string()?.to_string();
    let suffix = format!(".{team}");
    if !id.contains(&suffix) {
        return None;
    }
    dict.insert("CFBundleIdentifier".into(), plist::Value::String(id.replacen(&suffix, "", 1)));
    let mut out = Vec::new();
    plist.to_writer_binary(&mut out).ok()?;
    Some(out)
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
        let with = with_pairing_file(&ipa, b"pairing", Some("abc123")).unwrap();

        let mut zip = zip::ZipArchive::new(std::fs::File::open(with).unwrap()).unwrap();
        let mut names: Vec<String> = zip.file_names().map(str::to_string).collect();
        names.sort();
        assert!(names.contains(&"Payload/Sideload.app/Info.plist".to_string()), "{names:?}");
        assert!(names.contains(&"Payload/Sideload.app/Frameworks/lib.dylib".to_string()), "{names:?}");
        let mut pairing = String::new();
        zip.by_name("Payload/Sideload.app/pairing.plist").unwrap().read_to_string(&mut pairing).unwrap();
        assert_eq!(pairing, "pairing");
        let mut key = String::new();
        zip.by_name("Payload/Sideload.app/mailbox.key").unwrap().read_to_string(&mut key).unwrap();
        assert_eq!(key, "abc123");
    }

    #[test]
    fn reads_an_app_files_name_version_and_icon() {
        let dir = std::env::temp_dir().join("sideload-test-info");
        let _ = std::fs::remove_dir_all(&dir);
        let app = dir.join("Smarty.app");
        std::fs::create_dir_all(app.join("Frameworks/Inner.app")).unwrap();
        let mut d = plist::Dictionary::new();
        d.insert("CFBundleIdentifier".into(), plist::Value::String("com.example.smarty".into()));
        d.insert("CFBundleDisplayName".into(), plist::Value::String("Smarty".into()));
        d.insert("CFBundleShortVersionString".into(), plist::Value::String("0.2.1".into()));
        let mut primary = plist::Dictionary::new();
        primary.insert("CFBundleIconFiles".into(), plist::Value::Array(vec![plist::Value::String("AppIcon60x60".into())]));
        let mut icons = plist::Dictionary::new();
        icons.insert("CFBundlePrimaryIcon".into(), plist::Value::Dictionary(primary));
        d.insert("CFBundleIcons".into(), plist::Value::Dictionary(icons));
        let mut out = Vec::new();
        plist::Value::Dictionary(d).to_writer_binary(&mut out).unwrap();
        std::fs::write(app.join("Info.plist"), out).unwrap();
        std::fs::write(app.join("AppIcon60x60@2x.png"), b"small").unwrap();
        std::fs::write(app.join("AppIcon60x60@3x.png"), b"the biggest icon").unwrap();
        std::fs::write(app.join("Frameworks/Inner.app/Info.plist"), b"not this one").unwrap();

        let ipa = dir.join("Smarty.ipa");
        pack_app(&app, &ipa).unwrap();
        let icon = dir.join("icon.png");
        let info = app_info(&ipa, &icon).unwrap();
        assert_eq!(info["name"], "Smarty");
        assert_eq!(info["version"], "0.2.1");
        assert_eq!(info["bundle_id"], "com.example.smarty");
        assert_eq!(info["icon"], true);
        assert_eq!(std::fs::read(&icon).unwrap(), b"the biggest icon");
    }

    #[test]
    fn errors_come_out_plain() {
        let raw = "Failed to start lockdown session\n├ /Users/runner/.cargo/registry/src/x/isideload-0.5.2/src/util/device.rs:25\n│\n● device socket io failed\n╰ /Users/runner/.cargo/registry/src/x/isideload-0.5.2/src/util/device.rs:25";
        assert_eq!(plain(&raw), "Failed to start lockdown session: device socket io failed");
        assert!(install_error(&plain(&raw)).starts_with("The iPhone stopped the connection."));
    }

    fn info(id: &str) -> Vec<u8> {
        let mut dict = plist::Dictionary::new();
        dict.insert("CFBundleIdentifier".into(), plist::Value::String(id.into()));
        let mut out = Vec::new();
        plist::Value::Dictionary(dict).to_writer_binary(&mut out).unwrap();
        out
    }

    #[test]
    fn renewing_puts_the_original_bundle_ids_back_and_finds_the_connection() {
        let dir = std::env::temp_dir().join("sideload-test-renew");
        let _ = std::fs::remove_dir_all(&dir);
        let app = dir.join("Sideload.app");
        let appex = app.join("PlugIns/SideloadTunnel.appex");
        std::fs::create_dir_all(&appex).unwrap();
        std::fs::write(app.join("Info.plist"), info("co.capemount.sideload.phone.AB12CD34EF")).unwrap();
        std::fs::write(appex.join("Info.plist"), info("co.capemount.sideload.phone.AB12CD34EF.Tunnel")).unwrap();

        let ipa = dir.join("Sideload.ipa");
        pack_app(&app, &ipa).unwrap();
        let mut zip = zip::ZipArchive::new(std::fs::File::open(&ipa).unwrap()).unwrap();
        let read = |zip: &mut zip::ZipArchive<std::fs::File>, name: &str| {
            let mut b = Vec::new();
            zip.by_name(name).unwrap().read_to_end(&mut b).unwrap();
            bundle_id(&b).unwrap()
        };
        assert_eq!(read(&mut zip, "Payload/Sideload.app/Info.plist"), "co.capemount.sideload.phone");
        assert_eq!(
            read(&mut zip, "Payload/Sideload.app/PlugIns/SideloadTunnel.appex/Info.plist"),
            "co.capemount.sideload.phone.Tunnel"
        );
        assert_eq!(connection_app_id(&ipa).as_deref(), Some("co.capemount.sideload.phone"));

        let stripped = without_connection(&ipa).unwrap();
        assert_eq!(connection_app_id(&stripped), None);
        let zip = zip::ZipArchive::new(std::fs::File::open(&stripped).unwrap()).unwrap();
        assert!(zip.file_names().any(|n| n == "Payload/Sideload.app/Info.plist"));
        assert!(!zip.file_names().any(|n| n.contains("SideloadTunnel")));
    }
}

#[cfg(test)]
mod watch_tests {
    use std::io::Write;

    #[test]
    fn leaves_out_only_the_watch_app() {
        let dir = std::env::temp_dir().join(format!("wt-{}", uuid::Uuid::new_v4()));
        std::fs::create_dir_all(&dir).unwrap();
        let ipa = dir.join("a.ipa");
        let mut w = zip::ZipWriter::new(std::fs::File::create(&ipa).unwrap());
        for name in ["Payload/A.app/Info.plist", "Payload/A.app/Watch/W.app/Info.plist", "Payload/A.app/PlugIns/E.appex/Info.plist"] {
            w.start_file(name, zip::write::SimpleFileOptions::default()).unwrap();
            w.write_all(b"x").unwrap();
        }
        w.finish().unwrap();
        let out = super::without_watch_app(&ipa).expect("has a watch app");
        let names: Vec<String> = zip::ZipArchive::new(std::fs::File::open(out).unwrap()).unwrap().file_names().map(str::to_string).collect();
        assert!(names.contains(&"Payload/A.app/Info.plist".to_string()));
        assert!(names.contains(&"Payload/A.app/PlugIns/E.appex/Info.plist".to_string()));
        assert!(!names.iter().any(|n| n.contains("/Watch/")));
        // An app without a Watch app is left as it is.
        let plain = dir.join("b.ipa");
        let mut w = zip::ZipWriter::new(std::fs::File::create(&plain).unwrap());
        w.start_file("Payload/B.app/Info.plist", zip::write::SimpleFileOptions::default()).unwrap();
        w.finish().unwrap();
        assert!(super::without_watch_app(&plain).is_none());
    }
}
