#!/usr/bin/env bash
set -euo pipefail

[ "$EUID" -eq 0 ] || { echo "Run with sudo"; exit 1; }

W="$PWD/potato-work"
R="$W/root"
I="$W/iso"
M=http://archive.ubuntu.com/ubuntu

apt-get update
apt-get install -y debootstrap squashfs-tools xorriso grub-pc-bin grub-efi-amd64-bin grub-common mtools git

cleanup() { for d in dev/pts dev proc sys run; do umount -l "$R/$d" 2>/dev/null || true; done; }
trap cleanup EXIT
cleanup
rm -rf "$W"
mkdir -p "$R" "$I/casper" "$I/boot/grub" "$I/.disk"

debootstrap --arch=amd64 noble "$R" "$M"
for d in dev dev/pts proc sys run; do mount --bind "/$d" "$R/$d"; done
cp --remove-destination /etc/resolv.conf "$R/etc/resolv.conf"

cat > "$R/etc/apt/sources.list" <<EOF
deb $M noble main restricted universe multiverse
deb $M noble-updates main restricted universe multiverse
deb $M noble-security main restricted universe multiverse
EOF

mkdir -p "$R/tmp/themes"
for t in gtk-theme icon-theme cursors; do
  git clone --depth=1 "https://github.com/vinceliuice/WhiteSur-$t.git" "$R/tmp/themes/$t"
done

cat > "$R/tmp/setup.sh" <<'CHROOT'
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive HOME=/root LC_ALL=C SUDO_USER=root USER=root LOGNAME=root TERM=xterm
apt-get update
apt-get install -y linux-generic casper initramfs-tools sudo locales \
  xorg lightdm lightdm-gtk-greeter \
  xfce4-session xfce4-panel xfce4-settings xfdesktop4 xfwm4 xfconf xfce4-notifyd xfce4-power-manager xfce4-appfinder \
  thunar xfce4-terminal mousepad ristretto epiphany-browser \
  compiz compiz-plugins compiz-gnome compizconfig-settings-manager mesa-utils \
  plank xfce4-appmenu-plugin appmenu-gtk3-module xfce4-pulseaudio-plugin pulseaudio pavucontrol \
  network-manager-gnome plymouth plymouth-themes librsvg2-bin fonts-inter zram-tools dconf-cli x11-xserver-utils \
  ubiquity ubiquity-frontend-gtk ubiquity-casper sassc libglib2.0-dev-bin libxml2-utils
locale-gen en_US.UTF-8

cd /tmp/themes/gtk-theme && ./install.sh -d /usr/share/themes -c dark
P=$(find . -path '*plank*' -name dock.theme | head -n1)
[ -n "$P" ] && install -Dm644 "$P" /usr/share/plank/themes/WhiteSur/dock.theme
cd /tmp/themes/icon-theme && ./install.sh -d /usr/share/icons
cd /tmp/themes/cursors && ./install.sh

B=/usr/share/potatoos
mkdir -p $B
cat > $B/logo.svg <<'EOF'
<svg xmlns="http://www.w3.org/2000/svg" width="160" height="160">
<g transform="rotate(-25 80 80)"><ellipse cx="80" cy="80" rx="48" ry="66" fill="#f2f2f2"/>
<g fill="#000"><ellipse cx="64" cy="58" rx="5" ry="3"/><ellipse cx="98" cy="82" rx="4" ry="3"/><ellipse cx="72" cy="110" rx="5" ry="3"/></g></g>
</svg>
EOF
cat > $B/wall.svg <<'EOF'
<svg xmlns="http://www.w3.org/2000/svg" width="1920" height="1080">
<defs><linearGradient id="a" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#1b1b4b"/><stop offset=".55" stop-color="#7a3e8e"/><stop offset="1" stop-color="#f2a65a"/></linearGradient></defs>
<rect width="1920" height="1080" fill="url(#a)"/>
<path d="M0 760C420 560 800 960 1240 760S1760 620 1920 700V1080H0Z" fill="#2a1f55" opacity=".55"/>
<path d="M0 900C500 720 900 1060 1400 880S1800 840 1920 860V1080H0Z" fill="#140f30" opacity=".7"/>
</svg>
EOF
rsvg-convert $B/wall.svg -o $B/wall.png

T=/usr/share/plymouth/themes/potatoos
mkdir -p $T
rsvg-convert $B/logo.svg -o $T/logo.png
echo '<svg xmlns="http://www.w3.org/2000/svg" width="240" height="6"><rect width="240" height="6" rx="3" fill="#fff"/></svg>' | rsvg-convert -o $T/bar.png
echo '<svg xmlns="http://www.w3.org/2000/svg" width="240" height="6"><rect width="240" height="6" rx="3" fill="#444"/></svg>' | rsvg-convert -o $T/track.png
cat > $T/potatoos.plymouth <<EOF
[Plymouth Theme]
Name=PotatoOS
ModuleName=script

