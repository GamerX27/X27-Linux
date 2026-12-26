"""Talks to the virtual machine of boot.sh, from inside its container."""
import base64, json, socket, subprocess, sys, time


class Line:
    def __init__(self, path):
        self.s = socket.socket(socket.AF_UNIX)
        self.s.settimeout(60)
        self.s.connect(path)
        self.f = self.s.makefile("rw")

    def ask(self, what, **args):
        self.f.write(json.dumps({"execute": what, "arguments": args}) + "\n")
        self.f.flush()
        while True:
            answer = json.loads(self.f.readline())
            if "error" in answer:
                sys.exit(f"{what}: {answer['error']}")
            if "return" in answer:
                return answer["return"]


def qmp():
    q = Line("/run/qmp")
    q.f.readline()
    q.ask("qmp_capabilities")
    return q


def press(q, *codes):
    q.ask("send-key", keys=[{"type": "qcode", "data": c} for c in codes], **{"hold-time": 80})
    time.sleep(0.35)


verb, *rest = sys.argv[1:]
if verb == "key":
    q = qmp()
    for k in rest:
        press(q, *k.split("+"))
elif verb == "type":
    names = {"-": "minus", ".": "dot", "/": "slash", " ": "spc"}
    q = qmp()
    for c in rest[0]:
        press(q, *(["shift", "semicolon"] if c == ":" else [names.get(c, c)]))
elif verb == "shot":
    qmp().ask("screendump", filename="/tmp/s.ppm")
    subprocess.run(["magick", "/tmp/s.ppm", f"/o/{rest[0]}.png"], check=True)
elif verb == "in":
    g = Line("/run/ga")
    pid = g.ask("guest-exec", path="/usr/bin/bash", arg=["-c", " ".join(rest)], **{"capture-output": True})["pid"]
    while not (r := g.ask("guest-exec-status", pid=pid))["exited"]:
        time.sleep(0.3)
    for k in ("out-data", "err-data"):
        print(base64.b64decode(r.get(k, "")).decode(errors="replace"), end="")
    sys.exit(r.get("exitcode", 1))
