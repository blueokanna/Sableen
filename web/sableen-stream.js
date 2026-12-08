function isSableenMediaRequest(request) {
  return request.method === 'GET' && (
    ['audio', 'video'].includes(request.destination) ||
    (request.destination === '' && request.headers.get('Cache-Control') === 'no-store')
  );
}

self.addEventListener('fetch', event => {
  const request = event.request;
  if (!isSableenMediaRequest(request)) return;
  const options = {mode: 'cors', credentials: 'omit', cache: 'no-store'};
  if (request.destination === '') {
    // hls.js uses XHR for its playlists and segments. Enforce the policy here
    // so publishers need not allow a Cache-Control request header via CORS.
    options.headers = new Headers(request.headers);
    options.headers.delete('Cache-Control');
  }
  event.respondWith(fetch(request, options));
});

self.addEventListener('message', event => {
  if (event.data === 'sableen-media-policy') event.ports[0]?.postMessage('no-store');
});
self.addEventListener('activate', event => event.waitUntil(self.clients.claim()));
