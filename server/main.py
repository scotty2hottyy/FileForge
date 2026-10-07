import os

from fastapi import FastAPI, Header, HTTPException

app = FastAPI(title="FileForge API")

API_KEY = os.environ.get("FILEFORGE_API_KEY")


@app.get("/health")
def health():
    return {"status": "ok"}


@app.get("/protected-test")
def protected_test(authorization: str | None = Header(default=None)):
    if not API_KEY:
        raise HTTPException(status_code=500, detail="Server API key not configured")

    expected = f"Bearer {API_KEY}"

    if authorization != expected:
        raise HTTPException(status_code=401, detail="Unauthorized")

    return {"status": "authorized"}
