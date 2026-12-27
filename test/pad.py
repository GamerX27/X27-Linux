"""A made-up Xbox controller that presses A once. Runs as root inside the machine."""
import fcntl, os, struct, time

EV_SYN, EV_KEY, EV_ABS, BUS_USB = 0, 1, 3, 3
A = 0x130
KEYS = [A, 0x131, 0x133, 0x134, 0x136, 0x137, 0x13A, 0x13B, 0x13C, 0x13D, 0x13E]
STICKS, TRIGGERS, HAT = [0, 1, 3, 4], [2, 5], [16, 17]
SET_EVBIT, SET_KEYBIT, SET_ABSBIT, CREATE = 0x40045564, 0x40045565, 0x40045567, 0x5501

u = os.open("/dev/uinput", os.O_WRONLY)
for kind in EV_KEY, EV_ABS:
    fcntl.ioctl(u, SET_EVBIT, kind)
for k in KEYS:
    fcntl.ioctl(u, SET_KEYBIT, k)
low, high = [0] * 64, [0] * 64
for axes, least, most in (STICKS, -32768, 32767), (TRIGGERS, 0, 255), (HAT, -1, 1):
    for a in axes:
        fcntl.ioctl(u, SET_ABSBIT, a)
        low[a], high[a] = least, most
name = b"Microsoft X-Box 360 pad"
os.write(u, struct.pack("80sHHHHI", name, BUS_USB, 0x045E, 0x028E, 0x0114, 0)
         + struct.pack("256i", *high, *low, *[0] * 128))
fcntl.ioctl(u, CREATE)


def send(kind, code, value):
    os.write(u, struct.pack("qqHHi", 0, 0, kind, code, value) + struct.pack("qqHHi", 0, 0, EV_SYN, 0, 0))


time.sleep(8)  # until the interface has found it
send(EV_KEY, A, 1)
time.sleep(0.1)
send(EV_KEY, A, 0)
time.sleep(120)
