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

cat > "$R/tmp/upgrade.sh" <<'CHROOT'
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive HOME=/root LC_ALL=C
apt-get update
apt-get install -y xfce4-power-manager-plugins xfdashboard light-locker lz4
rm -f /etc/xdg/autostart/org.xfce.xfdashboard-autostart.desktop

X=/etc/skel/.config/xfce4/xfconf/xfce-perchannel-xml
P=$X/xfce4-panel.xml
sed -i 's|<value type="int" value="6"/>|<value type="int" value="7"/><value type="int" value="6"/>|' $P
grep -q 'name="plugin-7"' $P || sed -i 's|<property name="plugin-6" type="string" value="clock"/>|<property name="plugin-6" type="string" value="clock">\n   <property name="digital-layout" type="uint" value="3"/>\n   <property name="digital-time-format" type="string" value="%a %e %b  %H:%M"/>\n  </property>\n  <property name="plugin-7" type="string" value="power-manager-plugin"/>|' $P
grep -q 'background-rgba' $P || sed -i 's|<property name="position-locked" type="bool" value="true"/>|&\n   <property name="background-style" type="uint" value="1"/>\n   <property name="background-rgba" type="array"><value type="double" value="0.08"/><value type="double" value="0.08"/><value type="double" value="0.1"/><value type="double" value="0.65"/></property>|' $P
sed -i 's|<value type="int" value="7"/><value type="int" value="7"/>|<value type="int" value="7"/>|' $P

cat > $X/xfce4-power-manager.xml <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfce4-power-manager" version="1.0">
 <property name="xfce4-power-manager" type="empty">
  <property name="show-panel-label" type="int" value="1"/>
  <property name="show-tray-icon" type="bool" value="false"/>
 </property>
</channel>
EOF
cat > $X/xfce4-desktop.xml <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfce4-desktop" version="1.0">
 <property name="desktop-icons" type="empty">
  <property name="style" type="int" value="0"/>
 </property>
</channel>
EOF

C=/etc/skel/.config/compiz-1/compizconfig/Default.ini
grep -q '^\[scale\]' $C || printf '[scale]\ns0_initiate_edge = TopRight\n' >> $C

L=/etc/skel/.config/plank/dock1/launchers
printf '[PlankDockItemPreferences]\nLauncher=file:///usr/share/applications/org.xfce.xfdashboard.desktop\n' > $L/launchpad.dockitem
printf '[PlankDockItemPreferences]\nLauncher=docklet://trash\n' > $L/trash.dockitem
sed -i '/^dock-items=/d' /etc/dconf/db/local.d/00-potatoos
sed -i "/^\[net\/launchpad\/plank\/docks\/dock1\]/a dock-items=['thunar.dockitem','launchpad.dockitem','org.gnome.Epiphany.dockitem','xfce4-terminal.dockitem','org.xfce.mousepad.dockitem','xfce-settings-manager.dockitem','trash.dockitem']" /etc/dconf/db/local.d/00-potatoos
dconf update

G=/usr/share/themes/PotatoGreeter/gtk-3.0
mkdir -p $G
cat > $G/gtk.css <<'EOF'
@import url("../../WhiteSur-Dark/gtk-3.0/gtk.css");
#panel_window { background: transparent; box-shadow: none; }
#login_window, #shutdown_dialog, #restart_dialog { background: rgba(30, 30, 36, 0.55); border-radius: 24px; border: none; box-shadow: 0 10px 40px rgba(0, 0, 0, 0.4); }
#content_frame, #buttonbox_frame { background: transparent; border: none; }
#login_window entry { border-radius: 999px; }
#login_window button { border-radius: 999px; }
#user_image { border-radius: 999px; }
EOF
sed -i 's|^theme-name=.*|theme-name=PotatoGreeter|; /^clock-format=/d' /etc/lightdm/lightdm-gtk-greeter.conf
printf 'clock-format=%%A, %%e %%B   %%H:%%M\nround-user-image=true\n' >> /etc/lightdm/lightdm-gtk-greeter.conf

mkdir -p /etc/systemd/system.conf.d /etc/systemd/user.conf.d /etc/default/grub.d
printf '[Manager]\nDefaultTimeoutStopSec=8s\n' > /etc/systemd/system.conf.d/potato.conf
cp /etc/systemd/system.conf.d/potato.conf /etc/systemd/user.conf.d/potato.conf
systemctl mask NetworkManager-wait-online.service systemd-networkd-wait-online.service
printf 'GRUB_TIMEOUT=1\nGRUB_RECORDFAIL_TIMEOUT=1\n' > /etc/default/grub.d/99-potato.cfg
printf 'COMPRESS=lz4\n' > /etc/initramfs-tools/conf.d/potato
update-initramfs -u
apt-get clean
rm -f /tmp/upgrade.sh
CHROOT

chroot "$R" bash /tmp/upgrade.sh
ln -sfn ../run/systemd/resolve/stub-resolv.conf "$R/etc/resolv.conf"
cleanup

cp "$(ls -1 "$R"/boot/initrd.img-* | sort -V | tail -n1)" "$I/casper/initrd"
chroot "$R" dpkg-query -W -f='${Package} ${Version}\n' > "$I/casper/filesystem.manifest"
du -sx --block-size=1 "$R" | cut -f1 > "$I/casper/filesystem.size"
mksquashfs "$R" "$I/casper/filesystem.squashfs" -comp zstd -noappend
sed -i 's/^set timeout=.*/set timeout=1/; /fsck.mode=skip/!s/ignore_uuid/ignore_uuid fsck.mode=skip/' "$I/boot/grub/grub.cfg"
grub-mkrescue -o "$PWD/PotatoOS-1.1-amd64.iso" "$I" -volid POTATOOS
echo "Done: $PWD/PotatoOS-1.1-amd64.iso"
