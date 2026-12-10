use crate::{api::library::valid_address, http::routed_clients};
use courierust::courierust_bytes::Bytes;
use courierust::courierust_client::Client;
use courierust::courierust_http::method::Method;
use std::fs::File;
use std::io::{self, Read, Seek, SeekFrom};
use std::path::Path;
use std::sync::Mutex;

pub(super) const BLOCK: usize = 256 * 1024;

struct CachedBlock {
    start: usize,
    data: Bytes,
}

pub(super) struct Remote {
    client: Client,
    url: String,
    etag: Option<String>,
    blocks: [Mutex<Option<CachedBlock>>; 4],
}

pub(super) enum Source {
    File(Mutex<File>),
    Https(Box<Remote>),
}

impl Source {
    pub fn open(source: String, size: usize, route: &str) -> io::Result<Self> {
        if Path::new(&source).is_absolute() {
            let file = File::open(source)?;
            if file.metadata()?.len() != size as u64 {
                return Err(io::Error::other("encrypted file size changed"));
            }
            return Ok(Self::File(Mutex::new(file)));
        }
        if !valid_address(&source) {
            return Err(io::Error::other("expected a publisher HTTPS URL"));
        }
        for client in routed_clients(route) {
            if let Ok((prefix, etag)) = fetch(&client, &source, size, 0, size.min(4096), None) {
                let mut remote = Remote::new(client, source, etag);
                remote.blocks[0] = Mutex::new(Some(CachedBlock {
                    start: 0,
                    data: prefix,
                }));
                return Ok(Self::Https(Box::new(remote)));
            }
        }
        Err(io::Error::other(
            "publisher did not return the requested byte range",
        ))
    }

    pub fn read(&self, size: usize, start: usize, buffer: &mut [u8]) -> io::Result<()> {
        if start > size || buffer.len() > size - start {
            return Err(io::Error::other("read outside MP4"));
        }
        if buffer.is_empty() {
            return Ok(());
        }
        match self {
            Self::File(file) => {
                let mut file = file.lock().map_err(|_| io::Error::other("file lock"))?;
                file.seek(SeekFrom::Start(start as u64))?;
                file.read_exact(buffer)
            }
            Self::Https(remote) => remote.read(size, start, buffer),
        }
    }
}

impl Remote {
    fn new(client: Client, url: String, etag: Option<String>) -> Self {
        Self {
            client,
            url,
            etag,
            blocks: Default::default(),
        }
    }

    fn read(&self, size: usize, mut pos: usize, mut out: &mut [u8]) -> io::Result<()> {
        while !out.is_empty() {
            let index = pos / BLOCK;
            let start = index * BLOCK;
            let offset = pos - start;
            let count = out.len().min(BLOCK - offset);
            let (dest, rest) = out.split_at_mut(count);
            let mut slot = self.blocks[index % self.blocks.len()]
                .lock()
                .map_err(|_| io::Error::other("block lock"))?;
            if let Some(bytes) = slot
                .as_ref()
                .filter(|b| b.start == start)
                .and_then(|b| b.data.get(offset..offset + count))
            {
                dest.copy_from_slice(bytes);
            } else if let Some(tag) = &self.etag {
                let (data, _) = fetch(
                    &self.client,
                    &self.url,
                    size,
                    start,
                    BLOCK.min(size - start),
                    Some(tag),
                )?;
                dest.copy_from_slice(&data[offset..offset + count]);
                *slot = Some(CachedBlock { start, data });
            } else {
                drop(slot);
                let (data, _) = fetch(&self.client, &self.url, size, pos, count, None)?;
                dest.copy_from_slice(&data);
            }
            pos += count;
            out = rest;
        }
        Ok(())
    }
}

