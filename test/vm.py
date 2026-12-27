"""Talks to the virtual machine of boot.sh, from inside its container."""
import base64, json, re, socket, subprocess, sys, time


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
elif verb == "cable":
    qmp().ask("set_link", name="nic", up={"in": True, "out": False}[rest[0]])
elif verb == "in":
    c = socket.socket(socket.AF_UNIX)
    c.settimeout(90)
    c.connect("/run/serial")
    # The markers are split here so that the console's echo of this line does not match them.
    c.sendall(("\n{ " + " ".join(rest) + "\n} >/run/out 2>&1; r=$?; echo '@@''B'; base64 -w0 /run/out; echo; echo '@@''E'$r'@'\n").encode())
    got = b""
    while not (m := re.search(rb"@@B\s+([A-Za-z0-9+/=]*)\s+@@E(\d+)@", got)):
        try:
            more = c.recv(65536)
        except TimeoutError:
            sys.exit("no answer on the serial console")
        if not more:
            sys.exit("the machine is gone")
        got += more
    print(base64.b64decode(m[1]).decode(errors="replace"), end="")
    sys.exit(int(m[2]))
