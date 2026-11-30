#!/usr/bin/env bash
# ==========================================================================
#  AeroOS  -  Debian 12 + Openbox + tema Frutiger Aero, afinado p/ 2 GB RAM
#  Uso (como root, em um Debian 12 "netinst" SEM ambiente grafico):
#       bash install-aero.sh [--user=NOME] [--no-autologin] [--chroot]
# ==========================================================================
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

[ "$(id -u)" = 0 ] || { echo "Execute como root (su -  ou sudo)."; exit 1; }

HERE="$(cd "$(dirname "$0")" && pwd)"
CHROOT=0; AUTOLOGIN=1; U="${SUDO_USER:-}"
for a in "$@"; do
  case "$a" in
    --chroot) CHROOT=1 ;;
    --no-autologin) AUTOLOGIN=0 ;;
    --user=*) U="${a#--user=}" ;;
  esac
done
if [ "$CHROOT" = 0 ] && [ -z "$U" ]; then
  U="$(awk -F: '$3>=1000 && $3<60000 {print $1; exit}' /etc/passwd)"
fi
[ "$CHROOT" = 1 ] || [ -n "$U" ] || { echo "Nenhum usuario comum encontrado. Use --user=NOME"; exit 1; }
NOW="--now"; [ "$CHROOT" = 1 ] && NOW=""
say(){ printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }

# --------------------------------------------------------------------------
say "1/9  Pacotes (sem recomendados = leve)"
apt-get update
apt-get install -y --no-install-recommends \
  xserver-xorg-core xserver-xorg-input-libinput x11-xserver-utils xinit xdotool \
  openbox obconf tint2 picom feh librsvg2-bin lxappearance \
  lightdm lightdm-gtk-greeter lxpolkit policykit-1 dbus-x11 \
  pcmanfm lxterminal mousepad yad gvfs \
  network-manager network-manager-gnome \
  alsa-utils volumeicon-alsa pulseaudio \
  fonts-open-sans fonts-dejavu-core adwaita-icon-theme gnome-themes-extra \
  zram-tools earlyoom sudo curl ca-certificates \
  firefox-esr
apt-get install -y --no-install-recommends open-vm-tools-desktop spice-vdagent 2>/dev/null || true
apt-get install -y --no-install-recommends virtualbox-guest-x11 2>/dev/null || true

# --------------------------------------------------------------------------
say "2/9  Controle de memoria (zram + sysctl + earlyoom)"
cat > /etc/default/zramswap <<'EOF'
ALGO=zstd
PERCENT=55
PRIORITY=100
EOF
cat > /etc/sysctl.d/99-aeroos.conf <<'EOF'
# AeroOS - perfil para 2 GB de RAM
vm.swappiness=100
vm.page-cluster=0
vm.vfs_cache_pressure=100
vm.dirty_background_ratio=5
vm.dirty_ratio=15
vm.watermark_boost_factor=0
vm.watermark_scale_factor=100
vm.min_free_kbytes=32768
kernel.nmi_watchdog=0
EOF
cat > /etc/default/earlyoom <<'EOF'
EARLYOOM_ARGS="-r 60 -m 6 -s 6 --avoid '(^|/)(Xorg|openbox|lightdm|systemd|tint2|picom)$' --prefer '(^|/)(firefox-esr|Web Content|WebExtensions|Isolated Web Co)$'"
EOF
mkdir -p /etc/systemd/journald.conf.d
cat > /etc/systemd/journald.conf.d/aeroos.conf <<'EOF'
[Journal]
Storage=volatile
RuntimeMaxUse=16M
EOF
# /tmp em RAM limitado
grep -q 'aeroos-tmp' /etc/fstab || echo 'tmpfs /tmp tmpfs defaults,noatime,nosuid,nodev,size=256m,mode=1777 0 0 # aeroos-tmp' >> /etc/fstab

for s in bluetooth cups cups-browsed avahi-daemon ModemManager apt-daily.timer apt-daily-upgrade.timer man-db.timer; do
  systemctl disable $NOW "$s" 2>/dev/null || true
