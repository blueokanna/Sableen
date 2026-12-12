use courierust::courierust_client::{
    Client, ClientConfig, RetryPolicy, TlsSettings, no_proxy_from_env,
};
use courierust::courierust_http::{method::Method, response::Response};
use courierust::courierust_tls::{RootStore, system_roots};
use std::sync::{LazyLock, Mutex};
use std::time::{Duration, Instant};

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
    client_with(proxy, no_proxy, MAX_PAGE, Duration::from_secs(5))
}

fn client_with(
    proxy: Option<String>,
    no_proxy: Vec<String>,
    max_body: usize,
    read_timeout: Duration,
) -> Client {
    Client::with_config(ClientConfig {
        tls: Some(TlsSettings {
            roots: ROOTS.clone(),
            ..TlsSettings::default()
        }),
        connect_timeout: Some(Duration::from_secs(4)),
        handshake_timeout: Some(Duration::from_secs(5)),
        read_timeout: Some(read_timeout),
        max_connections_per_host: 3,
        max_redirects: 0,
        max_body,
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
    routed_clients_with(route, MAX_PAGE, Duration::from_secs(5))
}

pub(crate) fn routed_clients_with(
    route: &str,
    max_body: usize,
    read_timeout: Duration,
) -> impl Iterator<Item = Client> + '_ {
    proxies(route).map(move |proxy| client_with(proxy, Vec::new(), max_body, read_timeout))
}

fn proxies(route: &str) -> impl Iterator<Item = Option<String>> + '_ {
    route
        .split(';')
        .map(str::trim)
        .filter_map(|entry| match entry {
            "DIRECT" => Some(None),
            entry => Some(Some(format!("http://{}", entry.strip_prefix("PROXY ")?))),
        })
}

struct ApiClient {
    proxy: Option<String>,
    max_body: usize,
    created: Instant,
    client: Client,
}

/// Reuse transports only for the fixed API origin. Each request still resolves
/// its route and supplies its own headers. Never cache proxy credentials.
pub(crate) fn api_clients(route: &str, max_body: usize) -> impl Iterator<Item = Client> + '_ {
    static CLIENTS: Mutex<Vec<ApiClient>> = Mutex::new(Vec::new());
    proxies(route).map(move |proxy| {
        let build = || client_with(proxy.clone(), Vec::new(), max_body, Duration::from_secs(12));
        if proxy.as_deref().is_some_and(|p| p.contains('@')) {
            return build();
        }
        let Ok(mut slots) = CLIENTS.lock() else {
            return build();
        };
        slots.retain(|slot| slot.created.elapsed() < Duration::from_secs(30));
        if let Some(slot) = slots
            .iter()
            .find(|s| s.proxy == proxy && s.max_body == max_body)
        {
            return slot.client.clone();
        }
        if slots.len() >= 4 {
            slots.remove(0);
        }
        let client = build();
        slots.push(ApiClient {
            proxy,
            max_body,
            created: Instant::now(),
            client: client.clone(),
        });
        client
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
        let get = || {
            client
                .request(url, Method::GET)
                .header("accept", accept)
                .header("cache-control", "no-store")
                .send()
        };
        let response = match get() {
            Ok(response)
                if matches!(response.status.as_u16(), 404 | 502 | 503 | 504)
                    && response.headers.get("retry-after").is_none() =>
            {
                drop(response);
                std::thread::sleep(Duration::from_secs(1));
                get()
            }
            other => other,
        };
        match response {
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
    let body = result
        .body
        .collect_limited(limit)
        .map_err(|_| "invalid or oversized response body")?;
    body.to_str()
        .map(str::to_owned)
        .map_err(|_| "response UTF-8".into())
}
use courierust::courierust_body::Body;

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::{BufRead, BufReader, Write};
    use std::net::TcpListener;

    #[test]
    fn publisher_recovers_from_a_temporary_404() {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let url = format!("http://{}/episode-17", listener.local_addr().unwrap());
        let server = std::thread::spawn(move || {
            for status in ["404 Not Found", "200 OK"] {
                let (mut stream, _) = listener.accept().unwrap();
                let mut lines = BufReader::new(&stream).lines();
                assert_eq!(lines.next().unwrap().unwrap(), "GET /episode-17 HTTP/1.1");
                for line in lines {
                    if line.unwrap().is_empty() {
                        break;
                    }
                }
                write!(
                    stream,
                    "HTTP/1.1 {status}\r\nContent-Length: 4\r\nConnection: close\r\n\r\npage"
                )
                .unwrap();
            }
        });
        assert_eq!(
            read_publisher_text(&url, "text/html", 1024, "DIRECT").unwrap(),
            "page"
        );
        server.join().unwrap();
    }
}
