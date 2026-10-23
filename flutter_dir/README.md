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
My Files saves the last 50 upload attempts on this device, including filenames,
sizes, recipient, local attempt time, returned link/code/job ID and last confirmed
status. File contents, local file paths and API keys are not stored in history.

Android, iOS and desktop use native HTTP clients. Flutter web also requires the
backend or reverse proxy to allow the app origin and the Authorization header
through CORS. The checked-in FastAPI app does not configure CORS; cross-origin
web uploads are blocked until deployment config permits them. No CORS or server
configuration was changed by this frontend integration.


## QR and transfer-code retrieval

After upload, scan the QR displayed on Share Details with another device’s camera
or QR reader to open the actual transfer URL. **Save QR** optionally exports a PNG.
No in-app camera scanner or API key is needed for recipient retrieval.

Use **Home → Receive Files** for a case-sensitive access code. Choose **Use a share
link** for the full retrieval form; a code or share link works alone. If both are entered, they must
match. Continue checks the public transfer page and opens it in the browser.
Invalid, expired, unavailable, network-failed and browser-launch-failed requests
show feedback. The existing browser flow handles downloads and receipt confirmation.

To test both paths with one file, use Download directly first; confirming receipt
removes the transfer. Flutter web preflight requires deployment CORS permission
for the app origin. Native mobile and desktop clients do not require CORS.


## Recent history and Android navigation

Home and My Files are the available navigation entries. Placeholder profile,
Settings and conversion pages have been removed. Android Back dismisses dialogs
first, returns from retrieval/details to the preceding route, and returns from
My Files to Home. At Home, normal Android exit behavior is retained. File selection
and upload state remain app-owned when switching routes.

History is local preferences storage, not a synchronized server history. There is
no backend history-list endpoint, so earlier transfers made before this feature,
on other devices, or after clearing application data cannot be recovered here.
Opening a saved entry shows its own original share details, not the latest upload.

Uploading/failed attempts come from local upload events. An interrupted upload
restored after an app restart has an unknown outcome, not a fabricated failure or
success. Check the recipient inbox before retrying ambiguous uploads. Received
and Expired are recorded only from authenticated GET /jobs/{job_id} responses;
no status is inferred from opening a link or from local elapsed time. Direct
browser downloads without receipt acknowledgment may still be awaiting receipt.

Pending jobs refresh every 15 seconds while this app session has a key. After a
restart use Authorize status refresh in My Files, or upload with the development
key again. A failed refresh retains the last known result and offers reauthorization;
entries without a backend job ID cannot obtain recipient status. Last-confirmed
times are displayed. Failed storage operations show a warning and retain session
history. Preferences are best-effort storage, not a durable server audit log.

No server changes or deployment are needed. Added Flutter shared_preferences for
local storage; existing package versions were not upgraded.
