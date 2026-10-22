# flutter_dir

A new Flutter project.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter learning resources](https://docs.flutter.dev/reference/learning-resources)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.


## Testing an actual transfer

1. Fully restart the app after updating dependencies/platform permissions.
2. On Home, select one or more small files with distinct filenames and enter a
   recipient email address you control.
3. Press Upload. Enter the development API key from the server administrator in
   the masked authorization dialog. Enter only the key, without `Bearer `.
4. Wait for Share Details. Copy Link now copies the `transfer_url` from the
   successful upload response. The same link is emailed by the server.
5. Open the link in a browser. One file downloads directly; multiple files
   download as a ZIP. Compare the contents with your originals.
6. Where supported, **Save and confirm receipt** confirms receipt and removes the
   transfer. **Download directly** does not acknowledge receipt; the transfer
   stays available until it expires. See `../upload_example.md`.

The key is entered at runtime and retained only in app memory, not source,
preferences, environment files, build flags, or logs. It is sent to the fixed
HTTPS upload endpoint. Authentication rejection clears it and the next attempt
asks again. This is a development workflow: production distribution needs
per-user authentication rather than shipping or sharing the server API key.

A failed upload keeps the selected files for an explicit retry. Network failures
and timeouts can leave the outcome uncertain; check the recipient inbox before
retrying to avoid duplicate transfers. Successful uploads clear the selection.
Only the latest successful transfer is retained for the current session; the
Recent Uploads list shows that transfer’s real files, not persistent file history.

Android, iOS and desktop use native HTTP clients. Flutter web also requires the
backend or reverse proxy to allow the app origin and the Authorization header
through CORS. The checked-in FastAPI app does not configure CORS; cross-origin
web uploads are blocked until deployment config permits them. No CORS or server
configuration was changed by this frontend integration.


## QR and transfer-code retrieval

After upload, scan the QR displayed on Share Details with another device’s camera
or QR reader to open the actual transfer URL. **Save QR** optionally exports a PNG.
No in-app camera scanner or API key is needed for recipient retrieval.

Choose **My Files → Retrieve a file**. Enter the sender's case-sensitive access
code or paste the share link; either works alone. If both are entered, they must
match. Continue checks the public transfer page and opens it in the browser.
Invalid, expired, unavailable, network-failed and browser-launch-failed requests
show feedback. The existing browser flow handles downloads and receipt confirmation.

To test both paths with one file, use Download directly first; confirming receipt
removes the transfer. Flutter web preflight requires deployment CORS permission
for the app origin. Native mobile and desktop clients do not require CORS.
