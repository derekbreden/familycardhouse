"""End-to-end integration test for the full six-game Family Card House server.
Uses only Python stdlib so it runs identically on macOS and cloud Windows.
"""
import http.client
import json
import os
from pathlib import Path
import subprocess
import tempfile
import time
import unittest


class FullHouseIntegration(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="fch-house-test-")
        self.house_path = Path(self.tmp.name) / "sunday.fchhouse"
        binary = "family-card-house" + (".exe" if os.name == "nt" else "")
        exe = str(Path(os.getenv("CARGO_TARGET_DIR", "target")) / "debug" / binary)
        self.proc = subprocess.Popen(
            [
                exe,
                "serve",
                "--house",
                str(self.house_path),
                "--port",
                "0",
                "--house-name",
                "Sunday Test House",
                "--host-name",
                "Grandpa",
                "--offline-services",
            ],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )
        self.addCleanup(self.stop)
        self.port = None
        deadline = time.time() + 10
        while time.time() < deadline:
            line = self.proc.stdout.readline()
            if not line:
                break
            if "http://127.0.0.1:" in line:
                after = line.split("http://127.0.0.1:")[1]
                self.port = int(after.split("/")[0].split()[0])
                break
        self.assertIsNotNone(self.port, "host did not print loopback URL")

    def stop(self):
        if self.proc.poll() is None:
            self.proc.terminate()
            try:
                self.proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                self.proc.kill()
        if self.proc.stdout:
            self.proc.stdout.close()
        if self.proc.stderr:
            self.proc.stderr.close()
        self.tmp.cleanup()

    def api(self, method, path, body=None, token=None, expected=200):
        headers = {}
        if token:
            headers["Authorization"] = f"Bearer {token}"
        payload = None
        if body is not None:
            headers["Content-Type"] = "application/json"
            payload = body if isinstance(body, str) else json.dumps(body)
        conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=6)
        try:
            conn.request(method, path, payload, headers)
            res = conn.getresponse()
            raw = res.read().decode("utf-8", errors="replace")
            if expected is not None:
                self.assertEqual(res.status, expected, f"{method} {path} -> {res.status}: {raw[:300]}")
            return res.status, raw
        finally:
            conn.close()

    def test_offline_house_lifecycle_and_all_six_games(self):
        # 1. Status & loopback bootstrap
        _, status_raw = self.api("GET", "/api/status")
        status = json.loads(status_raw)
        self.assertTrue(status["ok"])
        self.assertEqual(status["house_name"], "Sunday Test House")

        _, boot_raw = self.api("GET", "/api/bootstrap")
        boot = json.loads(boot_raw)
        host_token = boot["seat_token"]
        admin_token = boot["admin_token"]

        _, house_raw = self.api("GET", "/api/house", token=host_token)
        house = json.loads(house_raw)
        self.assertEqual(len(house["catalog"]), 6)
        self.assertIsNone(house["game_id"])
        self.assertIsNone(house["invite_url"])

        def open_game(kind):
            _, opened = self.api("PUT", "/api/admin/invitation", {"game": kind}, host_token)
            result = json.loads(opened)
            self.assertEqual(result["playing_seat_ids"], [boot["seat_id"]])
            self.assertEqual(result["invitation"]["game"], kind)
            self.assertEqual(result["invitation"]["game_id"], result["game_id"])
            return result["game_id"]

        def snapshot(token):
            return json.loads(self.api("GET", "/api/house", token=token)[1])

        game_id = open_game("pitch")
        house = snapshot(host_token)
        invite_url = house["invite_url"]
        invite_code = invite_url.rsplit("/join/", 1)[1]

        # 2. Preview-crawler safety: GET /join/<code> must NOT seat anyone!
        _, html = self.api("GET", f"/join/{invite_code}")
        self.assertIn("Family Card House", html)
        _, house_after_get = self.api("GET", "/api/house", token=host_token)
        self.assertEqual(len(json.loads(house_after_get)["seats"]), 1)

        # 3. Seat four guests via explicit POST /api/join (total 5 players)
        guests = []
        for name in ("May", "Frank", "Jo", "Sam"):
            _, raw = self.api("POST", "/api/join", {"code": invite_code, "guest_name": name})
            data = json.loads(raw)
            self.assertEqual(data["outcome"], "seated")
            guests.append(data["seat"])

        # Guest tokens must NEVER pass admin endpoints
        self.api("GET", "/api/admin/export", token=guests[0]["session_token"], expected=403)

        # 4. Anyone may stay for the visit. Only people who joined this game get a hand.
        all_seats = [boot["seat_id"]] + [g["id"] for g in guests]
        game_seat_sets = [
            ("pitch", all_seats[:5]),
            ("tiles", [boot["seat_id"], guests[3]["id"]]),
            ("nerts", all_seats[:4]),
            ("rolling_green", all_seats[:4]),
            ("cribbage", all_seats[:2]),
            ("bridge", all_seats[:4]),
        ]
        for game_slug, seat_ids in game_seat_sets:
            if game_slug != "pitch":
                previous = game_id
                self.api("POST", "/api/game/end", {"game_id": previous}, host_token)
                game_id = open_game(game_slug)
                self.assertNotEqual(previous, game_id)
                self.assertNotEqual(snapshot(host_token)["invite_url"], invite_url)
                self.api("POST", "/api/join", {"code": invite_code, "guest_name": "Late"}, expected=403)
                self.api("POST", "/api/game/end", {"game_id": previous}, host_token, expected=409)
                self.api("POST", "/api/game/join", {"game_id": previous, "playing": True},
                         guests[0]["session_token"], expected=409)
                self.api("POST", "/api/game/start",
                         {"game_id": game_id, "game": game_slug, "seat_ids": seat_ids},
                         host_token, expected=409)
                for guest in guests:
                    if guest["id"] in seat_ids:
                        self.api("POST", "/api/game/join", {"game_id": game_id, "playing": True},
                                 guest["session_token"])
            body = {"game_id": game_id, "game": game_slug, "seat_ids": seat_ids}
            if game_slug in ("pitch", "bridge"):
                body["rules"] = {"seed": 28}
            if game_slug == "tiles":
                body["rules"] = {"allow_custom_house_words": ["qz"]}
            _, raw = self.api(
                "POST",
                "/api/game/start",
                body,
                token=host_token,
            )
            started = json.loads(raw)
            self.assertEqual(started["view"]["kind"], game_slug)
            self.assertNotIn("seed", started["view"]["state"]["rules"])
            self.assertNotIn("allow_custom_house_words", started["view"]["state"]["rules"])
            self.api("POST", "/api/game/start", body, host_token, expected=409)
            self.api("POST", "/api/game/end", {"game_id": game_id}, guests[0]["session_token"], expected=403)
            for guest in guests:
                token = guest["session_token"]
                visit = snapshot(token)
                self.assertEqual(visit["playing_seat_ids"], seat_ids)
                self.assertNotIn("seed", visit["saved_rules"][game_slug])
                self.assertNotIn("allow_custom_house_words", visit["saved_rules"][game_slug])
                self.assertTrue(visit["invitation"]["in_progress"])
                self.assertEqual(visit["game_id"], game_id)
                if guest["id"] in seat_ids:
                    self.assertEqual(visit["active_game"]["seat"], guest["id"])
                else:
                    self.assertIsNone(visit["active_game"])
                    self.api("POST", "/api/game/action", {"game_id": game_id, "action": {}},
                             token, expected=403)
                    self.api("POST", "/api/game/join", {"game_id": game_id, "playing": True},
                             token, expected=409)
            # Verify persistence file exists on disk
            self.assertTrue(self.house_path.exists())

        # 5. Portable .fchhouse backup export, tamper rejection, and clean restore
        _, bundle_raw = self.api("GET", "/api/admin/export", token=admin_token)
        bundle = json.loads(bundle_raw)
        self.assertEqual(bundle["format"], "family-card-house-bundle-v1")

        tampered = json.loads(bundle_raw)
        tampered["house"]["name"] = "Tampered Name"
        self.api("POST", "/api/admin/import", tampered, token=admin_token, expected=400)

        self.api("POST", "/api/admin/import", bundle, token=admin_token, expected=200)
        restored = snapshot(host_token)
        self.assertEqual(restored["game_id"], game_id)
        self.assertEqual(restored["playing_seat_ids"], seat_ids)
        self.assertEqual(restored["active_game"], started["view"])

        # 6. Guarded invite + host admission + revoke + hand-down
        _, inv_raw = self.api(
            "POST",
            "/api/admin/invite",
            {"label": "Doorbell", "require_host_admission": True},
            token=admin_token,
        )
        guarded_code = json.loads(inv_raw)["invite"]["code"]
        _, pend_raw = self.api("POST", "/api/join", {"code": guarded_code, "guest_name": "LateGuest"})
        pend = json.loads(pend_raw)
        self.assertEqual(pend["outcome"], "pending")
        self.api("POST", f"/api/admin/admit/{pend['admission_id']}", token=admin_token)
        _, adm_raw = self.api(
            "GET",
            f"/api/admission?id={pend['admission_id']}&claim={pend['claim_token']}",
        )
        adm = json.loads(adm_raw)
        self.assertEqual(adm["status"], "admitted")
        self.assertTrue(adm["session_token"])
        self.assertIsNone(snapshot(adm["session_token"])["active_game"])

        # Reset links revokes old codes without erasing seats
        self.api("POST", "/api/admin/invites/reset", token=admin_token)
        self.api("POST", "/api/join", {"code": guarded_code, "guest_name": "Blocked"}, expected=403)

        # Hand down house ownership to May
        self.api("POST", f"/api/admin/hand-down/{guests[0]['id']}", token=admin_token)


if __name__ == "__main__":
    unittest.main(verbosity=2)
