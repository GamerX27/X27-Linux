#!/usr/bin/env bash
# Installs IMAGE on a virtual disk, starts it, and checks that it behaves like a TV: no login
# prompt, the interface on the screen, also without a network, back after a crash, help when it
# cannot start, and SSH only when switched on. Screenshots and logs land in OUT. Used by .github/workflows/build.yml.
set -uo pipefail
cd "$(dirname "$0")"; b=./boot.sh; O=${OUT:?}; fails=0
ok() { # NAME COMMAND: runs inside the machine
  if $b in "$2" >"$O/last.log" 2>&1; then echo "ok    $1"; else echo "WRONG $1"; sed 's/^/      /' "$O/last.log" | tail -n 5; fails=1; fi; }
until_ok() { # SECONDS NAME COMMAND
  local end=$((SECONDS + $1)); while ((SECONDS < end)); do $b in "$3" >/dev/null 2>&1 && break; sleep 3; done; ok "$2" "$3"; }
up='systemctl -q is-active x27-tv.service && pgrep -u tv -x x27-htpc'
# The unit's own log only has systemd's lines; the interface logs under the name x27-tv.
logs() { # NAME: saves the log of this start
  $b in 'journalctl -b -u x27-tv -u x27-tv-user -u x27-tv-rescue -o short-monotonic --no-pager | tail -n 200; echo; echo The interface:; journalctl -b -t x27-tv -o short-monotonic --no-pager | tail -n 300' >"$O/$1.txt"; }
# Whole names only: systemd-logind is always there and shows nothing.
quiet='! pgrep -ax "agetty|kmscon|login"'

$b disk || exit 1
$b start || exit 1
# The very first start is without a network, as on a PC whose Wi-Fi is not set up yet.
for _ in {1..10}; do $b cable out && break; sleep 1; done
for i in 1 2 3 4; do sleep 5; $b shot "0$i-starting" || true; done
until_ok 180 "the TV interface runs" "$up"
sleep 12; $b shot 10-first-start
ok "still running after a while" "$up && test \$(systemctl show x27-tv -p NRestarts --value) -eq 0"
ok "no login prompt anywhere" "$quiet"
ok "it has a seat and a session" 'loginctl list-sessions --no-legend | grep -E "tv +seat0"'
ok "the account cannot be logged in to" 'passwd -S tv | grep -E "^tv L"'
ok "Flatpak apps can start: no extra capabilities" 'grep Cap /proc/$(pgrep -u tv -x x27-htpc)/status; test "$(awk "/^Cap(Inh|Prm|Eff|Amb)/ {print \$2}" /proc/$(pgrep -u tv -x x27-htpc)/status | sort -u)" = 0000000000000000'
ok "SSH is off" '! systemctl -q is-active sshd'
ok "nothing failed to start" 'systemctl --failed --no-legend; test -z "$(systemctl --failed --no-legend)"'
$b key ret; sleep 2; $b shot 11-setup-next; $b key ret; sleep 2; $b shot 12-setup-network
ok "all of that was without a network" '! ip -4 route | grep -q default && ! nmcli -t -f DEVICE,STATE device | grep -E "^e.*:connected$"'
ok "the interface's own log is there" 'journalctl -b -q -t x27-tv --no-pager | grep .'
ok "the interface never crashed" '! journalctl -b -q -t x27-tv -o cat --no-pager | grep -A1 "panicked at"'
logs x27-tv-first
pid=$($b in 'pgrep -o -u tv -x x27-htpc')
$b cable in
until_ok 60 "the network comes up with the cable" 'ip -4 route | grep default'
sleep 5; $b shot 13-cable-in
ok "the interface did not restart for it" "test \"\$(pgrep -o -u tv -x x27-htpc)\" = '$pid'"

# A made-up Xbox controller: it is noticed, and its A button leads on to the next step of setup.
$b in "echo $(base64 -w0 pad.py) | base64 -d >/run/pad.py"
step='grep -E "^setup" /var/home/tv/.config/x27-htpc/config.toml'
before=$($b in "$step")
$b in 'systemd-run -q --unit=test-pad python3 /run/pad.py' || true
until_ok 20 "the TV interface may read a controller" 'n=$(grep -A5 "X-Box 360" /proc/bus/input/devices | grep -o "event[0-9]*"); ls -l /proc/$(pgrep -o -u tv -x x27-htpc)/fd | grep "/$n$"'
until_ok 20 "the controller works" "$step; test \"\$($step)\" != '$before'"
$b shot 14-controller; $b in 'systemctl stop test-pad' || true

ok "remote access turns on" 'systemctl start x27-tv-access && systemctl -q is-active sshd && test -s /run/x27-tv/password'
ok "status for the TV" '/usr/libexec/x27-tv status; /usr/libexec/x27-tv status | grep -q ^access=on'
ok "remote access turns off" 'systemctl stop x27-tv-access && ! systemctl -q is-active sshd && passwd -S tv | grep -E "^tv L"'

$b in 'pkill -9 -u tv -x x27-htpc' || true
sleep 4; until_ok 40 "comes back after a crash" "$up"

$b in 'mkdir -p /run/systemd/system/x27-tv.service.d; printf "[Service]\nExecStart=\nExecStart=/bin/sh -c \"echo reason-from-the-test; exit 1\"\n" >/run/systemd/system/x27-tv.service.d/x.conf; systemctl daemon-reload; systemctl restart x27-tv' || true
until_ok 40 "help on the screen when it cannot start" 'systemctl -q is-active x27-tv-rescue'
ok "the log says why" 'journalctl -b -q -t x27-tv -n 1 -o cat --no-pager | grep -x reason-from-the-test'
sleep 2; $b shot 20-help
$b in 'rm -r /run/systemd/system/x27-tv.service.d; systemctl daemon-reload'; $b key ret
until_ok 60 "Try again starts it" "$up"

# The installer ISO leaves the machine in text mode, multi-user.target. The TV has to start there too.
$b in 'systemctl set-default multi-user.target' || true
$b in 'systemctl --no-block reboot' || true
sleep 25; until_ok 150 "the TV interface runs after a restart" "$up"
sleep 10; $b shot 30-second-start
ok "that was in the installer's text mode" 'systemctl get-default | grep -x multi-user.target && ! systemctl -q is-active graphical.target'
ok "still no login prompt" "$quiet"

logs x27-tv
$b in 'journalctl -b -p warning --no-pager | tail -n 200; echo; echo SELinux:; journalctl -b --no-pager | grep -i "avc: *denied" | tail -n 40' >"$O/warnings.txt"
rm -f "$O/last.log"; $b stop
exit $fails
