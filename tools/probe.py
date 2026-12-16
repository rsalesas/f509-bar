#!/usr/bin/env python3
"""Read-only capture of D-Link F509 status endpoints, with identifiers redacted.

Prompts for the admin password, sends only GETs apart from login/logout, and
writes samples/capture.json. The password and token are never printed or saved.
"""
import argparse, getpass, json, re, ssl, sys, time, urllib.error, urllib.parse, urllib.request
from pathlib import Path

PATHS = [
    "/api/mobile/internet", "/api/mobile/band", "/api/mobile/network",
    "/api/traffic/setting", "/api/battery", "/api/pin/settings",
    "/api/esim/device/info", "/api/esim/profiles",
    "/api/system/performance", "/api/system/about", "/api/system/config",
]
SECRET_KEY = re.compile(
    r"iccid|eid$|imei|imsi|msisdn|phone|serial|modulesn|mac$|ssid|passw|pwd|^key$|token|pin_code|puk_code"
    r"|ipaddress|wanip|wanorlanip|gateway|dns|cellid|cell_id|^pci$|^tac$|^lac$|profile_id|matching|smdp|user", re.I)
SECRET_VALUE = re.compile(r"\d{10,}|(?:[0-9a-f]{2}[:-]){5}[0-9a-f]{2}|\b\d{1,3}(?:\.\d{1,3}){3}\b|[0-9a-f]{0,4}(?::[0-9a-f]{0,4}){4,}", re.I)


def redact(v, key=""):
    if isinstance(v, dict):
        return {k: redact(x, k) for k, x in v.items()}
    if isinstance(v, list):
        return [redact(x, key) for x in v]
    if v is None or isinstance(v, bool) or v in ("", "--"):
        return v
    if SECRET_KEY.search(key):
        return f"<redacted {type(v).__name__} len={len(str(v))}>"
    return SECRET_VALUE.sub("<redacted>", v) if isinstance(v, str) else v


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--host", default="192.168.125.1")
    ap.add_argument("--out", default=str(Path(__file__).resolve().parent.parent / "samples" / "capture.json"))
    a = ap.parse_args()
    # The router's certificate is self-issued, so it cannot be verified normally.
    opener = urllib.request.build_opener(
        urllib.request.ProxyHandler({}),
        urllib.request.HTTPSHandler(context=ssl._create_unverified_context()))

    def call(path, data=None, token=None):
        body = urllib.parse.urlencode(data).encode() if data is not None else None
        req = urllib.request.Request(f"https://{a.host}{path}", body, {"Authorization": token} if token else {})
        try:
            with opener.open(req, timeout=15) as r:
                return r.status, json.loads(r.read())
        except urllib.error.HTTPError as e:
            raw = e.read()
            try:
                return e.code, json.loads(raw)
            except ValueError:
                return e.code, {"non_json": raw[:200].decode("utf8", "replace")}

    _, first = call("/api/auth/first")
    wait = (first.get("data") or {}).get("timeLeft", 0)
    if wait:
        sys.exit(f"The router has locked sign-in for another {wait} seconds. Nothing sent.")
    pw = getpass.getpass("F509 admin password (not shown): ")
    if not pw:
        sys.exit("No password entered. Nothing sent.")
    status, r = call("/api/auth/login", {"password": "".join(f"{ord(c):04X}" for c in pw)})
    del pw
    d = r.get("data") or {}
    token = d.get("token") if isinstance(d, dict) else None
    if r.get("code") != 0 or not token:
        sys.exit(f"Sign-in failed (HTTP {status}): {r.get('message')}; details: {redact(d)}")
    print("Signed in. Reading status...")
    out = {"login": {"http": status, "body": redact(r)}, "reads": []}
    try:
        for p in PATHS + ["/api/traffic/setting"] * 3:
            t = time.time()
            try:
                st, body = call(p, token=token)
            except Exception as e:
                st, body = None, {"error": type(e).__name__}
            out["reads"].append({"path": p, "http": st, "at": round(t, 2), "ms": round((time.time() - t) * 1000), "body": redact(body)})
            print(f"  {st}  {p}")
            if p == "/api/traffic/setting":
                time.sleep(2)
    finally:
        try:
            call("/api/auth/logout", {}, token)
        except Exception:
            pass
    Path(a.out).parent.mkdir(parents=True, exist_ok=True)
    Path(a.out).write_text(json.dumps(out, indent=2, ensure_ascii=False))
    print(f"Saved redacted capture to {a.out}")


if __name__ == "__main__":
    main()
