#!/usr/bin/env bash
# ==============================================================================
# ApexOS - Single-File ISO Builder (archiso + Docker)
# Genera: ISO Live/Install x86_64 (Kernel Zen, XFCE, Wine/Proton, Calamares)
# Requisiti Host: Docker installato, utente in gruppo 'docker', KVM abilitato.
# Uso: ./build.sh   (ci mette 40-90 min a seconda connessione/CPU)
# Output: ./out/ApexOS-YYYY.MM.DD-x86_64.iso
# ==============================================================================
set -euo pipefail

# --- CONFIGURAZIONE UTENTE (Modifica qui se serve) ---
ISO_LABEL="APEXOS_$(date +%Y%m)"
ISO_PUBLISHER="ApexOS <https://github.com/$GITHUB_REPOSITORY>"
ISO_APPLICATION="ApexOS Live/Install"
INSTALL_DIR="arch"
ARCH="x86_64"
WORK_DIR="$(pwd)/work"
OUT_DIR="$(pwd)/out"
PROFILE_DIR="$(pwd)/apexos-profile" # Directory temporanea profilo generata dallo script
# -----------------------------------------------------

echo "🧹 Pulizia build precedenti..."
sudo rm -rf "$WORK_DIR" "$PROFILE_DIR" "$OUT_DIR"
mkdir -p "$WORK_DIR" "$PROFILE_DIR/airootfs" "$OUT_DIR"

echo "📝 Generazione profilo archiso dinamico in $PROFILE_DIR..."

# ================================================================
# 1. profiledef.sh
# ================================================================
cat > "$PROFILE_DIR/profiledef.sh" <<'PROFILEDEF_EOF'
#!/usr/bin/env bash
iso_name="apexos"
iso_label="${ISO_LABEL}"
iso_publisher="${ISO_PUBLISHER}"
iso_application="${ISO_APPLICATION}"
iso_version="$(date +%Y.%m.%d)"
install_dir="${INSTALL_DIR}"
buildmodes=('iso')
bootmodes=('bios.syslinux.mbr' 'bios.syslinux.eltorito' 'uefi-ia32.grub.esp' 'uefi-x64.grub.esp' 'uefi-ia32.grub.eltorito' 'uefi-x64.grub.eltorito')
arch="${ARCH}"
pacman_conf="pacman.conf"
airootfs_image_type="erofs"
airootfs_image_tool_options=('-zlz4hc,12' '-E' 'ztailpacking')
bootstrap_packages=("base" "linux-zen" "linux-firmware" "grub" "efibootmgr" "networkmanager" "archiso")
file_permissions=(
  ["/etc/shadow"]="0:0:400"
  ["/etc/gshadow"]="0:0:400"
  ["/etc/sudoers.d/10-installer"]="0:0:440"
  ["/root/.automated_script.sh"]="0:0:755"
  ["/usr/bin/start-apex"]="0:0:755"
)
PROFILEDEF_EOF

# ================================================================
# 2. pacman.conf (Multilib + Chaotic-AUR per binari Wine/Gaming pronti)
# ================================================================
mkdir -p "$PROFILE_DIR/airootfs/etc"
cat > "$PROFILE_DIR/airootfs/etc/pacman.conf" <<'PACMAN_EOF'
[options]
HoldPkg     = pacman glibc
Architecture = auto
Color
ParallelDownloads = 10
ILoveCandy
CheckSpace
SigLevel    = Required DatabaseOptional
LocalFileSigLevel = Optional

[core]
Include = /etc/pacman.d/mirrorlist

[extra]
Include = /etc/pacman.d/mirrorlist

[multilib]
Include = /etc/pacman.d/mirrorlist

[chaotic-aur]
Include = /etc/pacman.d/chaotic-mirrorlist
PACMAN_EOF

# ================================================================
# 3. packages.x86_64 (IL CUORE: Kernel, XFCE, Wine, Steam, Calamares, App Base)
# ================================================================
cat > "$PROFILE_DIR/packages.x86_64" <<'PACKAGES_EOF'
# BASE & KERNEL
linux-zen linux-zen-headers linux-firmware base base-devel mkinitcpio archiso
grub efibootmgr os-prober mtools dosfstools e2fsprogs btrfs-progs f2fs-tools ntfs-3g exfatprogs
intel-ucode amd-ucode
networkmanager network-manager-applet nm-connection-editor wireless_tools wpa_supplicant iwd

