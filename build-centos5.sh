#!/usr/bin/env bash
set -euo pipefail

version=${GO_VERSION:?GO_VERSION must select one Go release}
bootstrap=${GOROOT_BOOTSTRAP:?GOROOT_BOOTSTRAP must point to the bootstrap Go toolchain}
source_dir=/tmp/go-src
patch_dir=/tmp/go-patches
rpm_dir=/tmp/centos5-build-rpms
source_archive="$source_dir/go${version}.src.tar.gz"
source_checksums=/tmp/go-source-checksums.sha256
rpm_checksums=/tmp/centos5-build-rpms.sha256
target_root=/usr/local/go

# Install only CentOS 5.11 build RPMs whose hashes and CentOS signatures are checked.
while read -r expected repo_path; do
    filename=${repo_path##*/}
    printf '%s  %s\n' "$expected" "$rpm_dir/$filename" | sha256sum -c -
done < "$rpm_checksums"
rpm --import /etc/pki/rpm-gpg/RPM-GPG-KEY-CentOS-5
rpm -K "$rpm_dir"/*.rpm
rpm -Uvh "$rpm_dir"/*.rpm

# Confirm the official Go source archive before applying this release's compatibility patch.
source_hash=$(awk -v archive="go${version}.src.tar.gz" '$2 == archive { print $1 }' "$source_checksums")
if [[ -z "$source_hash" ]]; then
    echo "Go $version source checksum is missing" >&2
    exit 1
fi
printf '%s  %s\n' "$source_hash" "$source_archive" | sha256sum -c -

rm -rf "$target_root"
mkdir -p "$target_root"
tar -xzf "$source_archive" --strip-components=1 -C "$target_root"
patch -p1 -d "$target_root" < "$patch_dir/go${version%.*}-fix.diff"

# Build the selected release with the verified bootstrap toolchain.
(
    cd "$target_root/src"
    env GOROOT="$target_root" \
        GOROOT_BOOTSTRAP="$bootstrap" \
        PATH="$bootstrap/bin:$PATH" \
        ./make.bash
)

"$target_root/bin/go" version
