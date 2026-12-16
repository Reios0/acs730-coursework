import json
import os
import urllib.error
import urllib.request

from flask import Flask

app = Flask(__name__)
VERSION = os.environ.get("APP_VERSION", "dev")
BACKEND_URL = os.environ.get("BACKEND_URL", "")


@app.get("/")
def index():
    return f"ACS730 final project frontend, version {VERSION}\n"


@app.get("/healthz")
def healthz():
    return {"status": "ok", "version": VERSION}


@app.get("/status")
def status():
    try:
        with urllib.request.urlopen(BACKEND_URL + "/info.json", timeout=3) as r:
            backend = json.load(r)
    except (urllib.error.URLError, OSError, ValueError) as e:
        return {"frontend": VERSION, "backend": None, "error": str(e)}, 502
    return {"frontend": VERSION, "backend": backend}

