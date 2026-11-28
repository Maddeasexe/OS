#!/usr/bin/env bash
set -euo pipefail

echo "🧹 Pulizia..."
rm -rf work apexos-profile out
mkdir -p apexos-profile/airootfs out

ISO_LABEL="APEXOS_$(date +%Y%m)"
ISO_PUBLISHER="ApexOS <https://github.com/${GITHUB_REPOSITORY:-user/repo}>"

# profiledef.sh
cat > apexos-profile/profiledef.sh <<'EOF'
#!/usr/bin/env bash
iso_name="apexos"
iso_label="${ISO_LABEL}"
iso_publisher="${ISO_PUBLISHER}"
iso_application="ApexOS Live/Install"
iso_version="$(date +%Y.%m.%d)"
install_dir="arch"
buildmodes=('iso')
bootmodes=('bios.syslinux.mbr' 'bios.syslinux.eltorito' 'uefi-x64.grub.esp' 'uefi-x64.grub.eltorito')
arch="x86_64"
pacman_conf="pacman.conf"
airootfs_image_type="erofs"
airootfs_image_tool_options=('-zlz4hc,12' '-E' 'ztailpacking')
bootstrap_packages=("base" "linux-zen" "linux-firmware" "grub" "efibootmgr" "networkmanager")
file_permissions=(
  ["/etc/shadow"]="0:0:400"
  ["/etc/gshadow"]="0:0:400"
)
EOF

# pacman.conf
cat > apexos-profile/airootfs/etc/pacman.conf <<'EOF'
[options]
HoldPkg     = pacman glibc
Architecture = auto
Color
ParallelDownloads = 10
SigLevel    = Required DatabaseOptional

[core]
Include = /etc/pacman.d/mirrorlist

[extra]
Include = /etc/pacman.d/mirrorlist

[multilib]
Include = /etc/pacman.d/mirrorlist
EOF

# pacchetti
cat > apexos-profile/packages.x86_64 <<'EOF'
linux-zen linux-zen-headers linux-firmware base base-devel mkinitcpio archiso
grub efibootmgr os-prober mtools dosfstools e2fsprogs btrfs-progs ntfs-3g exfatprogs
intel-ucode amd-ucode
networkmanager network-manager-applet
mesa vulkan-radeon lib32-vulkan-radeon vulkan-intel lib32-vulkan-intel
nvidia-dkms nvidia-utils lib32-nvidia-utils
xf86-video-amdgpu xf86-video-intel xf86-video-vesa
pipewire wireplumber lib32-pipewire libpulse pavucontrol alsa-utils
xfce4 xfce4-goodies xfce4-terminal lightdm lightdm-gtk-greeter
gtk3 gtk4 adwaita-icon-theme papirus-icon-theme noto-fonts noto-fonts-emoji
firefox thunderbird keepassxc vlc mpv gimp libreoffice-fresh
thunar thunar-archive-plugin thunar-volman file-roller
mousepad galculator catfish ristretto xfce4-taskmanager
htop btop fastfetch unzip p7zip unrar tar rsync wget curl git
wine winetricks wine-mono wine-gecko lib32-gnutls lib32-libldap lib32-sqlite lib32-libpulse
steam lutris bottles heroic-games-launcher gamescope mangohud goverlay
lib32-mesa lib32-vulkan-icd-loader lib32-vulkan-radeon lib32-vulkan-intel lib32-nvidia-utils
lib32-gtk3 lib32-gtk4 lib32-libva lib32-vkd3d
calamares calamares-config-mainline
usbutils pciutils lsb-release dmidecode smartmontools fwupd fwupdmgr
timeshift grub-btrfs snapper reflector
qemu-guest-agent spice-vdagent virtiofsd
zsh zsh-completions fzf bat eza fd ripgrep lazygit docker docker-compose
EOF

# airootfs configs
mkdir -p apexos-profile/airootfs/etc/sudoers.d
cat > apexos-profile/airootfs/etc/sudoers.d/10-installer <<'EOF'
liveuser ALL=(ALL) NOPASSWD: ALL
%wheel ALL=(ALL) NOPASSWD: ALL
EOF

mkdir -p apexos-profile/airootfs/etc/systemd/system/getty@tty1.service.d
cat > apexos-profile/airootfs/etc/systemd/system/getty@tty1.service.d/override.conf <<'EOF'
[Service]
ExecStart=
ExecStart=-/usr/bin/agetty --autologin liveuser --noclear %I $TERM
Type=simple
EOF

mkdir -p apexos-profile/airootfs/etc/lightdm
cat > apexos-profile/airootfs/etc/lightdm/lightdm.conf <<'EOF'
[Seat:*]
autologin-user=liveuser
autologin-user-timeout=0
greeter-session=lightdm-gtk-greeter
user-session=xfce
EOF

