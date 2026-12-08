use courierust::courierust_client::{
    Client, ClientConfig, RetryPolicy, TlsSettings, no_proxy_from_env,
};
use courierust::courierust_http::{method::Method, response::Response};
use courierust::courierust_tls::{RootStore, system_roots};
use std::sync::LazyLock;
use std::time::Duration;

pub(crate) const MAX_PAGE: usize = 2 << 20;

static ROOTS: LazyLock<RootStore> = LazyLock::new(|| {
    system_roots::load().unwrap_or_else(|_| {
        let mut roots = RootStore::new();
        for cert in webpki_root_certs::TLS_SERVER_ROOT_CERTS {
            roots.add_der(cert.as_ref().to_vec());
        }
        roots
    })
});

fn client(proxy: Option<String>, no_proxy: Vec<String>) -> Client {
    Client::with_config(ClientConfig {
        tls: Some(TlsSettings {
            roots: ROOTS.clone(),
            ..TlsSettings::default()
        }),
        connect_timeout: Some(Duration::from_secs(3)),
        handshake_timeout: Some(Duration::from_secs(4)),
        read_timeout: Some(Duration::from_secs(5)),
        max_redirects: 0,
        max_body: MAX_PAGE,
        user_agent: Some(concat!("Sableen/", env!("CARGO_PKG_VERSION")).into()),
        retry: Some(RetryPolicy {
            attempts: 2,
            ..RetryPolicy::default()
        }),
        proxy,
        no_proxy,
        ..ClientConfig::default()
    })
}

pub(crate) fn public_client() -> Client {
    let proxy = std::env::var("https_proxy")
        .or_else(|_| std::env::var("HTTPS_PROXY"))
        .ok()
        .filter(|value| !value.is_empty());
    client(proxy, no_proxy_from_env())
}

pub(crate) fn routed_clients(route: &str) -> impl Iterator<Item = Client> + '_ {
    route.split(';').map(str::trim).filter_map(|entry| {
        let proxy = match entry {
            "DIRECT" => None,
            entry => Some(format!("http://{}", entry.strip_prefix("PROXY ")?)),
        };
        Some(client(proxy, Vec::new()))
    })
}

pub(crate) fn read_publisher_text(
    url: &str,
    accept: &str,
    limit: usize,
    route: &str,
) -> Result<String, String> {
    let mut last_error = "no supported system proxy route".into();
    for client in routed_clients(route) {
        match client
            .request(url, Method::GET)
            .header("accept", accept)
            .header("cache-control", "no-store")
            .send()
        {
            Ok(response) => return text_body(response, limit),
            Err(error) => last_error = format!("request failed ({:?})", error.kind),
        }
    }
    Err(last_error)
}

pub(crate) fn read_text(client: &Client, url: &str, limit: usize) -> Result<String, String> {
    let result = client
        .request(url, Method::GET)
        .header("accept", "text/html")
        .send()
        .map_err(|error| format!("request failed ({:?})", error.kind))?;
    text_body(result, limit)
}

fn text_body(result: Response<Body>, limit: usize) -> Result<String, String> {
    let status = result.status.as_u16();
    if status != 200 {
        return Err(format!("HTTP {status}"));
    }
    let body = result.body.collect().map_err(|_| "invalid response body")?;
    if body.len() > limit {
        return Err("response size".into());
    }
    body.to_str()
        .map(str::to_owned)
        .map_err(|_| "response UTF-8".into())
}
use courierust::courierust_body::Body;
