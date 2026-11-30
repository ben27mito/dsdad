#!/usr/bin/env bash
# Gera uma ISO live do AeroOS (opcional). Rode como root em um Debian/Ubuntu com internet.
#   sudo bash build-iso.sh      -> cria ./iso-build/live-image-amd64.hybrid.iso
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "Rode como root"; exit 1; }
apt-get update && apt-get install -y live-build
rm -rf iso-build && mkdir iso-build && cd iso-build
lb config --distribution bookworm --architectures amd64 \
  --archive-areas "main contrib non-free-firmware" \
  --binary-images iso-hybrid --debian-installer live \
  --bootappend-live "boot=live components quiet" \
  --apt-recommends false --iso-application AeroOS --iso-volume AeroOS
mkdir -p config/includes.chroot/opt/aeroos config/hooks/normal
cp -r ../install-aero.sh ../assets config/includes.chroot/opt/aeroos/
echo "live-boot live-config live-config-systemd linux-image-amd64 grub-pc grub-efi-amd64 locales" > config/package-lists/base.list.chroot 2>/dev/null || { mkdir -p config/package-lists; echo "live-boot live-config live-config-systemd linux-image-amd64 locales" > config/package-lists/base.list.chroot; }
cat > config/hooks/normal/0100-aero.hook.chroot <<'H'
#!/bin/sh
bash /opt/aeroos/install-aero.sh --chroot --no-autologin
H
chmod +x config/hooks/normal/0100-aero.hook.chroot
lb build
ls -lh *.iso
