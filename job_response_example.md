# FileForge job responses for sending apps

## Initial upload response

POST: `https://fileforge.sonniersolution.com/upload`

Example successful response (`200 OK`):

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

`job_id` is the sending app's persistent polling identifier. `code` and
`transfer_url` are for the recipient's download.
Real job IDs are UUID v4 strings; `example-job-id` is only a placeholder.

## Polling request

GET: `https://fileforge.sonniersolution.com/jobs/<job_id>`

Required header: `Authorization: Bearer <API_KEY>`

The real API key will be provided separately and must not be committed into
source code.

```sh
curl \
  "https://fileforge.sonniersolution.com/jobs/<job_id>" \
  -H "Authorization: Bearer <API_KEY>"
```

## Polling responses

Submitted:

```json
{
  "job_id": "example-job-id",
  "status": "submitted"
}
```

Downloaded:

```json
{
  "job_id": "example-job-id",
  "status": "downloaded"
}
```

Expired:

```json
{
  "job_id": "example-job-id",
  "status": "expired"
}
```

- `submitted`: The server accepted the job; the recipient has not yet fully
  completed an acknowledged download.
- `downloaded`: The server sent the complete file or archive and received a
  valid receipt confirmation.
- `expired`: Seven days elapsed and the server expired and deleted the transfer.

An unknown or malformed job ID returns `404` with `{"detail":"Job not found"}`.
Missing or incorrect authentication returns `401` with `{"detail":"Unauthorized"}`.
