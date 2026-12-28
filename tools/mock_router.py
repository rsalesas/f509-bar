#!/usr/bin/env python3
"""Fake F509 for tests. Password: test-password. Usage: mock_router.py CERT KEY [PORT]"""
import json, random, ssl, sys, time, urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

MODES = [("5G SA+NSA/4G/3G", "28", 31), ("5G SA", "1002", 23), ("5G NSA", "1001", 24), ("4G/3G", "12", 12), ("4G Only", "11", 11), ("3G", "0", 2)]
PW = "".join(f"{ord(c):04X}" for c in "test-password")
S = {"token": None, "booting": None, "fails": 0, "mode": 31, "next": None, "refuse": False, "t0": time.time()}


def data(path):
    up = int(time.time() - S["t0"])
    return {
        "/api/mobile/internet": {
            "internet": {"network_type": "5G NSA", "connected_time": str(5400 + up), "mobile_data_enable": True,
                         "data_roaming_enable": False, "network_mode_value": S["mode"],
                         "networkType_map_list": [{"entry": e, "value": v} for e, v, _ in MODES], "ipAddress": "10.20.30.40", "ipAddress_IPV6": ""},
            "sim": {"operator_name": "Mock Mobile", "plmn": "00101", "signal_strength": 3, "sim_status": "Ready",
                    "sim_status_value": 8, "current_slot": 1, "network_roaming_status": True, "is_data_limited": False, "is_support_ESIM": True,
                    "local_phone_number": "NULL"}},
        "/api/mobile/band": {"band_Infos": [
            {"bands": [3], "bandwidth": 20000, "rsrp": -94, "rsrq": -11, "rssi": -65, "sinr": 14, "dbm": -94, "networkType": "LTE", "cellId": "1", "pci": "2"},
            {"bands": [78], "bandwidth": 100000, "rsrp": -98, "rsrq": -11, "rssi": 0, "sinr": 17, "dbm": -98, "networkType": "NR", "cellId": "1", "pci": "2"}]},
        "/api/traffic/setting": {
            "enabled": True, "limit_mode": 0, "data_limit": 0, "data_usage": 48_318_382_080 + up * 250_000, "data_allowance": 0,
            "total_allowance": 0, "monthly_data_statistics": 1, "monthly_data_usage": 12_884_901_888 + up * 250_000,
            "monthly_total_allowance": 107_374_182_400, "start_date": 1, "usage_alert_percentage": 90,
            "uplink_rate": f"{random.randint(80, 400)} KB/s", "downlink_rate": f"{random.uniform(1, 9):.2f} MB/s"},
        "/api/battery": {"remaining_charge": 76, "status": "1", "power_save_mode": False, "wifi_auto_disable_time": 600},
        "/api/esim/device/info": {"eid": "89000000000000000000000000000000", "max_profiles": 8},
        "/api/esim/profiles": {"available_slots": 6, "profiles": [
            {"profile_id": "a", "nickname": "Travel", "carrier_name": "Mock Mobile", "iccid": "8900000000000001234", "state": "enabled"},
            {"profile_id": "b", "nickname": "", "carrier_name": "Other Telecom", "iccid": "8900000000000005678", "state": "disabled"}]},
        "/api/system/performance": {"thermalInfo": {"batteryThermal": 31.2, "deviceThermal": 38.5}},
        "/api/system/about": {"modelName": "F509", "iccid": "8900000000000001234", "serial": "MOCK", "wanIp": "10.20.30.40"},
        "/api/system/config": {"isWizard": False},
        "/api/pin/settings": {"sim_status": 0, "pin_lock": False, "remaining_unlock_trial": 3},
        "/api/mobile/network": {"network_mode_value": 31},
    }.get(path)


class H(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def send(self, http, code, d=None, msg="ok"):
        b = {"code": code, "message": msg, "stability": 0}
        if d is not None:
            b["data"] = d
        raw = json.dumps(b).encode()
        self.send_response(http)
        self.send_header("Content-Type", "application/json;charset=UTF-8")
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)

    def authed(self):
        return S["token"] and self.headers.get("Authorization") == S["token"]

    def do_GET(self):
        if self.path == "/api/auth/first":
            return self.send(200, 0, {"first_login": False, "timeLeft": 0})
        if self.path == "/api/system/language":
            return self.send(200, 0, "en")
        if not self.authed():
            return self.send(401, 401, msg="You are not logged in yet.")
        d = data(self.path)
        if self.path == "/api/mobile/internet" and S["next"] is not None:  # a new mode shows from the second read
            S["mode"], S["next"] = S["next"], None
        return self.send(200, 0, d) if d is not None else self.send(404, 404, msg="not found")

    def do_POST(self):
        form = urllib.parse.parse_qs(self.rfile.read(int(self.headers.get("Content-Length") or 0)).decode())
        if self.path == "/mock/kick":  # simulate another browser signing in
            S["token"] = "someone-else"
            return self.send(200, 0)
        if self.path.startswith("/mock/boot"):  # restart: session gone, sign-in refused; "/mock/bootN" says N attempts left
            S["token"], S["booting"] = None, int(self.path[len("/mock/boot"):] or 0)
            return self.send(200, 0)
        if self.path == "/mock/ready":
            S["booting"] = None
            return self.send(200, 0)
        if self.path == "/mock/refuse":  # turn down the next network mode change
            S["refuse"] = True
            return self.send(200, 0)
        if self.path.startswith("/mock/mode"):  # the mode number reported from now on
            S["mode"], S["next"] = int(self.path[len("/mock/mode"):]), None
            return self.send(200, 0)
        if self.path == "/api/auth/login" and S["booting"] is not None:
            return self.send(400, 400, {"remainTimes": S["booting"], "timeLeft": 0}, "error")
        if self.path == "/api/auth/login":
            if form.get("password") == [PW]:
                S["token"] = f"tok{random.getrandbits(64):x}"
                return self.send(200, 0, {"token": S["token"]})
            S["fails"] += 1
            return self.send(400, 400, {"remainTimes": max(0, 5 - S["fails"]), "timeLeft": 0}, "password error")
        if not self.authed():
            return self.send(401, 401, msg="You are not logged in yet.")
        if self.path == "/api/auth/logout":
            S["token"] = None
            return self.send(200, 0)
        if self.path == "/api/auth/refresh":
            return self.send(200, 0, {"token": S["token"]})
        if self.path == "/api/mobile/internet" and list(form) == ["network_type"]:
            found = [r for _, v, r in MODES if form["network_type"] == [v]]
            if S["refuse"]:
                S["refuse"] = False
                return self.send(200, 500, msg="error")
            if found:
                S["next"] = found[0]
                return self.send(200, 0, "success")
        print("UNEXPECTED WRITE", self.path, flush=True)
        self.send(403, 403)


if __name__ == "__main__":
    srv = ThreadingHTTPServer(("127.0.0.1", int(sys.argv[3]) if len(sys.argv) > 3 else 8443), H)
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.load_cert_chain(sys.argv[1], sys.argv[2])
    srv.socket = ctx.wrap_socket(srv.socket, server_side=True)
    srv.serve_forever()
