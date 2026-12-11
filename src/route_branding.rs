use base::config::keys;
use hbb_common::config;

// Also names the install folder and Windows service: letters, digits, '-' and '_' only.
pub const APP_NAME: &str = "RouteRemote";
// DNS-only record to the Route public IP (NAT TCP 21115-21117, UDP 21116).
// The OSS server only accepts ID registration over UDP, so WebSocket stays off.
const SERVER_HOST: &str = "rd.routesecurity.com.br";
const SERVER_KEY: &str = "EnpyC9rhNBgLaA4rNItnQtGcGzK0v8KG02zoyTQHTlQ=";
// Session/file/alarm audits and heartbeats go to the Route portal over HTTPS
// (Cloudflare tunnel), so clients outside the LAN report without opening 21114.
const API_SERVER: &str = "https://rustdesk.routesecurity.com.br";

// Server settings are overridden (not defaults) so a support client always
// reaches the Route Security server.
pub fn apply() {
    *config::APP_NAME.write().unwrap() = APP_NAME.to_owned();
    {
        let mut overwrite = config::OVERWRITE_SETTINGS.write().unwrap();
        overwrite.insert(
            keys::OPTION_CUSTOM_RENDEZVOUS_SERVER.to_owned(),
            SERVER_HOST.to_owned(),
        );
        overwrite.insert(keys::OPTION_RELAY_SERVER.to_owned(), SERVER_HOST.to_owned());
        overwrite.insert(keys::OPTION_KEY.to_owned(), SERVER_KEY.to_owned());
        overwrite.insert(keys::OPTION_API_SERVER.to_owned(), API_SERVER.to_owned());
        overwrite.insert(keys::OPTION_ALLOW_WEBSOCKET.to_owned(), "N".to_owned());
    }
    // Updates come only from the Route portal, signed with the Route key
    // (update_metadata.rs), so auto-update is on by default.
    config::DEFAULT_SETTINGS
        .write()
        .unwrap()
        .insert(keys::OPTION_ALLOW_AUTO_UPDATE.to_owned(), "Y".to_owned());
    config::DEFAULT_LOCAL_SETTINGS
        .write()
        .unwrap()
        .insert(keys::OPTION_THEME.to_owned(), "dark".to_owned());
    config::BUILTIN_SETTINGS
        .write()
        .unwrap()
        .insert(keys::OPTION_HIDE_POWERED_BY_ME.to_owned(), "Y".to_owned());
}

// Machine-list import (Route panel CSV or another technician's export): adds the
// peer to the recent list. An existing peer only gets the alias; its saved
// password and settings are kept, and its info is filled only when empty.
pub fn import_peer(id: &str, alias: &str, username: &str, hostname: &str, platform: &str) -> bool {
    let id = id.trim();
    if id.is_empty()
        || id.len() > 64
        || !id
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_')
    {
        return false;
    }
    let mut peer = config::PeerConfig::load(id);
    let alias = alias.trim();
    if !alias.is_empty() {
        peer.options.insert("alias".to_owned(), alias.to_owned());
    }
    let info = &mut peer.info;
    if info.username.is_empty() && info.hostname.is_empty() && info.platform.is_empty() {
        info.username = username.trim().to_owned();
        info.hostname = hostname.trim().to_owned();
        info.platform = platform.trim().to_owned();
    }
    peer.store(id);
    true
}

// Auto-update through the Route portal. The portal answers the version check
// with https://UPDATE_HOST/UPDATE_DIR/<release id>; the signed rustdesk-update.json, its .sig
// and the installer live under that folder. Every request carries the device
// id + uuid, which the portal checks against the hbbs database before serving.
pub const UPDATE_HOST: &str = "rustdesk.routesecurity.com.br";
pub const UPDATE_DIR: &str = "atualizacao";
const UPDATE_CHECK_URL: &str = "https://rustdesk.routesecurity.com.br/api/atualizacao";

pub fn update_release_url_prefix(release_id: &str) -> String {
    format!("https://{UPDATE_HOST}/{UPDATE_DIR}/{release_id}/")
}

pub fn version_check_request() -> (serde_json::Value, String) {
    let request = serde_json::json!({
        "id": config::Config::get_id(),
        "uuid": crate::encode64(hbb_common::get_uuid()),
        "version": crate::VERSION,
        "os": std::env::consts::OS,
        "arch": std::env::consts::ARCH,
    });
    (request, UPDATE_CHECK_URL.to_owned())
}

pub fn update_auth_headers() -> reqwest::header::HeaderMap {
    use reqwest::header::{HeaderMap, HeaderValue};
    let mut headers = HeaderMap::new();
    for (name, value) in [
        ("x-route-id", config::Config::get_id()),
        ("x-route-uuid", crate::encode64(hbb_common::get_uuid())),
    ] {
        if let Ok(value) = HeaderValue::from_str(&value) {
            headers.insert(name, value);
        }
    }
    headers
}
