import os
import smtplib
from email.message import EmailMessage

SMTP_HOST = os.environ.get("FILEFORGE_SMTP_HOST")
SMTP_PORT = int(os.environ.get("FILEFORGE_SMTP_PORT", "587"))
SMTP_USERNAME = os.environ.get("FILEFORGE_SMTP_USERNAME")
SMTP_PASSWORD = os.environ.get("FILEFORGE_SMTP_PASSWORD")
FROM_EMAIL = os.environ.get("FILEFORGE_FROM_EMAIL")
BASE_URL = os.environ.get(
    "FILEFORGE_BASE_URL",
    "https://fileforge.sonniersolution.com",
)


def send_transfer_email(
    recipient_email: str, transfer_code: str, base_url: str | None = None
) -> None:
    if not all(
        [SMTP_HOST, SMTP_USERNAME, SMTP_PASSWORD, FROM_EMAIL]
    ):
        raise RuntimeError("FileForge SMTP configuration is incomplete")

    download_url = f"{(base_url or BASE_URL).rstrip('/')}/transfer/{transfer_code}"

    message = EmailMessage()
    message["Subject"] = "FileForge file transfer"
    message["From"] = FROM_EMAIL
    message["To"] = recipient_email

    message.set_content(
        "A file has been shared with you through FileForge.\n\n"
        f"Download: {download_url}\n\n"
        "This link is temporary and will stop working after the "
        "transfer expires."
    )

    with smtplib.SMTP(SMTP_HOST, SMTP_PORT, timeout=30) as smtp:
        smtp.starttls()
        smtp.login(SMTP_USERNAME, SMTP_PASSWORD)
        smtp.send_message(message)
