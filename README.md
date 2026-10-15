# FileForge

Cross-platform temporary file sharing application.

FileForge allows a sender to upload one or more files from Android, iOS, macOS, or Windows. The server generates a temporary download code and emails the recipient a browser-based download link. A transfer is removed after a complete server send and a matching downloader receipt acknowledgment. Unacknowledged transfers expire seven days after upload.

The browser page offers a save-and-confirm option when the browser supports streaming to a selected file. Direct downloads remain available without JavaScript; they do not confirm receipt automatically. The hourly cleanup command and systemd unit files are in `server/cleanup_expired.py` and `deployment/`. The unit files are not installed by this repository.
