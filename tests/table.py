"""Exercise the compiled host as five separate HTTP clients. No third party packages."""
import http.client
import json
import os
from pathlib import Path
import subprocess
import unittest
import urllib.parse


class Rehearsal(unittest.TestCase):
    def setUp(self):
        binary = "family-card-house" + (".exe" if os.name == "nt" else "")
        self.host = subprocess.Popen(
            [str(Path(os.getenv("CARGO_TARGET_DIR", "target")) / "debug" / binary)],
            stdout=subprocess.PIPE, text=True,
        )
        self.addCleanup(self.stop)
        self.assertIn("Private rehearsal", self.host.stdout.readline())
        links = [urllib.parse.urlsplit(self.host.stdout.readline().split()[-1]) for _ in range(5)]
        self.assertTrue(all(link.hostname == "127.0.0.1" for link in links))
        self.port = links[0].port
        self.keys = [link.fragment for link in links]
        self.assertEqual(len(set(self.keys)), 5)

    def stop(self):
        self.host.terminate()
        self.host.wait(timeout=5)
        self.host.stdout.close()

    def request(self, seat=None, move=None, status=200, path=None, **headers):
        if seat is not None:
            headers["Authorization"] = "Bearer " + self.keys[seat]
        if move is not None:
            headers["Content-Type"] = "application/json"
        route = path or ("/api/state" if move is None else "/api/play")
        conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=4)
        try:
            conn.request("GET" if move is None else "POST", route,
                         None if move is None else json.dumps(move), headers)
            res = conn.getresponse()
            data = res.read().decode()
            self.assertEqual(res.status, status)
            self.assertTrue(all(key not in data for key in self.keys))
            if status == 200:
                self.assertEqual(res.getheader("Cache-Control"), "no-store")
                if route.startswith("/api/"):
                    return json.loads(data)["view"]
                return data
        finally:
            conn.close()

    def test_bounds(self):
        self.assertIn("Local rehearsal", self.request(path="/"))
        self.request(path="/deal.js", status=404)
        self.request(status=401)
        self.request(Authorization="Bearer wrong", status=401)
        self.request(0, Host="foreign.example", status=403)
        self.request(0, {"card": 13, "version": 0}, Origin="https://foreign.example", status=403)
        self.request(1, {"seat": 0, "card": 13, "version": 0}, 422)
        self.request(1, {"card": 10, "version": 0}, 409)
        self.request(0, {"card": 10, "version": 0}, 409)
        self.assertEqual(self.request(0)["version"], 0)

    def test_five_seats_and_rejoin(self):
        hands = [[13, 9], [10, 5], [8, 12], [6, 7], [14, 4]]
        for i, cards in enumerate(hands):
            self.assertEqual(self.request(i), {
                "hand": cards, "next": 0, "plays": [], "seat": i, "version": 0, "winners": []
            })
        for n, card in enumerate([13, 10, 8, 6, 4, 9, 5, 12, 7, 14]):
            i = n % 5
            action = {"card": card, "version": n}
            view = self.request(i, action)
            hands[i].remove(card)
            self.request(i, action, 409)
            for seat, cards in enumerate(hands):
                other = self.request(seat)
                self.assertEqual(other["hand"], cards)
                for field in ("next", "plays", "version", "winners"):
                    self.assertEqual(other[field], view[field])
        self.assertEqual(view["winners"], [0, 4])
        self.assertIsNone(view["next"])

    def test_new_leader(self):
        for n, (i, r) in enumerate([(0,13),(1,10),(2,8),(3,6),(4,14),
                                     (4,4),(0,9),(1,5),(2,12),(3,7)]):
            view = self.request(i, {"card": r, "version": n})
        self.assertEqual(view["winners"], [4, 2])


if __name__ == "__main__":
    unittest.main(verbosity=2)