fn fetch(
    client: &Client,
    url: &str,
    size: usize,
    start: usize,
    len: usize,
    etag: Option<&str>,
) -> io::Result<(Bytes, Option<String>)> {
    if len == 0 || start >= size || len > size - start {
        return Err(io::Error::other("invalid upstream range"));
    }
    let range = format!("{start}-{}", start + len - 1);
    let mut req = client
        .request(url, Method::GET)
        .header("range", format!("bytes={range}"))
        .header("cache-control", "no-store")
        .header("accept-encoding", "identity");
    if let Some(tag) = etag {
        req = req.header("if-match", tag);
    }
    let response = req
        .send()
        .map_err(|_| io::Error::other("publisher request failed"))?;
    let header = |name: &str| response.headers.get(name).and_then(|h| h.to_str().ok());
    if response.status.as_u16() != 206
        || header("content-range") != Some(&format!("bytes {range}/{size}"))
        || header("content-encoding").is_some_and(|v| !v.eq_ignore_ascii_case("identity"))
    {
        return Err(io::Error::other("invalid publisher range response"));
    }
    let tag = header("etag")
        .filter(|v| v.starts_with('"') && v.ends_with('"'))
        .map(str::to_owned);
    if etag.is_some() && tag.as_deref() != etag {
        return Err(io::Error::other("publisher media changed during playback"));
    }
    let body = response
        .body
        .collect_limited(len)
        .map_err(|_| io::Error::other("invalid publisher body"))?;
    if body.len() != len {
        return Err(io::Error::other("short publisher range"));
    }
    Ok((body, tag))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::cenc::movie::Movie;
    use crate::media_range::byte_range;
    use courierust::courierust_body::Body;
    use courierust::courierust_http::{request::Request, response::Response};
    use courierust::courierust_server::Server;
    use std::sync::{
        Arc,
        atomic::{AtomicUsize, Ordering},
    };

    #[test]
    fn seeks_over_upstream_ranges_and_checks_the_representation() {
        let sample = include_bytes!("../../tests/data/cenc-av.mp4");
        // Valid version-zero PSSH with an extended size and a 16-byte system ID.
        let mut input = sample.to_vec();
        input.extend_from_slice(b"\0\0\0\x01pssh");
        input.extend_from_slice(&40u64.to_be_bytes());
        input.extend_from_slice(&[0; 4]);
        input.extend_from_slice(&[0xaa; 16]);
        input.extend_from_slice(&[0; 4]);
        let size = input.len();
        let server = Server::bind("127.0.0.1:0").unwrap();
        let url = format!("http://{}/test.mp4", server.local_addr().unwrap());
        let reads = Arc::new(AtomicUsize::new(0));
        let observed = reads.clone();
        let server = server
            .serve_background(move |req: Request<Body>| {
                observed.fetch_add(1, Ordering::Relaxed);
                assert_eq!(
                    req.headers.get("cache-control").unwrap().to_str().unwrap(),
                    "no-store"
                );
                assert_eq!(
                    req.headers.get("if-match").unwrap().to_str().unwrap(),
                    "\"v1\""
                );
                let range = req.headers.get("range").unwrap().to_str().unwrap();
                let (lo, hi) = byte_range(range, size as u64).unwrap();
                let mut reply = Response::with_status(206.into());
                reply.headers.insert(
                    "content-range".into(),
                    format!("bytes {lo}-{hi}/{size}").into(),
                );
                let tag = if req.uri.path() == "/changed" {
                    "\"v2\""
                } else {
                    "\"v1\""
                };
                reply.headers.insert("etag".into(), tag.into());
                reply.body = input[lo as usize..=hi as usize].to_vec().into();
                reply
            })
            .unwrap();
        let client = Client::new();
        let tag = Some("\"v1\"".to_string());
        assert!(
            fetch(
                &client,
                &url.replace("test.mp4", "changed"),
                size,
                1,
                1,
                tag.as_deref()
            )
            .is_err()
        );
        assert!(fetch(&client, &url, size + 1, 1, 1, tag.as_deref()).is_err());
        let source = Source::Https(Box::new(Remote::new(client, url, tag)));
        let before = reads.load(Ordering::Relaxed);
        let movie = Movie::open(source, size, |_| {
            crate::cenc::license::from_hex(
                r#"{"101112131415161718191a1b1c1d1e1f":"000102030405060708090a0b0c0d0e0f"}"#,
            )
        })
        .unwrap();
        assert_eq!(reads.load(Ordering::Relaxed) - before, 1);
        let mut tail = [0; 32];
        movie.read(sample.len() - tail.len(), &mut tail).unwrap();
        assert_ne!(tail[..], sample[sample.len() - tail.len()..]);
        let mut expected = b"\0\0\0\x01free".to_vec();
        expected.extend_from_slice(&40u64.to_be_bytes());
        expected.resize(40, 0);
        for (i, expected) in expected.into_iter().enumerate() {
            let mut byte = [0];
            movie.read(sample.len() + i, &mut byte).unwrap();
            assert_eq!(byte[0], expected);
        }
        assert_eq!(reads.load(Ordering::Relaxed) - before, 1);
        drop(movie);
        server.stop();
        server.join().unwrap();
    }
}