[script]
ImageDir=$T
ScriptFile=$T/potatoos.script
EOF
cat > $T/potatoos.script <<'EOF'
Window.SetBackgroundTopColor(0, 0, 0);
Window.SetBackgroundBottomColor(0, 0, 0);
logo = Sprite(Image("logo.png"));
logo.SetX(Window.GetWidth() / 2 - 80);
logo.SetY(Window.GetHeight() / 2 - 130);
x = Window.GetWidth() / 2 - 120;
y = Window.GetHeight() / 2 + 90;
track = Sprite(Image("track.png"));
track.SetPosition(x, y, 1);
full = Image("bar.png");
bar = Sprite();
bar.SetPosition(x, y, 2);
fun progress(time, p) {
  w = Math.Int(240 * p);
  if (w > 0) bar.SetImage(full.Scale(w, 6));
}
Plymouth.SetBootProgressFunction(progress);
EOF
update-alternatives --install /usr/share/plymouth/themes/default.plymouth default.plymouth $T/potatoos.plymouth 200
update-alternatives --set default.plymouth $T/potatoos.plymouth

cat > /etc/lightdm/lightdm-gtk-greeter.conf <<EOF
[greeter]
background=$B/wall.png
theme-name=WhiteSur-Dark
icon-theme-name=WhiteSur-dark
font-name=Inter 11
default-user-image=$B/logo.svg
position=50%,center 50%,center
indicators=~spacer;~clock;~spacer;~power
EOF
mkdir -p /etc/lightdm/lightdm.conf.d
printf '[Seat:*]\nuser-session=xfce\ngreeter-session=lightdm-gtk-greeter\n' > /etc/lightdm/lightdm.conf.d/50-potatoos.conf

mkdir -p /etc/compizconfig /etc/skel/.config/compiz-1/compizconfig
printf '[general]\nbackend = ini\nprofile = \nplugin_list_autosort = true\n' > /etc/compizconfig/config
cat > /etc/skel/.config/compiz-1/compizconfig/Default.ini <<'EOF'
[core]
s0_active_plugins = core;composite;opengl;decor;move;resize;place;regex;imgpng;animation;fade;scale;expo;grid;session;
[animation]
s0_minimize_effects = Magic Lamp;
s0_minimize_durations = 350;
s0_minimize_matches = (type=Normal | Dialog | ModalDialog | Unknown);
s0_minimize_options = ;
s0_open_effects = Zoom;
s0_open_durations = 200;
s0_open_matches = (type=Normal | Dialog | ModalDialog | Unknown);
s0_open_options = ;
s0_close_effects = Fade;
s0_close_durations = 150;
s0_close_matches = (type=Normal | Dialog | ModalDialog | Unknown);
s0_close_options = ;
EOF

cat > /usr/local/bin/potato-session <<'EOF'
#!/bin/sh
if ! glxinfo -B 2>/dev/null | grep -qi llvmpipe; then
  compiz --replace ccp &
fi
for o in $(xrandr | awk '/ connected/{print $1}'); do
  p=/backdrop/screen0/monitor$o/workspace0
  xfconf-query -c xfce4-desktop -p $p/last-image -n -t string -s /usr/share/potatoos/wall.png
  xfconf-query -c xfce4-desktop -p $p/image-style -n -t int -s 5
done
sleep 2
exec plank
EOF
chmod +x /usr/local/bin/potato-session
printf '[Desktop Entry]\nType=Application\nName=PotatoOS Session\nExec=potato-session\nOnlyShowIn=XFCE;\n' > /etc/xdg/autostart/potato-session.desktop

L=/etc/skel/.config/plank/dock1/launchers
mkdir -p $L
for a in thunar org.gnome.Epiphany xfce4-terminal org.xfce.mousepad xfce-settings-manager; do
  printf '[PlankDockItemPreferences]\nLauncher=file:///usr/share/applications/%s.desktop\n' $a > $L/$a.dockitem
done

mkdir -p /etc/dconf/profile /etc/dconf/db/local.d
printf 'user-db:user\nsystem-db:local\n' > /etc/dconf/profile/user
cat > /etc/dconf/db/local.d/00-potatoos <<'EOF'
[net/launchpad/plank/docks/dock1]
theme='WhiteSur'
zoom-enabled=true
zoom-percent=160
icon-size=48
hide-mode='none'

[org/gnome/desktop/wm/preferences]
button-layout='close,minimize,maximize:'
theme='WhiteSur-Dark'

[org/gnome/metacity/theme]
name='WhiteSur-Dark'
EOF
dconf update

X=/etc/skel/.config/xfce4/xfconf/xfce-perchannel-xml
mkdir -p $X
cat > $X/xsettings.xml <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xsettings" version="1.0">
 <property name="Net" type="empty">
  <property name="ThemeName" type="string" value="WhiteSur-Dark"/>
  <property name="IconThemeName" type="string" value="WhiteSur-dark"/>
 </property>
 <property name="Gtk" type="empty">
  <property name="FontName" type="string" value="Inter 10"/>
  <property name="CursorThemeName" type="string" value="WhiteSur-cursors"/>
  <property name="DecorationLayout" type="string" value="close,minimize,maximize:"/>
  <property name="Modules" type="string" value="appmenu-gtk-module"/>
  <property name="ShellShowsMenubar" type="bool" value="true"/>
 </property>
