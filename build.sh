#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT_DIR"

versions=(1.17.13 1.18.10 1.19.13 1.20.14 1.21.13 1.22.12 1.23.12 1.24.13 1.25.14 1.26.12 1.27.5)
centos_vault=https://vault.centos.org
official=${versions[0]}
jobs=${BUILD_JOBS:-1}

# Each series uses the same bootstrap across patch releases.
declare -A bootstrap=(
    [1.17]=official [1.18]=official [1.19]=official [1.20]=official [1.21]=official
    [1.22]=1.20 [1.23]=1.20
    [1.24]=1.22 [1.25]=1.22
    [1.26]=1.24 [1.27]=1.24
)
declare -A release=() selected=()
for version in "${versions[@]}"; do
    release[${version%.*}]=$version
done

if (( $# > 1 )) || [[ ! $jobs =~ ^[1-9][0-9]*$ ]]; then
    echo "Usage: [BUILD_JOBS=N] ./build.sh [version]" >&2
    exit 2
fi
if (( $# == 1 )); then
    if [[ ! $1 =~ ^[0-9]+\.[0-9]+\.[0-9]+$ || ${release[${1%.*}]:-} != "$1" ]]; then
        echo "Unsupported Go version: $1. Choose from ${versions[*]}" >&2
        exit 2
    fi
    series=${1%.*}
    while [[ $series != official ]]; do
        selected[${release[$series]}]=1
        series=${bootstrap[$series]}
    done
else
    for version in "${versions[@]}"; do
        selected[$version]=1
    done
fi

download_verified() {
    local expected="$1"
    local url="$2"
    local destination="$3"
    local temporary="${destination}.part"

    mkdir -p "$(dirname "$destination")"
    if [[ -r "$destination" ]] && printf '%s  %s\n' "$expected" "$destination" | sha256sum -c - >/dev/null 2>&1; then
        return
    fi

    rm -f "$temporary"
    if command -v curl >/dev/null 2>&1; then
        curl -fL --retry 3 "$url" -o "$temporary"
    elif command -v wget >/dev/null 2>&1; then
        wget -O "$temporary" "$url"
    else
        echo "curl or wget is required to download build inputs" >&2
        exit 1
    fi

    printf '%s  %s\n' "$expected" "$temporary" | sha256sum -c -
    mv "$temporary" "$destination"
}

export_toolchain() (
    set -euo pipefail

    local image="$1"
    local version="$2"
    local archive="dist/go${version}.centos5.linux-amd64.tar.gz"
    local staging_dir
    local container_id=
    local temporary_archive

    staging_dir=$(mktemp -d)
    temporary_archive=$(mktemp "${archive}.part.XXXXXX")
    cleanup() {
        if [[ -n "$container_id" ]]; then
            docker rm "$container_id" >/dev/null 2>&1 || true
        fi
        rm -rf "$staging_dir"
        rm -f "$temporary_archive"
    }
    trap cleanup EXIT

    # Export the installed GOROOT as a standard go/ directory for direct extraction.
    container_id=$(docker create "$image")
    docker cp "$container_id:/usr/local/go" "$staging_dir/"
    tar --sort=name --mtime=@946684800 --owner=0 --group=0 --numeric-owner \
        -C "$staging_dir" -cf - go | gzip -n > "$temporary_archive"
    mv "$temporary_archive" "$archive"
    chmod 0644 "$archive"
    sha256sum "$archive"
)

# Fetch official Go binaries and sources using checksums published by go.dev.
while read -r checksum archive; do
    [[ -n "$checksum" ]] || continue
    download_verified "$checksum" "https://go.dev/dl/$archive" "downloads/$archive"
done < go-bootstrap-checksums.sha256
for version in "${versions[@]}"; do
    [[ ${selected[$version]:-} ]] || continue
    archive="go${version}.src.tar.gz"
    checksum=$(awk -v file="$archive" '$2 == file { print $1 }' go-source-checksums.sha256)
    if [[ -z $checksum ]]; then
        echo "Missing checksum for $archive" >&2
        exit 1
    fi
    download_verified "$checksum" "https://go.dev/dl/$archive" "downloads/$archive"
done

# Fetch the exact CentOS 5.11 build RPMs from the official Vault snapshot.
while read -r checksum repo_path; do
    [[ -n "$checksum" ]] || continue
    filename=${repo_path##*/}
    download_verified "$checksum" "$centos_vault/$repo_path" "downloads/centos5-rpms/$filename"
done < centos5-build-rpms.sha256

mkdir -p dist

# Only the official binary is needed to bootstrap Go 1.17 through 1.21.
official_image="localhost/go${official}:official"
docker build --platform=linux/amd64 -f "Dockerfile.go${official%.*}" \
    --target bootstrap --build-arg "GO_VERSION=$official" -t "$official_image" .

build_release() {
    local version=$1 parent=$2 image="centos5-go$1"
    local -a bootstrap_args=()
    if [[ $version != "$official" ]]; then
        bootstrap_args=(--build-arg "BOOTSTRAP_IMAGE=$parent")
    fi
    docker build --platform=linux/amd64 -f "Dockerfile.go${version%.*}" \
        --build-arg "GO_VERSION=$version" "${bootstrap_args[@]}" \
        -t "$image" -t "localhost/$image:bootstrap" .
    docker run --rm "$image" go version
    export_toolchain "$image" "$version"
}

# A batch may contain only siblings. Finish every job before using its output.
pids=()
wait_for_batch() {
    local pid status=0
    for pid in "${pids[@]}"; do
        wait "$pid" || status=$?
    done
    pids=()
    return "$status"
}

previous_parent=
for version in "${versions[@]}"; do
    [[ ${selected[$version]:-} ]] || continue
    dependency=${bootstrap[${version%.*}]}
    parent=$official_image
    if [[ $dependency != official ]]; then
        parent="localhost/centos5-go${release[$dependency]}:bootstrap"
    fi
    if [[ $parent != "$previous_parent" ]] || (( ${#pids[@]} >= jobs )); then
        wait_for_batch
    fi
    build_release "$version" "$parent" &
    pids+=("$!")
    previous_parent=$parent
done
wait_for_batch
