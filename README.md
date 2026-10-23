# FileForge

Cross-platform temporary file sharing application.

FileForge allows a sender to upload one or more files from Android, iOS, macOS, or Windows. The server generates a temporary download code and emails the recipient a browser-based download link. A transfer is removed after a complete server send and a matching downloader receipt acknowledgment. Unacknowledged transfers expire seven days after upload.

The browser page offers a save-and-confirm option when the browser supports streaming to a selected file. Direct downloads remain available without JavaScript; they do not confirm receipt automatically. The hourly cleanup command and systemd unit files are in `server/cleanup_expired.py` and `deployment/`. The unit files are not installed by this repository.

## Abuse protection

The server applies in-process rate limits to uploads, transfer pages and downloads, receipt attempts, and authenticated job polling. Defaults are 10 uploads per 10 minutes, 60 transfer/download requests per minute, 30 receipt attempts per minute, and 120 job polls per minute per client address. A limited request receives HTTP 429 and a `Retry-After` header. The counters are held only in memory, expire with their windows, and have a bounded 10,000-entry store; restarting the server clears them.

Limits can be changed with `FILEFORGE_UPLOAD_RATE_LIMIT` and `FILEFORGE_UPLOAD_RATE_WINDOW_SECONDS`, `FILEFORGE_TRANSFER_RATE_LIMIT` and `FILEFORGE_TRANSFER_RATE_WINDOW_SECONDS`, `FILEFORGE_RECEIPT_RATE_LIMIT` and `FILEFORGE_RECEIPT_RATE_WINDOW_SECONDS`, and `FILEFORGE_JOB_RATE_LIMIT` and `FILEFORGE_JOB_RATE_WINDOW_SECONDS`. `FILEFORGE_RATE_LIMIT_MAX_ENTRIES` changes the storage bound. Values must be positive integers; invalid values use the defaults.

FileForge remains behind its dedicated Cloudflare Tunnel, with Uvicorn bound to `127.0.0.1:18852`. Keep port 18852 local-only. The app uses the socket peer address and ignores `X-Forwarded-For` and Cloudflare client-IP headers because it has no explicit trusted-proxy boundary. In the current tunnel setup, requests arrive from the local tunnel process and therefore share one rate-limit bucket; direct callers with distinct peer addresses have separate buckets. This conservative choice avoids trusting caller-supplied forwarding headers.
