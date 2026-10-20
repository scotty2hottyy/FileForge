# FileForge upload API for Flutter/app developers

Send `POST https://fileforge.sonniersolution.com/upload` with `multipart/form-data`.
Set the required header `Authorization: Bearer <API_KEY>`. The API key is provided
separately; do not put the real key in source code, documentation, or logs.

| Multipart field | Type | Required | Description |
| --- | --- | --- | --- |
| `recipient_email` | string | Yes | Nonempty recipient email address. |
| `files` | file | Yes | At least one file. Repeat `files` for multiple files. |

The exact field names are `recipient_email` and `files`. Each file must have a
filename. Filenames within a transfer must be unique. The default limits are
500 MiB per file and 2 GiB per transfer; the server can configure different
limits using `FILEFORGE_MAX_FILE_SIZE` and `FILEFORGE_MAX_TRANSFER_SIZE`.
Transfers expire seven days after upload unless the downloader confirms receipt earlier.
To send multiple files from an app, add one multipart file part named `files`
for **each** file. Do not send a JSON array or use `files[]` as the field name.

```sh
curl -X POST \
  "https://fileforge.sonniersolution.com/upload" \
  -H "Authorization: Bearer <API_KEY>" \
  -F "recipient_email=person@example.com" \
  -F "files=@/path/to/file1.jpg" \
  -F "files=@/path/to/file2.pdf"
```

Successful response (`200 OK`):

```json
{
  "job_id": "example-job-id",
  "status": "submitted",
  "code": "AbCd1234EfGh",
  "recipient_email": "person@example.com",
  "file_count": 2,
  "transfer_url": "https://fileforge.sonniersolution.com/transfer/AbCd1234EfGh"
}
```

The example `job_id` is a placeholder; the server returns a persistent UUID v4.
Save `job_id` and poll `GET /jobs/{job_id}` for the app-visible status. See
[job_response_example.md](job_response_example.md) for the full polling contract.

The server emails that transfer URL to the recipient. The upload route always
uses the documented host for its response and notification link.

| HTTP status | Meaning |
| --- | --- |
| `401` | Missing or incorrect bearer key. |
| `400` | Blank recipient email, invalid filename, or duplicate filenames. |
| `413` | File or transfer exceeds the configured size limit. |
| `422` | Required multipart field is missing or has the wrong type. |
| `500` | Server API key is not configured, or transfer creation failed. |
| `502` | Recipient email could not be sent; the attempted transfer is rolled back. |

For Flutter, create a multipart request, add `recipient_email` as a text field,
and add every selected file under the same `files` field name. Set the bearer
header; let the HTTP client generate the multipart boundary. Parse the JSON
response only on success and surface the HTTP status and `detail` message on
failure. A successful upload can contain multiple files. The download endpoint
sends one ZIP archive for a multiple-file transfer.
Recipients of single-file transfers receive the original file directly.
The server builds each ZIP in a spooled temporary file and closes it after the
response; it does not keep a second archive beside the uploaded files.
A complete `GET /download/{code}` response sets `download_status` to
`awaiting_receipt` and includes a one-time `X-FileForge-Receipt-Token` header.
The downloader may then send `POST /download/{code}/receipt` with JSON
`{"token":"<receipt token>"}` after consuming the complete body. The server
deletes the original files only after that matching receipt is accepted.
Direct downloads without acknowledgment remain available until expiration.
