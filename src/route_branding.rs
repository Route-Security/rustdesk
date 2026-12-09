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
        // The stock updater downloads the official RustDesk build, which would
        // replace Route Remote and drop the Route server. New versions are
        // distributed only through the Route download portal.
        overwrite.insert(keys::OPTION_ALLOW_AUTO_UPDATE.to_owned(), "N".to_owned());
    }
    config::DEFAULT_LOCAL_SETTINGS
        .write()
        .unwrap()
        .insert(keys::OPTION_THEME.to_owned(), "dark".to_owned());
}
