#!/usr/bin/env bash
set -euo pipefail

[ "$EUID" -eq 0 ] || { echo "Run with sudo"; exit 1; }

W="$PWD/potato-work"
R="$W/root"
I="$W/iso"
[ -d "$R/usr/share/potatoos" ] || { echo "potato-work not found here"; exit 1; }

cleanup() { for d in dev/pts dev proc sys run; do umount -l "$R/$d" 2>/dev/null || true; done; }
trap cleanup EXIT
cleanup
for d in dev dev/pts proc sys run; do mount --bind "/$d" "$R/$d"; done
rm -f "$R/etc/resolv.conf"
cp -L /etc/resolv.conf "$R/etc/resolv.conf"

cat > "$R/tmp/calamares.sh" <<'CHROOT'
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive HOME=/root LC_ALL=C TERM=xterm
apt-get update
apt-get purge -y ubiquity ubiquity-frontend-gtk ubiquity-casper
apt-get install -y casper calamares qml-module-qtquick2 qml-module-qtquick-window2 grub-efi-amd64 grub-pc-bin efibootmgr os-prober dosfstools e2fsprogs squashfs-tools rsync

C=/etc/calamares
B=$C/branding/potatoos
mkdir -p $C/modules $B

cat > $C/settings.conf <<'EOF'
---
modules-search: [ local ]
instances:
  - id: cleanup
    module: shellprocess
    config: cleanup.conf
sequence:
  - show: [ welcome, locale, keyboard, partition, users, summary ]
  - exec: [ partition, mount, unpackfs, machineid, fstab, locale, keyboard, localecfg, "shellprocess@cleanup", users, displaymanager, networkcfg, hwclock, initramfscfg, initramfs, grubcfg, bootloader, umount ]
  - show: [ finished ]
branding: potatoos
prompt-install: true
dont-chroot: false
EOF

cat > $B/branding.desc <<'EOF'
---
componentName: potatoos
welcomeStyleCalamares: true
strings:
  productName: PotatoOS
  shortProductName: PotatoOS
  version: "1.2"
  shortVersion: "1.2"
  versionedName: PotatoOS 1.2
  shortVersionedName: PotatoOS 1.2
  bootloaderEntryName: PotatoOS
images:
  productLogo: logo.svg
  productIcon: logo.svg
slideshow: show.qml
slideshowAPI: 2
style:
  SidebarBackground: "#1c1c1e"
  SidebarText: "#ffffff"
  SidebarTextCurrent: "#1c1c1e"
  SidebarBackgroundCurrent: "#f2f2f2"
EOF
cp /usr/share/potatoos/logo.svg $B/logo.svg
cat > $B/show.qml <<'EOF'
import QtQuick 2.0
import calamares.slideshow 1.0
Presentation {
    Slide {
        Text {
            anchors.centerIn: parent
            text: "Installing PotatoOS"
            font.pixelSize: 28
        }
    }
}
EOF

cat > $C/modules/welcome.conf <<'EOF'
---
requirements:
  requiredStorage: 16
  requiredRam: 1.5
  check: [ storage, ram, root ]
  required: [ storage, ram, root ]
EOF
cat > $C/modules/locale.conf <<'EOF'
---
region: "Asia"
zone: "Karachi"
EOF
cat > $C/modules/partition.conf <<'EOF'
---
efi:
  mountPoint: "/boot/efi"
  recommendedSize: 512MiB
userSwapChoices: [ none ]
initialSwapChoice: none
initialPartitioningChoice: none
defaultFileSystemType: "ext4"
EOF
cat > $C/modules/mount.conf <<'EOF'
---
extraMounts:
  - device: proc
    fs: proc
    mountPoint: /proc
  - device: sys
    fs: sysfs
    mountPoint: /sys
  - device: /dev
    mountPoint: /dev
    options: [ bind ]
  - device: tmpfs
    fs: tmpfs
    mountPoint: /run
  - device: /run/udev
    mountPoint: /run/udev
    options: [ bind ]
  - device: efivarfs
    fs: efivarfs
    mountPoint: /sys/firmware/efi/efivars
    efi: true
