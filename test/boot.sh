#!/usr/bin/env bash
# Boots the published image, or the one in IMAGE, in a virtual machine, in a container.
#   test/boot.sh disk            download the image and install it onto a virtual disk
#   test/boot.sh start | stop    the machine; ssh is on port 8222 of this PC, localhost only
#   test/boot.sh key K [K...]    press keys, by QEMU's names: ret esc up down left right home
#   test/boot.sh type TEXT       type lower-case text, digits and - . / : space
#   test/boot.sh shot NAME       save the screen as NAME.png
#   test/boot.sh in COMMAND      run a command as root inside, through the guest agent
#   test/boot.sh clean           remove the disk and the test container's image
# Needs docker, /dev/kvm and about 25 GB. Files land in ${OUT:-~/test/x27-tv}.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); O=${OUT:-$HOME/test/x27-tv}; mkdir -p "$O"
image=${IMAGE:-ghcr.io/gamerx27/x27-htpc:45}; vm=x27-tv-vm
tool() {
  docker image inspect x27-tv-qemu >/dev/null 2>&1 || docker build -q -t x27-tv-qemu --label xlab.test=1 - <<'D' >/dev/null
FROM registry.fedoraproject.org/fedora:45
RUN dnf -y install --setopt=install_weak_deps=False qemu-system-x86-core qemu-device-display-virtio-vga \
      qemu-img edk2-ovmf python3 ImageMagick && dnf clean all
D
}
ctl() { docker exec -i $vm python3 /t/vm.py "$@"; }
case ${1:-} in
  disk)
    docker image inspect "$image" >/dev/null 2>&1 || docker pull "$image"
    rm -f "$O/disk.raw"; truncate -s 24G "$O/disk.raw"
    docker run --rm --privileged --pid=host --ipc=host --security-opt label=disable --label xlab.test=1 \
      -v /dev:/dev -v "$O:/o" -v /var/run/docker.sock:/var/run/docker.sock -v /var/tmp:/var/tmp "$image" \
      bootc install to-disk --source-imgref "docker-daemon:$image" --skip-fetch-check --via-loopback \
        --filesystem btrfs --generic-image --karg rhgb --karg quiet --wipe /o/disk.raw ;;
  start)
    tool; docker rm -f $vm >/dev/null 2>&1 || true
    docker run -d --name $vm --label xlab.test=1 --memory 3g --device /dev/kvm --security-opt label=disable \
      -v "$O:/o" -v "$here:/t:ro" -p 127.0.0.1:8222:2222 x27-tv-qemu bash -c '
        [ -e /o/vars.fd ] || cp /usr/share/edk2/ovmf/OVMF_VARS.fd /o/vars.fd
        exec qemu-system-x86_64 -machine q35 -enable-kvm -cpu host -smp 2 -m 2300 \
          -drive if=pflash,format=raw,readonly=on,file=/usr/share/edk2/ovmf/OVMF_CODE.fd \
          -drive if=pflash,format=raw,file=/o/vars.fd \
          -drive if=virtio,format=raw,file=/o/disk.raw,cache=unsafe \
          -device virtio-vga,xres=1280,yres=720 -display none -device virtio-rng-pci \
          -nic user,model=virtio-net-pci,hostfwd=tcp::2222-:22 \
          -device qemu-xhci,id=usb -audiodev none,id=a -device intel-hda -device hda-output,audiodev=a \
          -chardev socket,path=/run/ga,server=on,wait=off,id=ga -device virtio-serial \
          -device virtserialport,chardev=ga,name=org.qemu.guest_agent.0 \
          -qmp unix:/run/qmp,server=on,wait=off -serial file:/o/serial.log' >/dev/null ;;
  stop) docker rm -f $vm >/dev/null ;;
  key | type | shot | in) ctl "$@" ;;
  clean) docker rm -f $vm >/dev/null 2>&1 || true; docker rmi x27-tv-qemu 2>/dev/null || true; rm -f "$O/disk.raw" "$O/vars.fd" ;;
  *) sed -n '2,12s/^# \{0,1\}//p' "$0"; exit 2 ;;
esac
