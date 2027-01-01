#!/usr/bin/env bash

set -euo pipefail

readonly upstream_commit="8881bd4bea1f00efdfc27152e2ad44307de808df"
readonly upstream_archive="https://codeload.github.com/CachyOS/CachyOS-Live-ISO/tar.gz/${upstream_commit}"
readonly repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
readonly output_dir="${repo_root}/out"

if (( EUID != 0 )); then
    printf 'Run this script as root (for example, sudo %s).\n' "$0" >&2
    exit 1
fi

for command in curl tar awk; do
    if ! command -v "$command" >/dev/null 2>&1; then
        printf 'Required command not found: %s\n' "$command" >&2
        exit 1
    fi
done

work_dir="$(mktemp -d "${TMPDIR:-/tmp}/offline-cachy.XXXXXX")"
trap 'rm -rf -- "$work_dir"' EXIT

upstream_dir="${work_dir}/CachyOS-Live-ISO"
mkdir -p "$upstream_dir"
curl --fail --location --retry 3 --retry-connrefused \
    --output "${work_dir}/upstream.tar.gz" "$upstream_archive"
tar -xzf "${work_dir}/upstream.tar.gz" \
    --strip-components=1 -C "$upstream_dir"

packages_file="${upstream_dir}/archiso/packages_desktop.x86_64"
if [[ ! -f "$packages_file" ]]; then
    printf 'Upstream desktop package list is missing: %s\n' "$packages_file" >&2
    exit 1
fi

cat "${repo_root}/packages-gaming.x86_64" >> "$packages_file"
awk 'NF && $1 !~ /^#/ && !seen[$1]++' "$packages_file" \
    > "${packages_file}.deduplicated"
mv "${packages_file}.deduplicated" "$packages_file"

cp -a "${repo_root}/overlay/airootfs/." \
    "${upstream_dir}/archiso/airootfs/"

(
    cd "$upstream_dir"
    ./buildiso.sh -p desktop -v
)

mapfile -t built_isos < <(find "${upstream_dir}/out" -maxdepth 1 -type f -name '*.iso' -print)
if (( ${#built_isos[@]} == 0 )); then
    printf 'CachyOS ISO build completed without producing an ISO.\n' >&2
    exit 1
fi

mkdir -p "$output_dir"
cp -v "${built_isos[@]}" "$output_dir/"