# GRAPHICS & DRIVERS (Mesa + Vulkan + Nvidia DKMS)
mesa vulkan-radeon lib32-vulkan-radeon vulkan-intel lib32-vulkan-intel
nvidia-dkms nvidia-utils lib32-nvidia-utils nvidia-settings
xf86-video-amdgpu xf86-video-intel xf86-video-vesa xf86-video-fbdev

# AUDIO (Pipewire)
pipewire wireplumber lib32-pipewire gst-plugin-pipewire libpulse pavucontrol alsa-utils

# DESKTOP: XFCE4 (Leggero, Veloce, GTK3)
xfce4 xfce4-goodies xfce4-terminal lightdm lightdm-gtk-greeter lightdm-gtk-greeter-settings
gtk3 gtk4 adwaita-icon-theme adw-gtk-theme papirus-icon-theme noto-fonts noto-fonts-emoji ttf-firacode-nerd

# APP BASE ESSENZIALI
firefox thunderbird keepassxc vlc mpv gimp inkscape libreoffice-fresh
thunar thunar-archive-plugin thunar-media-tags-plugin thunar-volman file-roller
mousepad galculator catfish ristretto xfce4-screenshooter xfce4-taskmanager
htop btop fastfetch neofetch unzip p7zip unrar tar rsync wget curl git

# WINDOWS APPS / GAMING (Wine, Proton, Steam, Lutris, Bottles, Heroic)
wine winetricks wine-mono wine-gecko lib32-gnutls lib32-libldap lib32-libgpg-error lib32-sqlite lib32-libpulse
steam lutris bottles heroic-games-launcher gamescope mangohud goverlay
lib32-mesa lib32-vulkan-icd-loader lib32-vulkan-radeon lib32-vulkan-intel lib32-nvidia-utils
lib32-gtk3 lib32-gtk4 lib32-libva lib32-vkd3d

# INSTALLER GRAFICO (Pulsante "Installa su Disco")
calamares calamares-config-mainline

# UTILITY & VIRT
usbutils pciutils lsb-release dmidecode smartmontools hdparm nvme-cli
fwupd fwupdmgr timeshift grub-btrfs snapper reflector
qemu-guest-agent spice-vdagent virtiofsd

# DEV / TERMINAL MODERN
zsh zsh-completions fzf bat eza fd ripgrep lazygit docker docker-compose
PACKAGES_EOF

# ================================================================
# 4. OVERLAY FILESYSTEM (airootfs) - Configs, Autologin, Calamares, Desktop Entry
# ================================================================
echo "📂 Creazione overlay airootfs (configs, autologin, installer entry)..."

# --- Sudoers: liveuser NOPASSWD (serve per Calamares pkexec) ---
mkdir -p "$PROFILE_DIR/airootfs/etc/sudoers.d"
cat > "$PROFILE_DIR/airootfs/etc/sudoers.d/10-installer" <<'SUDO_EOF'
liveuser ALL=(ALL) NOPASSWD: ALL
%wheel ALL=(ALL) NOPASSWD: ALL
SUDO_EOF

# --- Systemd: Autologin TTY1 + LightDM Autologin ---
mkdir -p "$PROFILE_DIR/airootfs/etc/systemd/system/getty@tty1.service.d"
cat > "$PROFILE_DIR/airootfs/etc/systemd/system/getty@tty1.service.d/override.conf" <<'GETTY_EOF'
[Service]
ExecStart=
ExecStart=-/usr/bin/agetty --autologin liveuser --noclear %I $TERM
Type=simple
GETTY_EOF

mkdir -p "$PROFILE_DIR/airootfs/etc/lightdm"
cat > "$PROFILE_DIR/airootfs/etc/lightdm/lightdm.conf" <<'LIGHTDM_EOF'
[Seat:*]
autologin-user=liveuser
autologin-user-timeout=0
session-wrapper=/etc/lightdm/Xsession
greeter-session=lightdm-gtk-greeter
user-session=xfce
[LightDM]
start-default-seat=true
LIGHTDM_EOF