EOF
cat > $C/modules/unpackfs.conf <<'EOF'
---
unpack:
  - source: "/cdrom/casper/filesystem.squashfs"
    sourcefs: "squashfs"
    destination: ""
EOF
cat > $C/modules/users.conf <<'EOF'
---
defaultGroups: [ adm, cdrom, dip, plugdev, users, audio, video ]
sudoersGroup: sudo
autologinGroup: autologin
doAutologin: false
setRootPassword: false
passwordRequirements:
  minLength: 4
user:
  shell: /bin/bash
hostname:
  location: EtcFile
  writeHostsFile: true
EOF
cat > $C/modules/displaymanager.conf <<'EOF'
---
displaymanagers: [ lightdm ]
defaultDesktopEnvironment:
  executable: "startxfce4"
  desktopFile: "xfce"
basicSetup: false
EOF
cat > $C/modules/bootloader.conf <<'EOF'
---
efiBootLoader: "grub"
grubInstall: "grub-install"
grubMkconfig: "grub-mkconfig"
grubCfg: "/boot/grub/grub.cfg"
grubProbe: "grub-probe"
efiBootMgr: "efibootmgr"
efiBootloaderId: "PotatoOS"
installEFIFallback: true
EOF
cat > $C/modules/grubcfg.conf <<'EOF'
---
overwrite: false
keepDistributor: false
defaults:
  GRUB_TIMEOUT: 1
  GRUB_DEFAULT: "saved"
  GRUB_DISABLE_SUBMENU: true
  GRUB_TERMINAL_OUTPUT: "console"
  GRUB_DISABLE_RECOVERY: true
EOF
cat > $C/modules/finished.conf <<'EOF'
---
restartNowMode: user-unchecked
restartNowCommand: "systemctl -i reboot"
EOF
cat > $C/modules/cleanup.conf <<'EOF'
---
dontChroot: false
timeout: 600
script:
  - "rm -f /usr/share/applications/potatoos-install.desktop /etc/skel/.config/plank/dock1/launchers/install.dockitem"
  - "apt-get purge -y casper calamares"
EOF

cat > /usr/share/applications/potatoos-install.desktop <<'EOF'
[Desktop Entry]
Type=Application
Name=Install PotatoOS
Exec=sudo -E calamares
Icon=/usr/share/potatoos/logo.svg
Categories=System;
EOF
L=/etc/skel/.config/plank/dock1/launchers
printf '[PlankDockItemPreferences]\nLauncher=file:///usr/share/applications/potatoos-install.desktop\n' > $L/install.dockitem
sed -i "/^dock-items=/{/install.dockitem/!s/\['/['install.dockitem','/}" /etc/dconf/db/local.d/00-potatoos
dconf update
update-initramfs -u
apt-get clean
rm -f /tmp/calamares.sh
CHROOT

chroot "$R" bash /tmp/calamares.sh
ln -sfn ../run/systemd/resolve/stub-resolv.conf "$R/etc/resolv.conf"
cleanup

cp "$(ls -1 "$R"/boot/vmlinuz-* | sort -V | tail -n1)" "$I/casper/vmlinuz"
cp "$(ls -1 "$R"/boot/initrd.img-* | sort -V | tail -n1)" "$I/casper/initrd"
chroot "$R" dpkg-query -W -f='${Package} ${Version}\n' > "$I/casper/filesystem.manifest"
rm -f "$I/casper/filesystem.manifest-remove"
du -sx --block-size=1 "$R" | cut -f1 > "$I/casper/filesystem.size"
rm -f "$I/casper/filesystem.squashfs"
mksquashfs "$R" "$I/casper/filesystem.squashfs" -comp zstd -noappend
sed -i '/^menuentry "Install PotatoOS"/,/^}/d' "$I/boot/grub/grub.cfg"
grub-mkrescue -o "$PWD/PotatoOS-1.2-amd64.iso" "$I" -volid POTATOOS
echo "Done: $PWD/PotatoOS-1.2-amd64.iso"