done
systemctl enable zramswap earlyoom NetworkManager lightdm 2>/dev/null || true
systemctl set-default graphical.target 2>/dev/null || true

# GRUB: boot rapido, sem zswap (zram ja comprime)
if [ -f /etc/default/grub ]; then
  sed -i 's/^GRUB_TIMEOUT=.*/GRUB_TIMEOUT=2/' /etc/default/grub
  sed -i 's/^GRUB_CMDLINE_LINUX_DEFAULT=.*/GRUB_CMDLINE_LINUX_DEFAULT="quiet loglevel=3 zswap.enabled=0 transparent_hugepage=madvise"/' /etc/default/grub
  [ "$CHROOT" = 1 ] || { command -v update-grub >/dev/null && update-grub 2>/dev/null || true; }
fi

# --------------------------------------------------------------------------
say "3/9  Ferramentas AeroOS (aero-ram, aero-mem, aero-effects)"
cat > /usr/local/bin/aero-ram <<'EOF'
#!/bin/sh
# Mostra uso de RAM e zram na barra
awk '/MemTotal/{t=$2} /MemAvailable/{a=$2} /SwapTotal/{st=$2} /SwapFree/{sf=$2}
END{ printf "RAM %d/%d MB  |  zram %d MB\n", (t-a)/1024, t/1024, (st-sf)/1024 }' /proc/meminfo
EOF
cat > /usr/local/sbin/aero-dropcaches <<'EOF'
#!/bin/sh
sync
echo 3 > /proc/sys/vm/drop_caches
echo 1 > /proc/sys/vm/compact_memory 2>/dev/null || true
EOF
cat > /usr/local/bin/aero-mem <<'EOF'
#!/bin/bash
# Central de Memoria AeroOS
report() {
  echo "=== MEMORIA ==="; free -m
  echo; echo "=== ZRAM (swap comprimido) ==="; zramctl 2>/dev/null || echo "zram indisponivel"
  echo; echo "=== TOP 8 PROCESSOS POR RAM ==="
  ps -eo rss,pid,comm --sort=-rss | head -9 | awk 'NR==1{print "  RSS(MB)   PID  PROCESSO"; next}{printf "  %7.1f %6d  %s\n",$1/1024,$2,$3}'
  echo; echo "=== EARLYOOM ==="; systemctl is-active earlyoom
}
while true; do
  report | yad --title="Central de Memória AeroOS" --text-info --fontname="Monospace 10" \
    --width=560 --height=480 --center --window-icon=utilities-system-monitor \
    --button="Liberar cache!edit-clear:2" --button="Atualizar!view-refresh:3" --button="Fechar!window-close:0"
  case $? in
    2) sudo /usr/local/sbin/aero-dropcaches ;;
    3) ;;
    *) break ;;
  esac
done
EOF
cat > /usr/local/bin/aero-effects <<'EOF'
#!/bin/bash
# aero-effects leve|vidro|off   (leve = sombras; vidro = blur, requer GPU 3D da VM)
pkill picom 2>/dev/null; sleep 0.3
case "${1:-leve}" in
  off)   notify=off ;;
  vidro) picom --config "$HOME/.config/picom/picom-vidro.conf" -b ;;
  *)     picom --config "$HOME/.config/picom/picom.conf" -b ;;
esac
EOF
chmod +x /usr/local/bin/aero-ram /usr/local/bin/aero-mem /usr/local/bin/aero-effects /usr/local/sbin/aero-dropcaches
echo '%sudo ALL=(root) NOPASSWD: /usr/local/sbin/aero-dropcaches' > /etc/sudoers.d/aeroos
chmod 440 /etc/sudoers.d/aeroos

# --------------------------------------------------------------------------
say "4/9  Papel de parede + tela de login"
mkdir -p /usr/share/backgrounds
if [ -f "$HERE/assets/wallpaper.svg" ]; then
  rsvg-convert -w 1920 -h 1080 "$HERE/assets/wallpaper.svg" -o /usr/share/backgrounds/aero.png
  cp "$HERE/assets/wallpaper.svg" /usr/share/backgrounds/aero.svg
