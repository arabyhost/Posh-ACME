"""Answers like ArabyHost's domain API, with two domains in the account."""
import http.server, json, re, sys
KEY = "ahdp_test"
zones = {"example.com": [{"id": "a1", "type": "A", "host": "@", "value": "203.0.113.7"}, {"id": "t1", "type": "TXT", "host": "_acme-challenge", "value": "VALUE-ONE"}],
         "sub1.example.com": [{"id": "a2", "type": "A", "host": "@", "value": "203.0.113.8"}], "elsewhere.com": None}
log = []


class Api(http.server.BaseHTTPRequestHandler):
    def do(self):
        size = int(self.headers["Content-Length"] or 0)
        body = json.loads(self.rfile.read(size)) if size else None
        if self.path == "/log":
            return self.say(200, {"log": log, "zones": zones})
        log.append(f"{self.command} {self.path}")
        if self.headers["Authorization"] != f"Bearer {KEY}":
            return self.no(401, "invalid_key", "The API key is missing, wrong or revoked.")
        path = re.fullmatch(r"/api/partner/v1/domains/([a-z0-9.-]+)/dns(/records)?(?:/(\w+))?", self.path)
        if not path:
            return self.say(404, {"message": "The route could not be found."})
        if path[1] not in zones:
            return self.no(404, "domain_not_found", "No domain of yours has this name.")
        records = zones[path[1]]
        if self.command == "GET":
            return self.say(200, {"data": {"domain": path[1], "active": records is not None, "records": records or [], "forward": None}})
        if records is None:
            return self.no(409, "dns_not_active", "This name uses its own nameservers.")
        if self.command == "POST":
            if set(body) != {"type", "host", "value"} or "json" not in self.headers["Content-Type"]:
                return self.no(422, "invalid", str(body))
            same = [r for r in records if all(r[k] == body[k] for k in body)]
            if not same:
                records.append({"id": f"n{len(log)}", **body})
            return self.say(200 if same else 201, {"data": {"domain": path[1], "record": (same or records[-1:])[0]}})
        found = [r for r in records if r["id"] == path[3]]
        if not found:
            return self.no(404, "record_not_found", "No such record.")
        records.remove(found[0])
        self.say(200, {"data": {"domain": path[1]}})

    do_GET = do_POST = do_DELETE = do

    def no(self, status, code, message):
        self.say(status, {"error": {"code": code, "message": message}})

    def say(self, status, body):
        data = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *_):
        pass


http.server.ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), Api).serve_forever()
