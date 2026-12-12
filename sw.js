// Lets the site be installed as an app. Nothing is saved on the device by this file:
// the page and the family's details always come fresh from the network.
const offline = '<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>Our Family Tree</title><body style="font:24px/1.4 sans-serif;padding:2rem;text-align:center;background:#eef5e3;color:#17271f"><h1>No internet</h1><p>Connect and try again.</p><button style="font:inherit;padding:.6rem 1.4rem" onclick="location.reload()">Try again</button>';
self.addEventListener("fetch", e => {
  if (e.request.mode === "navigate")
    e.respondWith(fetch(e.request).catch(() => new Response(offline, {headers:{"Content-Type":"text/html; charset=utf-8"}})));
});
