/// Open a seekable loopback stream for a CENC MP4 with publisher-supplied content keys.
pub fn open_cenc_playback(
    source: String,
    size: u32,
    keys_json: String,
    proxy_route: String,
) -> Result<String, String> {
    #[cfg(not(target_arch = "wasm32"))]
    {
        crate::cenc::open(source, size, keys_json, &proxy_route).map_err(|e| e.to_string())
    }
    #[cfg(target_arch = "wasm32")]
    {
        let _ = (source, size, keys_json, proxy_route);
        Err("local CENC playback requires the native player".into())
    }
}

/// Open a stream using a temporary license from the publisher's Clear Key endpoint.
pub fn open_licensed_cenc_playback(
    source: String,
    size: u32,
    license_url: String,
    media_route: String,
    license_route: String,
) -> Result<String, String> {
    #[cfg(not(target_arch = "wasm32"))]
    {
        crate::cenc::open_licensed(source, size, &license_url, &media_route, &license_route)
            .map_err(|e| e.to_string())
    }
    #[cfg(target_arch = "wasm32")]
    {
        let _ = (source, size, license_url, media_route, license_route);
        Err("local CENC playback requires the native player".into())
    }
}

pub fn close_cenc_playback(url: String) {
    #[cfg(not(target_arch = "wasm32"))]
    crate::cenc::close(&url);
    #[cfg(target_arch = "wasm32")]
    let _ = url;
}