fi
cat > /etc/lightdm/lightdm-gtk-greeter.conf <<'EOF'
[greeter]
background=/usr/share/backgrounds/aero.png
theme-name=Adwaita
icon-theme-name=Adwaita
font-name=Open Sans 11
indicators=~host;~spacer;~clock;~spacer;~session;~power
clock-format=%H:%M  -  %d/%m/%Y
user-background=false
position=50%,center
EOF
mkdir -p /etc/lightdm/lightdm.conf.d
{
  echo "[Seat:*]"
  echo "user-session=openbox"
  echo "greeter-session=lightdm-gtk-greeter"
  if [ "$AUTOLOGIN" = 1 ] && [ -n "$U" ]; then
    echo "autologin-user=$U"; echo "autologin-user-timeout=0"; echo "autologin-session=openbox"
  fi
} > /etc/lightdm/lightdm.conf.d/50-aeroos.conf
[ -n "$U" ] && { usermod -aG sudo,audio,video,netdev "$U" 2>/dev/null || true; getent group autologin >/dev/null && usermod -aG autologin "$U" || true; }
getent group nopasswdlogin >/dev/null || groupadd -r nopasswdlogin 2>/dev/null || true

# --------------------------------------------------------------------------
say "5/9  Tema Openbox 'AeroGlass' (barras de titulo de vidro)"
T=/usr/share/themes/AeroGlass/openbox-3
mkdir -p "$T"
cp /usr/share/themes/Clearlooks/openbox-3/*.xbm "$T"/ 2>/dev/null || true
cat > "$T/themerc" <<'EOF'
border.width: 1
padding.width: 6
padding.height: 4
window.handle.width: 0
window.client.padding.width: 0
window.active.border.color: #3a9ccc
window.inactive.border.color: #9dbdce
window.active.client.color: #e6f6fd
window.inactive.client.color: #eef6fa
window.active.title.separator.color: #2a86b8
window.inactive.title.separator.color: #9dbdce

window.active.title.bg: Raised Gradient SplitVertical
window.active.title.bg.color: #b4eaff
window.active.title.bg.color.splitTo: #86d6f8
window.active.title.bg.colorTo: #2c9fdc
window.active.title.bg.colorTo.splitTo: #56bdee
window.inactive.title.bg: Raised Gradient SplitVertical
window.inactive.title.bg.color: #eef6fa
window.inactive.title.bg.color.splitTo: #dce9f0
window.inactive.title.bg.colorTo: #b5cbd8
window.inactive.title.bg.colorTo.splitTo: #c6d8e2

window.active.label.bg: Parentrelative
window.inactive.label.bg: Parentrelative
window.active.label.text.color: #ffffff
window.inactive.label.text.color: #5d7f90
window.label.text.justify: Left

window.active.handle.bg: Flat Solid
window.active.handle.bg.color: #56bdee
window.inactive.handle.bg: Flat Solid
window.inactive.handle.bg.color: #c6d8e2
window.active.grip.bg: Parentrelative
window.inactive.grip.bg: Parentrelative

window.active.button.unpressed.bg: Parentrelative
window.active.button.hover.bg: Flat Gradient Vertical
window.active.button.hover.bg.color: #ffffff
window.active.button.hover.bg.colorTo: #bdeaff
window.active.button.pressed.bg: Flat Solid
window.active.button.pressed.bg.color: #1b78ad
window.active.button.disabled.bg: Parentrelative
window.active.button.toggled.bg: Parentrelative
window.inactive.button.unpressed.bg: Parentrelative
window.inactive.button.hover.bg: Parentrelative
window.inactive.button.pressed.bg: Flat Solid
window.inactive.button.pressed.bg.color: #7fa3b5
window.active.button.unpressed.image.color: #ffffff
window.active.button.hover.image.color: #0b4f78
window.active.button.pressed.image.color: #ffffff
window.active.button.disabled.image.color: #9ad2ee
window.active.button.toggled.unpressed.image.color: #ffffff
window.active.button.toggled.hover.image.color: #0b4f78
window.active.button.toggled.pressed.image.color: #ffffff
window.inactive.button.unpressed.image.color: #7fa3b5
window.inactive.button.hover.image.color: #3d6b82
window.inactive.button.pressed.image.color: #ffffff
window.inactive.button.disabled.image.color: #b5cbd8
window.inactive.button.toggled.unpressed.image.color: #7fa3b5
window.inactive.button.toggled.hover.image.color: #3d6b82
window.inactive.button.toggled.pressed.image.color: #ffffff

menu.border.color: #3a9ccc
menu.border.width: 1
menu.overlap: 0
menu.title.bg: Raised Gradient SplitVertical
menu.title.bg.color: #b4eaff
menu.title.bg.color.splitTo: #86d6f8
menu.title.bg.colorTo: #2c9fdc
menu.title.bg.colorTo.splitTo: #56bdee
menu.title.text.color: #ffffff
menu.title.text.justify: Center
menu.items.bg: Flat Gradient Vertical
menu.items.bg.color: #f7fcff
menu.items.bg.colorTo: #d9eefa
menu.items.text.color: #0b3b57
menu.items.disabled.text.color: #8fb0c0
menu.items.active.bg: Raised Gradient SplitVertical
menu.items.active.bg.color: #d6f3ff
menu.items.active.bg.color.splitTo: #aee3fb
menu.items.active.bg.colorTo: #5cc0f0
menu.items.active.bg.colorTo.splitTo: #82d3f7
menu.items.active.text.color: #04304a
menu.separator.color: #9dcce4
menu.separator.width: 1
menu.separator.padding.width: 4
menu.separator.padding.height: 3

osd.border.color: #3a9ccc
osd.border.width: 1
osd.bg: Flat Gradient Vertical
osd.bg.color: #f7fcff
osd.bg.colorTo: #bfe6f8
osd.label.bg: Parentrelative
osd.label.text.color: #0b3b57
osd.hilight.bg: Flat Gradient Vertical
osd.hilight.bg.color: #86d6f8
osd.hilight.bg.colorTo: #2c9fdc
osd.unhilight.bg: Flat Solid
osd.unhilight.bg.color: #dcecf5
EOF

# --------------------------------------------------------------------------
say "6/9  Configuracoes do usuario (skel): Openbox, tint2, picom, GTK"
S=/etc/skel/.config
mkdir -p $S/openbox $S/tint2 $S/picom $S/gtk-3.0 $S/lxterminal

# Openbox: parte do rc.xml padrao, troca tema e adiciona atalhos
cp /etc/xdg/openbox/rc.xml $S/openbox/rc.xml
sed -i '0,/<name>[^<]*<\/name>/s//<name>AeroGlass<\/name>/' $S/openbox/rc.xml
sed -i 's#<titleLayout>[^<]*</titleLayout>#<titleLayout>NLIMC</titleLayout>#' $S/openbox/rc.xml
sed -i 's#</keyboard>#<keybind key="C-Escape"><action name="ShowMenu"><menu>root-menu</menu></action></keybind>\n<keybind key="W-e"><action name="Execute"><command>pcmanfm</command></action></keybind>\n<keybind key="W-t"><action name="Execute"><command>lxterminal</command></action></keybind>\n<keybind key="W-m"><action name="Execute"><command>aero-mem</command></action></keybind>\n</keyboard>#' $S/openbox/rc.xml

cat > $S/openbox/menu.xml <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<openbox_menu xmlns="http://openbox.org/3.4/menu">
<menu id="root-menu" label="AeroOS">
  <item label="Navegador Web"><action name="Execute"><command>firefox-esr</command></action></item>
  <item label="Arquivos"><action name="Execute"><command>pcmanfm</command></action></item>
  <item label="Terminal"><action name="Execute"><command>lxterminal</command></action></item>
  <item label="Editor de Texto"><action name="Execute"><command>mousepad</command></action></item>
  <separator/>
  <item label="Central de Memória"><action name="Execute"><command>aero-mem</command></action></item>
  <menu id="fx" label="Efeitos visuais">
    <item label="Leve (sombras)"><action name="Execute"><command>aero-effects leve</command></action></item>
    <item label="Vidro (blur, usa GPU)"><action name="Execute"><command>aero-effects vidro</command></action></item>
    <item label="Desligado (máx. desempenho)"><action name="Execute"><command>aero-effects off</command></action></item>
  </menu>
  <separator/>
  <menu id="cfg" label="Configurações">
    <item label="Rede"><action name="Execute"><command>nm-connection-editor</command></action></item>
    <item label="Volume"><action name="Execute"><command>x-terminal-emulator -e alsamixer</command></action></item>
    <item label="Aparência (GTK)"><action name="Execute"><command>lxappearance</command></action></item>
    <item label="Janelas (Openbox)"><action name="Execute"><command>obconf</command></action></item>
  </menu>
  <separator/>
  <item label="Sair da sessão"><action name="Exit"/></item>
  <item label="Reiniciar"><action name="Execute"><command>systemctl reboot</command></action></item>
  <item label="Desligar"><action name="Execute"><command>systemctl poweroff</command></action></item>
</menu>
</openbox_menu>
EOF

cat > $S/openbox/autostart <<'EOF'
xset s off -dpms &
feh --bg-fill /usr/share/backgrounds/aero.png &
picom --config ~/.config/picom/picom.conf -b &
lxpolkit &
tint2 &
nm-applet &
volumeicon &
EOF

cat > $S/picom/picom.conf <<'EOF'
backend = "xrender";
vsync = false;
use-damage = true;
fading = false;
shadow = true;
shadow-radius = 12;
shadow-offset-x = -8;
shadow-offset-y = -6;
shadow-opacity = 0.32;
shadow-exclude = [ "window_type = 'dock'", "class_g = 'tint2'", "_GTK_FRAME_EXTENTS@:c" ];
corner-radius = 8;
rounded-corners-exclude = [ "window_type = 'dock'", "class_g = 'tint2'" ];
frame-opacity = 0.92;
inactive-opacity = 0.97;
EOF
cat > $S/picom/picom-vidro.conf <<'EOF'
backend = "glx";
vsync = true;
shadow = true;
shadow-radius = 14;
shadow-opacity = 0.30;
corner-radius = 10;
frame-opacity = 0.80;
blur-method = "dual_kawase";
blur-strength = 3;
blur-background-exclude = [ "window_type = 'dock'" ];
fading = true;
fade-delta = 6;
EOF

cat > $S/tint2/tint2rc <<'EOF'
#---- Gradientes (ids na ordem) ----
gradient = vertical
start_color = #c4f1ff 96
end_color = #2a9edb 96
gradient = vertical
start_color = #ffffff 75
end_color = #7fd3f7 55
gradient = vertical
start_color = #ffffff 95
end_color = #b9e8ff 90
gradient = vertical
start_color = #c2f7a6 100
end_color = #2faa3e 100
gradient = vertical
start_color = #000000 25
end_color = #000000 10

#---- Fundos (ids na ordem) ----
rounded = 0
border_width = 1
border_sides = T
background_color = #3aaee6 90
border_color = #ffffff 85
gradient_id = 1

rounded = 7
border_width = 1
border_sides = TBLR
background_color = #ffffff 30
border_color = #ffffff 70
gradient_id = 2

rounded = 7
border_width = 1
border_sides = TBLR
background_color = #ffffff 80
border_color = #ffffff 100
gradient_id = 3

rounded = 14
border_width = 1
border_sides = TBLR
background_color = #3cb04a 100
border_color = #e8ffe0 100
gradient_id = 4

rounded = 8
border_width = 1
border_sides = TBLR
background_color = #000000 20
border_color = #ffffff 40
gradient_id = 5

#---- Painel ----
panel_items = ETSEC
panel_monitor = all
panel_position = bottom center horizontal
panel_size = 100% 38
panel_margin = 0 0
panel_padding = 5 3 5
panel_background_id = 1
panel_dock = 0
wm_menu = 1
panel_layer = top
autohide = 0

#---- Barra de tarefas ----
taskbar_mode = single_desktop
taskbar_padding = 6 0 4
taskbar_background_id = 0
task_text = 1
task_icon = 1
task_centered = 0
task_maximum_size = 190 30
task_padding = 8 3 5
task_font = Open Sans 9
task_font_color = #ffffff 100
task_active_font_color = #05324d 100
task_background_id = 2
task_active_background_id = 3
task_iconified_background_id = 2
mouse_left = toggle_iconify
mouse_middle = none
mouse_right = close

#---- Bandeja ----
systray_padding = 6 2 4
systray_background_id = 0
systray_sort = ascending
systray_icon_size = 20

#---- Botao Iniciar (executor 1) ----
execp = new
execp_command = echo "  Iniciar  "
execp_interval = 0
execp_has_icon = 0
execp_font = Open Sans Bold 10
execp_font_color = #ffffff 100
execp_padding = 12 2
execp_background_id = 4
execp_centered = 1
execp_lclick_command = xdotool key ctrl+Escape
execp_tooltip = Menu do AeroOS

#---- Monitor de memoria (executor 2) ----
execp = new
execp_command = aero-ram
execp_interval = 3
execp_has_icon = 0
execp_font = Open Sans 9
execp_font_color = #ffffff 100
execp_padding = 10 2
execp_background_id = 5
execp_centered = 1
execp_lclick_command = aero-mem
execp_tooltip = Clique para abrir a Central de Memória

#---- Relogio ----
time1_format = %H:%M
time2_format = %d/%m/%Y
time1_font = Open Sans Bold 10
time2_font = Open Sans 8
clock_font_color = #ffffff 100
clock_padding = 10 0
clock_background_id = 0
EOF

cat > $S/gtk-3.0/settings.ini <<'EOF'
[Settings]
gtk-theme-name=Adwaita
gtk-icon-theme-name=Adwaita
gtk-font-name=Open Sans 10
gtk-cursor-theme-name=Adwaita
gtk-enable-animations=false
gtk-application-prefer-dark-theme=false
EOF
cat > /etc/skel/.gtkrc-2.0 <<'EOF'
gtk-theme-name="Adwaita"
gtk-icon-theme-name="Adwaita"
gtk-font-name="Open Sans 10"
EOF

cat > $S/gtk-3.0/gtk.css <<'EOF'
/* AeroOS - camada Frutiger Aero sobre o Adwaita */
window, .background {
  background-image: linear-gradient(to bottom, #f6fcff 0%, #d4edfa 100%);
  color: #0b3b57;
}
button, .button {
  background-image: linear-gradient(to bottom, #ffffff 0%, #dff4fd 48%, #a9dcf5 52%, #d7f3ff 100%);
  border: 1px solid #4f9fc9;
  border-radius: 7px;
  color: #0b3b57;
  text-shadow: 0 1px rgba(255,255,255,.9);
  box-shadow: inset 0 1px rgba(255,255,255,.95), 0 1px 2px rgba(0,60,100,.3);
}
button:hover {
  background-image: linear-gradient(to bottom, #ffffff 0%, #eafaff 48%, #bff0ff 52%, #e6fbff 100%);
  border-color: #2a86b8;
}
button:active, button:checked {
  background-image: linear-gradient(to bottom, #8fd3f2 0%, #6cc3ee 50%, #8ad6f6 100%);
  box-shadow: inset 0 2px 4px rgba(0,60,100,.35);
}
button.suggested-action, button.default {
  background-image: linear-gradient(to bottom, #d2f9bd 0%, #8fe06e 48%, #3fb44a 52%, #7fe08a 100%);
  border-color: #2b8a36; color: #06330f;
}
entry, spinbutton, textview text, .view, treeview.view {
  background-color: #ffffff; background-image: none; color: #0b3b57;
  border: 1px solid #78b8d8; border-radius: 6px;
  box-shadow: inset 0 1px 3px rgba(0,80,120,.2);
}
entry:focus { border-color: #1f8fd0; box-shadow: 0 0 4px #5cc7ff, inset 0 1px 3px rgba(0,80,120,.2); }
treeview.view:selected, .view:selected, selection, menuitem:hover, row:selected {
  background-image: linear-gradient(to bottom, #8fdcff, #2a9edb); color: #ffffff;
}
headerbar, .titlebar, toolbar, .toolbar, menubar, .menubar {
  background-image: linear-gradient(to bottom, #eaf8ff 0%, #bfe6f8 100%);
  border-bottom: 1px solid #7fb9d6; color: #0b3b57;
}
menu, .menu, popover, .popup {
  background-image: linear-gradient(to bottom, #f9fdff, #dcf0fa);
  border: 1px solid #5aa7cf; border-radius: 6px; color: #0b3b57;
}
scrollbar slider {
  background-image: linear-gradient(to right, #eafaff, #8fd3f2);
  border: 1px solid #4f9fc9; border-radius: 10px; min-width: 9px; min-height: 9px;
}
scrollbar trough { background-color: rgba(120,180,210,.18); }
progressbar progress, scale highlight {
  background-image: linear-gradient(to bottom, #b8f59c, #3fb44a); border-radius: 6px;
}
tooltip, tooltip.background {
  background-image: linear-gradient(to bottom, #ffffff, #cdeefc); color: #0b3b57;
  border: 1px solid #4f9fc9; border-radius: 6px;
}
notebook > header { background-color: #cfeaf8; }
notebook > header > tabs > tab:checked { background-image: linear-gradient(to bottom, #ffffff, #bfe6f8); }
EOF

cat > $S/lxterminal/lxterminal.conf <<'EOF'
[general]
fontname=Monospace 10
scrollback=1000
bgcolor=rgb(6,36,56)
fgcolor=rgb(214,244,255)
bgalpha=52000
cursorblinks=false
audiblebell=false
tabpos=top
EOF

# Firefox leve
mkdir -p /etc/firefox-esr
cat > /etc/firefox-esr/aeroos.js <<'EOF'
pref("dom.ipc.processCount", 2);
pref("browser.cache.disk.enable", false);
pref("browser.cache.memory.capacity", 65536);
pref("browser.sessionhistory.max_total_viewers", 1);
pref("browser.tabs.unloadOnLowMemory", true);
pref("browser.startup.homepage", "about:blank");
pref("toolkit.cosmeticAnimations.enabled", false);
pref("general.smoothScroll", false);
EOF

# --------------------------------------------------------------------------
say "7/9  Aplicando ao usuario existente"
if [ -n "$U" ] && [ -d "/home/$U" ]; then
  mkdir -p "/home/$U/.config"
  cp -rT /etc/skel/.config "/home/$U/.config"
  cp -n /etc/skel/.gtkrc-2.0 "/home/$U/.gtkrc-2.0"
  chown -R "$U":"$U" "/home/$U/.config" "/home/$U/.gtkrc-2.0"
fi

# --------------------------------------------------------------------------
say "8/9  Rede: NetworkManager assume o controle"
if [ "$CHROOT" = 0 ]; then
  cat > /etc/network/interfaces <<'EOF'
auto lo
iface lo inet loopback
EOF
fi
echo "AeroOS" > /etc/issue.net 2>/dev/null || true
cat > /etc/os-release.aero <<'EOF'
PRETTY_NAME="AeroOS 1.0 (base Debian 12)"
EOF

say "9/9  Concluido!"
echo "Reinicie com:  reboot   -> o AeroOS inicia direto no desktop Frutiger Aero."
echo "Atalhos: Ctrl+Esc = menu | Super+E arquivos | Super+T terminal | Super+M memoria"