</channel>
EOF
cat > $X/xfwm4.xml <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfwm4" version="1.0">
 <property name="general" type="empty">
  <property name="theme" type="string" value="WhiteSur-Dark"/>
  <property name="button_layout" type="string" value="CHM|"/>
 </property>
</channel>
EOF
cat > $X/xfce4-keyboard-shortcuts.xml <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfce4-keyboard-shortcuts" version="1.0">
 <property name="commands" type="empty">
  <property name="custom" type="empty">
   <property name="&lt;Super&gt;space" type="string" value="xfce4-appfinder --collapsed"/>
  </property>
 </property>
</channel>
EOF
cat > $X/xfce4-panel.xml <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfce4-panel" version="1.0">
 <property name="configver" type="int" value="2"/>
 <property name="panels" type="array">
  <value type="int" value="1"/>
  <property name="panel-1" type="empty">
   <property name="position" type="string" value="p=6;x=0;y=0"/>
   <property name="position-locked" type="bool" value="true"/>
   <property name="length" type="uint" value="100"/>
   <property name="size" type="uint" value="28"/>
   <property name="plugin-ids" type="array">
    <value type="int" value="1"/><value type="int" value="2"/><value type="int" value="3"/>
    <value type="int" value="4"/><value type="int" value="5"/><value type="int" value="6"/>
   </property>
  </property>
 </property>
 <property name="plugins" type="empty">
  <property name="plugin-1" type="string" value="applicationsmenu">
   <property name="button-icon" type="string" value="$B/logo.svg"/>
   <property name="show-button-title" type="bool" value="false"/>
  </property>
  <property name="plugin-2" type="string" value="appmenu"/>
  <property name="plugin-3" type="string" value="separator">
   <property name="expand" type="bool" value="true"/>
   <property name="style" type="uint" value="0"/>
  </property>
  <property name="plugin-4" type="string" value="systray"/>
  <property name="plugin-5" type="string" value="pulseaudio"/>
  <property name="plugin-6" type="string" value="clock"/>
 </property>
</channel>
EOF

printf 'ALGO=lz4\nPERCENT=60\n' > /etc/default/zramswap
cat > /etc/casper.conf <<'EOF'
export USERNAME="potato"
export USERFULLNAME="Potato"
export HOST="potatoos"
export BUILD_SYSTEM="Ubuntu"
export FLAVOUR="PotatoOS"
EOF
sed -i 's/^PRETTY_NAME=.*/PRETTY_NAME="PotatoOS 1.0"/' /usr/lib/os-release
printf 'network:\n  version: 2\n  renderer: NetworkManager\n' > /etc/netplan/01-nm.yaml
chmod 600 /etc/netplan/01-nm.yaml

update-initramfs -u
apt-get clean
rm -rf /tmp/themes
truncate -s 0 /etc/machine-id
CHROOT

chroot "$R" bash /tmp/setup.sh
rm -f "$R/tmp/setup.sh" "$R/etc/resolv.conf"
ln -s ../run/systemd/resolve/stub-resolv.conf "$R/etc/resolv.conf"
cleanup

cp "$(ls -1 "$R"/boot/vmlinuz-* | sort -V | tail -n1)" "$I/casper/vmlinuz"
cp "$(ls -1 "$R"/boot/initrd.img-* | sort -V | tail -n1)" "$I/casper/initrd"
chroot "$R" dpkg-query -W -f='${Package} ${Version}\n' > "$I/casper/filesystem.manifest"
printf 'ubiquity\nubiquity-frontend-gtk\nubiquity-casper\ncasper\n' > "$I/casper/filesystem.manifest-remove"
du -sx --block-size=1 "$R" | cut -f1 > "$I/casper/filesystem.size"
mksquashfs "$R" "$I/casper/filesystem.squashfs" -comp zstd -noappend
echo "PotatoOS 1.0 amd64" > "$I/.disk/info"

cat > "$I/boot/grub/grub.cfg" <<'EOF'
set timeout=3
menuentry "PotatoOS" {
  linux /casper/vmlinuz boot=casper ignore_uuid quiet splash ---
  initrd /casper/initrd
}
menuentry "Install PotatoOS" {
  linux /casper/vmlinuz boot=casper ignore_uuid only-ubiquity quiet splash ---
  initrd /casper/initrd
}
menuentry "PotatoOS (safe graphics)" {
  linux /casper/vmlinuz boot=casper ignore_uuid nomodeset ---
  initrd /casper/initrd
}
EOF

grub-mkrescue -o "$PWD/PotatoOS-1.0-amd64.iso" "$I" -volid POTATOOS
echo "Done: $PWD/PotatoOS-1.0-amd64.iso"
