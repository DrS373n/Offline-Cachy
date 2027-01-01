#!/usr/bin/env bash
set -euo pipefail
umask 022

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
UPSTREAM=8881bd4bea1f00efdfc27152e2ad44307de808df
KEY=F3B607488DB35A47
FINGERPRINT=882DCFE48E2051D48E2562ABF3B607488DB35A47
VERSION=${VERSION:-$(date -u +%Y%m%d)}
WORK=${WORK:-$ROOT/.build}
OUT=${OUT:-$ROOT/out}
[[ $VERSION =~ ^[0-9]{8}$ ]] || { echo "VERSION must be YYYYMMDD" >&2; exit 1; }
[[ $EUID == 0 ]] || { echo "Run as root (or with sudo)." >&2; exit 1; }
for tool in git curl pacman pacman-key repo-add mkarchiso sha256sum setfacl; do
    command -v "$tool" >/dev/null || { echo "Missing $tool; see README build prerequisites." >&2; exit 1; }
done
mkdir -p "$WORK" "$OUT"
WORK=$(realpath "$WORK"); OUT=$(realpath "$OUT")
setfacl -R -b -k "$WORK"
PROFILE=$WORK/profile/archiso
REPO=$WORK/repo
CACHE=$WORK/cache

if [[ ! -d $WORK/upstream/.git ]]; then
    git clone -q https://github.com/CachyOS/CachyOS-Live-ISO.git "$WORK/upstream"
fi
git -C "$WORK/upstream" fetch -q origin "$UPSTREAM"
mkdir -p "$WORK/profile" "$CACHE"
git -C "$WORK/upstream" archive "$UPSTREAM" | tar -x -C "$WORK/profile"

if [[ ! -d /etc/pacman.d/gnupg/private-keys-v1.d ]] || ! find /etc/pacman.d/gnupg/private-keys-v1.d -name '*.key' -print -quit | grep -q .; then
    pacman-key --init
fi
pacman-key --populate archlinux
if ! pacman-key --list-keys "$KEY" >/dev/null 2>&1; then
    pacman-key --recv-keys "$KEY" --keyserver keyserver.ubuntu.com
fi
pacman-key --finger "$KEY" | tr -d '[:space:]' | grep -q "$FINGERPRINT"
pacman-key --lsign-key "$KEY"

cat > "$WORK/download.conf" <<EOF
[options]
Architecture = x86_64
ParallelDownloads = 5
DisableDownloadTimeout
SigLevel = Required DatabaseOptional
LocalFileSigLevel = Required
RemoteFileSigLevel = Required
[cachyos]
Server = https://mirror.cachyos.org/repo/\$arch/\$repo
[core]
Include = /etc/pacman.d/mirrorlist
[extra]
Include = /etc/pacman.d/mirrorlist
[multilib]
Include = /etc/pacman.d/mirrorlist
EOF
cat "$PROFILE/packages_desktop.x86_64" "$PROFILE/bootstrap_packages.x86_64" \
    "$ROOT/packages/target.txt" "$ROOT/packages/nvidia.txt" "$ROOT/packages/live.txt" |
    sed -e 's/#.*//' -e '/^[[:space:]]*$/d' | LC_ALL=C sort -u > "$WORK/all-packages.txt"
mkdir -p "$REPO" "$WORK/download-db" "$WORK/download-root"
mapfile -t packages < "$WORK/all-packages.txt"
pacman --config "$WORK/download.conf" --root "$WORK/download-root" --dbpath "$WORK/download-db" \
    --cachedir "$CACHE" -Syw --noconfirm -- "${packages[@]}"
pacman --config "$WORK/download.conf" --root "$WORK/download-root" --dbpath "$WORK/download-db" \
    --cachedir "$CACHE" -Sp --print-format '%l' --noconfirm -- "${packages[@]}" > "$WORK/urls.txt"