# --- Calamares Config (Installer Settings) ---
mkdir -p "$PROFILE_DIR/airootfs/etc/calamares/modules"
cat > "$PROFILE_DIR/airootfs/etc/calamares/settings.conf" <<'CAL_SET_EOF'
---
installerName: "ApexOS Installer"
windowTitle: "Benvenuto in ApexOS"
windowIcon: "apexos-icon"
debugMode: false
quitOnExit: false
sequenceFile: "modules.conf"
branding: "apexos"
promptForRootPassword: false
skipInstallIfInstalled: true
CAL_SET_EOF

cat > "$PROFILE_DIR/airootfs/etc/calamares/modules.conf" <<'CAL_MOD_EOF'
---
sequence:
    - show: [welcome, locale, keyboard, partition, users, summary]
    - exec: [mountpartitions, install, unpackfs, machineid, fstab, localecfg, keyboardcfg, networkcfg, usersetup, displaymanager, bootloader, postcfg]
    - show: [finished]
CAL_MOD_EOF

cat > "$PROFILE_DIR/airootfs/etc/calamares/modules/partition.conf" <<'CAL_PART_EOF'
---
mode: "install"
partitions:
  - mountPoint: "/"
    fsType: "btrfs"
    size: "100%"
    flags: []
    options: "compress=zstd:3,noatime,space_cache=v2"
    subvolumes:
      - name: "@"
        mountPoint: "/"
      - name: "@home"
        mountPoint: "/home"
      - name: "@snapshots"
        mountPoint: "/.snapshots"
      - name: "@log"
        mountPoint: "/var/log"
      - name: "@cache"
        mountPoint: "/var/cache"
  - mountPoint: "/boot/efi"
    fsType: "fat32"
    size: "1024MiB"
    flags: [ "boot", "esp" ]
CAL_PART_EOF

cat > "$PROFILE_DIR/airootfs/etc/calamares/modules/bootloader.conf" <<'CAL_BOOT_EOF'
---
grubInstall: "grub-install --target=x86_64-efi --efi-directory=/boot/efi --bootloader-id=ApexOS --recheck"
grubInstallLegacy: "grub-install --target=i386-pc --recheck"
grubCfg: "grub-mkconfig -o /boot/grub/grub.cfg"
osProber: true
CAL_BOOT_EOF

cat > "$PROFILE_DIR/airootfs/etc/calamares/modules/users.conf" <<'CAL_USER_EOF'
---
defaultGroups: [ "wheel", "network", "video", "audio", "optical", "storage", "docker", "libvirt", "kvm" ]
autologinGroup: "autologin"
doAutologin: false
sudoersGroup: "wheel"
sudoersFile: "/etc/sudoers.d/10-installer"
CAL_USER_EOF

cat > "$PROFILE_DIR/airootfs/etc/calamares/modules/displaymanager.conf" <<'CAL_DM_EOF'
---
displaymanager: lightdm
displaymanagerConf: "/etc/lightdm/lightdm.conf"
autologinUser: ""
autologinSession: xfce
CAL_DM_EOF

# --- Desktop Entry: Pulsante "Installa ApexOS" su Desktop Live ---
mkdir -p "$PROFILE_DIR/airootfs/etc/skel/.config/autostart"
cat > "$PROFILE_DIR/airootfs/etc/skel/.config/autostart/calamares.desktop" <<'DESKTOP_EOF'
[Desktop Entry]
Type=Application
Name=Installa ApexOS su Disco
GenericName=OS Installer
Comment=Installa ApexOS permanentemente sul disco rigido
Exec=pkexec calamares
Icon=system-software-install
Terminal=false
Categories=System;Settings;
StartupNotify=true
OnlyShowIn=XFCE;
DESKTOP_EOF

# --- Script helper start-apex (opzionale, per terminale) ---
mkdir -p "$PROFILE_DIR/airootfs/usr/bin"
cat > "$PROFILE_DIR/airootfs/usr/bin/start-apex" <<'START_EOF'
#!/bin/bash
echo "ApexOS Live Environment"
echo "Desktop: XFCE4 | Kernel: $(uname -r)"
echo "Windows Apps: wine / bottles / lutris / steam"
echo "Installer: Clicca icona 'Installa ApexOS su Disco' o esegui 'pkexec calamares'"
exec bash
START_EOF
chmod +x "$PROFILE_DIR/airootfs/usr/bin/start-apex"