mkdir -p apexos-profile/airootfs/etc/calamares/modules
cat > apexos-profile/airootfs/etc/calamares/settings.conf <<'EOF'
---
installerName: "ApexOS Installer"
windowTitle: "Benvenuto in ApexOS"
debugMode: false
quitOnExit: false
sequenceFile: "modules.conf"
branding: "apexos"
promptForRootPassword: false
skipInstallIfInstalled: true
EOF

cat > apexos-profile/airootfs/etc/calamares/modules.conf <<'EOF'
---
sequence:
    - show: [welcome, locale, keyboard, partition, users, summary]
    - exec: [mountpartitions, install, unpackfs, machineid, fstab, localecfg, keyboardcfg, networkcfg, usersetup, displaymanager, bootloader, postcfg]
    - show: [finished]
EOF

cat > apexos-profile/airootfs/etc/calamares/modules/partition.conf <<'EOF'
---
mode: "install"
partitions:
  - mountPoint: "/"
    fsType: "btrfs"
    size: "100%"
    options: "compress=zstd:3,noatime,space_cache=v2"
    subvolumes:
      - name: "@" mountPoint: "/"
      - name: "@home" mountPoint: "/home"
  - mountPoint: "/boot/efi"
    fsType: "fat32"
    size: "1024MiB"
    flags: [ "boot", "esp" ]
EOF

cat > apexos-profile/airootfs/etc/calamares/modules/bootloader.conf <<'EOF'
---
grubInstall: "grub-install --target=x86_64-efi --efi-directory=/boot/efi --bootloader-id=ApexOS --recheck"
grubInstallLegacy: "grub-install --target=i386-pc --recheck"
grubCfg: "grub-mkconfig -o /boot/grub/grub.cfg"
osProber: true
EOF

cat > apexos-profile/airootfs/etc/calamares/modules/users.conf <<'EOF'
---
defaultGroups: [ "wheel", "network", "video", "audio", "optical", "storage", "docker" ]
sudoersGroup: "wheel"
sudoersFile: "/etc/sudoers.d/10-installer"
EOF

mkdir -p apexos-profile/airootfs/etc/skel/.config/autostart
cat > apexos-profile/airootfs/etc/skel/.config/autostart/calamares.desktop <<'EOF'
[Desktop Entry]
Type=Application
Name=Installa ApexOS su Disco
Exec=pkexec calamares
Icon=system-software-install
Terminal=false
Categories=System;Settings;
OnlyShowIn=XFCE;
EOF

mkdir -p apexos-profile/airootfs/usr/bin
cat > apexos-profile/airootfs/usr/bin/start-apex <<'EOF'
#!/bin/bash
echo "ApexOS Live - Kernel: $(uname -r) - DE: XFCE4"
echo "Windows Apps: wine / bottles / lutris / steam"
echo "Installer: pkexec calamares"
exec bash
EOF
chmod +x apexos-profile/airootfs/usr/bin/start-apex

echo "🐳 Build in Docker (archlinux:base-devel)..."
docker run --rm --privileged \
  -v "$(pwd)/apexos-profile:/profile:ro" \
  -v "$(pwd)/out:/out" \
  -v /var/cache/pacman/pkg:/var/cache/pacman/pkg \
  -e ISO_LABEL="$ISO_LABEL" \
  -e ISO_PUBLISHER="$ISO_PUBLISHER" \
  archlinux:base-devel \
  bash -c "
    pacman -Sy --noconfirm archiso git reflector > /dev/null
    reflector -c Italy -c Germany -c France -a 6 --protocol https --sort rate --save /etc/pacman.d/mirrorlist
    pacman-key --recv-key 3056513887B78AEB --keyserver keyserver.ubuntu.com
    pacman-key --lsign-key 3056513887B78AEB
    pacman -U --noconfirm 'https://cdn-mirror.chaotic.cx/chaotic-aur/chaotic-keyring.pkg.tar.zst' 'https://cdn-mirror.chaotic.cx/chaotic-aur/chaotic-mirrorlist.pkg.tar.zst'
    mkarchiso -v -w /tmp/build -o /out /profile
  "

FINAL_ISO="ApexOS-$(date +%Y.%m.%d)-x86_64.iso"
GENERATED=$(find out -name '*.iso' -type f | head -n 1)
if [ -f "$GENERATED" ]; then
  mv "$GENERATED" "out/$FINAL_ISO"
  echo "✅ ISO pronta: out/$FINAL_ISO"
else
  echo "❌ ISO non trovata"
  exit 1
fi