python3 "$ROOT/tools/repo.py" snapshot "$CACHE" "$REPO" "$WORK/urls.txt" "$WORK/manifest.txt"
rm -f "$REPO/offline.db" "$REPO/offline.db.tar.gz" "$REPO/offline.files" "$REPO/offline.files.tar.gz"
repo-add "$REPO/offline.db.tar.gz" "${REPO}"/*.pkg.tar.*
(cd "$REPO" && sha256sum -- *.pkg.tar.* > SHA256SUMS)
cp "$WORK/manifest.txt" "$REPO/manifest.txt"
cat > "$WORK/offline.conf" <<EOF
[options]
Architecture = x86_64
SigLevel = Never
[offline]
Server = file://$REPO
EOF
mkdir -p "$WORK/verify-db" "$WORK/verify-root"
mapfile -t target < <(grep -vE '^(#|$)' "$ROOT/packages/target.txt")
mapfile -t nvidia < <(grep -vE '^(#|$)' "$ROOT/packages/nvidia.txt")
pacman --config "$WORK/offline.conf" --root "$WORK/verify-root" --dbpath "$WORK/verify-db" \
    -Sy --noconfirm
pacman --config "$WORK/offline.conf" --root "$WORK/verify-root" --dbpath "$WORK/verify-db" \
    -Sp --print-format '%n' --noconfirm -- "${target[@]}" "${nvidia[@]}" > "$WORK/offline-target.txt"
python3 "$ROOT/tools/repo.py" verify "$WORK/offline-target.txt" "${target[@]}" "${nvidia[@]}"
pacman --config "$WORK/offline.conf" --root "$WORK/verify-root" --dbpath "$WORK/verify-db" \
    -Sp --print-format '%n' --noconfirm -- "${target[@]}" > "$WORK/offline-no-nvidia.txt"
python3 "$ROOT/tools/repo.py" verify "$WORK/offline-no-nvidia.txt" "${target[@]}"

cp -a "$ROOT/overlay/." "$PROFILE/airootfs/"
setfacl -R -b -k "$PROFILE/airootfs"
find "$PROFILE/airootfs" -type d -name __pycache__ -prune -exec rm -r {} +
chmod 755 "$PROFILE/airootfs/root/customize_airootfs.sh"
sed -i "/^\[options\]/a CacheDir = $CACHE" "$PROFILE/pacman.conf"
mkdir -p "$PROFILE/airootfs/offline/repo"
find "$PROFILE/airootfs/offline/repo" -maxdepth 1 -type f -name '*.pkg.tar.*' -delete
cp -a "$REPO/." "$PROFILE/airootfs/offline/repo/"
cp "$ROOT/packages/target.txt" "$PROFILE/airootfs/offline/target.txt"
cp "$ROOT/packages/nvidia.txt" "$PROFILE/airootfs/offline/nvidia.txt"
cat "$PROFILE/packages_desktop.x86_64" "$ROOT/packages/live.txt" |
    sed -e 's/#.*//' -e '/^[[:space:]]*$/d' | LC_ALL=C sort -u > "$PROFILE/packages.x86_64"
ln -sfn /dev/null "$PROFILE/airootfs/etc/systemd/system/cachyos-rate-mirrors.timer"
ln -sfn /dev/null "$PROFILE/airootfs/etc/systemd/system/archlinux-keyring-wkd-sync.timer"
ln -sfn /usr/lib/systemd/system/plasmalogin.service "$PROFILE/airootfs/etc/systemd/system/display-manager.service"
curl -fsSL https://raw.githubusercontent.com/CachyOS/CachyOS-PKGBUILDS/master/cachyos-mirrorlist/cachyos-mirrorlist \
    -o "$PROFILE/airootfs/etc/pacman.d/cachyos-mirrorlist"
sed -i "s/CACHYOS_VERSION=\".*\"/CACHYOS_VERSION=\"offline-$VERSION\"/" "$PROFILE/grub/grub.cfg"
sed -i 's/copytoram=auto/copytoram=n/g' "$PROFILE/grub/grub.cfg" "$PROFILE/syslinux/"*.cfg
sed -i "s/iso_name=.*/iso_name=\"offline-cachyos\"/;s/iso_label=.*/iso_label=\"OFFLINE_CACHY\"/;s/iso_version=.*/iso_version=\"$VERSION\"/;s/iso_publisher=.*/iso_publisher=\"Offline-Cachy (unofficial)\"/;s/airootfs_image_tool_options=.*/airootfs_image_tool_options=('-comp' 'zstd' '-Xcompression-level' '6' '-b' '1M')/" "$PROFILE/profiledef.sh"
cat >> "$PROFILE/profiledef.sh" <<'EOF'
file_permissions["/usr/local/bin/offline-cachy-install"]="0:0:755"
file_permissions["/usr/local/bin/offline-cachy-launch"]="0:0:755"
EOF
printf '%s\n' "$VERSION" > "$PROFILE/airootfs/etc/version-tag"
printf '%s\n' 'offline-desktop' > "$PROFILE/airootfs/etc/edition-tag"
printf '%s\n' 'ZPOOL_VDEV_NAME_PATH=1' > "$PROFILE/airootfs/etc/environment"

mkdir -p "$WORK/archiso"
if [[ -e $WORK/archiso/iso/arch/x86_64/airootfs.sfs ]]; then
    echo "Use a fresh WORK directory to rebuild an existing image (e.g. WORK=/tmp/offline-cachy-build)." >&2
    exit 1
fi
mkarchiso -v -w "$WORK/archiso" -o "$OUT" "$PROFILE"
ISO="$OUT/offline-cachyos-$VERSION-x86_64.iso"
[[ -s $ISO ]] || { echo "ISO not found: $ISO" >&2; exit 1; }
cp "$WORK/manifest.txt" "$OUT/offline-cachyos-$VERSION-packages.txt"
(cd "$OUT" && sha256sum "${ISO##*/}" > "${ISO##*/}.sha256")
chmod 644 "$ISO" "$OUT/offline-cachyos-$VERSION-packages.txt" "$ISO.sha256"