# --- Mkinitcpio Hooks (assicura btrfs, encrypt, plymouth se serve) ---
mkdir -p "$PROFILE_DIR/airootfs/etc"
cat > "$PROFILE_DIR/airootfs/etc/mkinitcpio.conf" <<'MKINIT_EOF'
MODULES=(btrfs crc32c libcrc32c)
BINARIES=()
FILES=()
HOOKS=(base udev autodetect microcode modconf kms keyboard keymap consolefont block encrypt btrfs filesystems fsck)
COMPRESSION="zstd"
COMPRESSION_OPTIONS=(-T0 -19)
MKINIT_EOF

# ================================================================
# 5. ESECUZIONE BUILD TRAMITE DOCKER (archiso richiede root/privileged per loop/mount/grub)
# ================================================================
echo "🐳 Avvio build in container Docker privileged (archlinux:base-devel)..."
echo "⏳ Questo richiede 40-90 minuti. Scarica ~3-4GB pacchetti."

docker run --rm --privileged \
  -v "$PROFILE_DIR:/profile:ro" \
  -v "$OUT_DIR:/out" \
  -v "/var/cache/pacman/pkg:/var/cache/pacman/pkg" \
  -e ISO_LABEL="$ISO_LABEL" \
  -e ISO_PUBLISHER="$ISO_PUBLISHER" \
  archlinux:base-devel \
  bash -c "
    set -euo pipefail
    echo '📦 Installazione archiso, git, reflector...'
    pacman -Sy --noconfirm archiso git reflector > /dev/null
    
    echo '🌍 Configurazione mirror veloci (IT, DE, FR)...'
    reflector -c Italy -c Germany -c France -a 6 --protocol https --sort rate --save /etc/pacman.d/mirrorlist
    
    # Setup Chaotic-AUR keyring (necessario per repo chaotic-aur in pacman.conf)
    echo '🔑 Setup Chaotic-AUR keyring...'
    pacman-key --recv-key 3056513887B78AEB --keyserver keyserver.ubuntu.com
    pacman-key --lsign-key 3056513887B78AEB
    pacman -U --noconfirm 'https://cdn-mirror.chaotic.cx/chaotic-aur/chaotic-keyring.pkg.tar.zst' 'https://cdn-mirror.chaotic.cx/chaotic-aur/chaotic-mirrorlist.pkg.tar.zst'
    
    echo '🏗️ AVVIO MKARCHISO (compilazione nvidia-dkms, kernel, pacchetti)...'
    mkarchiso -v -w /tmp/build -o /out /profile
  "

# ================================================================
# 6. POST-PROCESSING: Rinomina ISO finale
# ================================================================
FINAL_ISO_NAME="ApexOS-$(date +%Y.%m.%d)-x86_64.iso"
# mkarchiso crea nome tipo apexos-2024.05.20-x86_64.iso
GENERATED_ISO=$(find "$OUT_DIR" -name '*.iso' -type f | head -n 1)

if [[ -f "$GENERATED_ISO" ]]; then
    mv "$GENERATED_ISO" "$OUT_DIR/$FINAL_ISO_NAME"
    echo ""
    echo "✅✅✅ BUILD COMPLETATA CON SUCCESSO! ✅✅✅"
    echo "📀 ISO PRONTA: $OUT_DIR/$FINAL_ISO_NAME"
    echo "📏 Dimensione: $(du -h "$OUT_DIR/$FINAL_ISO_NAME" | cut -f1)"
    echo ""
    echo "🚀 PER PROVARLA SUBITO (QEMU/KVM - Linux Host):"
    echo "   qemu-system-x86_64 -enable-kvm -m 4G -cpu host -smp 4 \\"
    echo "     -drive file=$OUT_DIR/$FINAL_ISO_NAME,media=cdrom,readonly=on \\"
    echo "     -device virtio-vga-gl -display sdl,gl=on"
    echo ""
    echo "💾 PER INSTALLARE SU HARDWARE REALE:"
    echo "   sudo dd if=$OUT_DIR/$FINAL_ISO_NAME of=/dev/sdX status=progress && sync"
    echo "   (Poi boot da USB -> Desktop -> Doppio click 'Installa ApexOS su Disco')"
else
    echo "❌ ERRORE: ISO non trovata in $OUT_DIR. Controlla log Docker sopra."
    exit 1
fi
