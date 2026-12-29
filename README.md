# Go toolchains on CentOS 5

> [!NOTE]
> This repository is a fork of [darren/golang-on-centos5](https://github.com/darren/golang-on-centos5) with support for newer Go versions.

> [!IMPORTANT]
> Go has never officially supported CentOS 5. Use these toolchains at your own risk.

This project builds runnable Linux/amd64 Go images on the official CentOS 5.11 Docker image. It does not use a prebuilt third-party CentOS/Go image.

## Run a prebuilt image

Open an interactive CentOS 5 shell with Go 1.27.5 from GitHub Container Registry:

```sh
docker run --rm -it ghcr.io/jfut/golang-on-centos5:1.27.5 /bin/bash
```

To check the Go version directly, run:

```sh
docker run --rm ghcr.io/jfut/golang-on-centos5:1.27.5 go version
```

Replace `1.27.5` with another [published tag](https://github.com/users/jfut/packages/container/package/golang-on-centos5). Omitting the command runs `go`, which prints its help and exits.

### Build a local Go application

On the Docker host, change to the directory containing your `go.mod` file and `main` package. Mount it at `/src` and start a shell there:

```sh
docker run --rm -it -v "${PWD}:/src" -w /src \
  ghcr.io/jfut/golang-on-centos5:1.27.5 /bin/bash
```

Inside the container, build and run the application:

```sh
go build -o app .
./app
exit
```

The Linux/amd64 executable remains at `./app` on the host after the container exits.

## Bootstrap dependencies

Each Go release uses the bootstrap toolchain in its row.

|                Build targets                |     Bootstrap toolchain      |
| ------------------------------------------- | ---------------------------- |
| 1.17.13, 1.18.10, 1.19.13, 1.20.14, 1.21.13 | Official Go 1.17.13 binary   |
| 1.22.12, 1.23.12                            | CentOS 5 build of Go 1.20.14 |
| 1.24.13, 1.25.14                            | CentOS 5 build of Go 1.22.12 |
| 1.26.12, 1.27.5                             | CentOS 5 build of Go 1.24.13 |

See the [Go bootstrap requirements](https://go.dev/doc/install/source#bootstrap).

## Input provenance

- Each final and build image starts from `centos:5.11`, pinned to its official image digest in the Dockerfiles.
- All distributed toolchains are built from verified Go source archives with CentOS 5 patches.
- The source archives and bootstrap binary are checked against published Go SHA-256 values.
- GCC, make, patch, and their required CentOS libraries come from the official CentOS 5.11 Vault. Their SHA-256 values are checked, then their RPM signatures are verified with the CentOS key shipped in the base image.
- Build dependencies are installed only in intermediate build stages. Each runnable image returns to the pinned official CentOS base and copies in the resulting Go tree.

The compatibility patches account for GCC 4.1.2 and glibc 2.5, and add fallbacks for `dup3`, `epoll_create1`, `pipe2`, `accept4`, and socket type flags missing from CentOS 5 kernels. They also retry process creation without `CLONE_VFORK|CLONE_VM` when the default clone flags return `ENOSYS`. Go 1.17 through 1.19 use `epoll_wait` on amd64 because the CentOS 5.5 kernel lacks `epoll_pwait`. Go 1.17 already falls back to `utimes`. The patches for Go 1.18 and later restore this fallback for explicit timestamps, including those set by the external linker. The pipe fallback covers both runtime startup and the `syscall.Pipe2` API used by Go tools. CentOS 5.11 is end of life; this setup pins its original image and package snapshot for reproducibility.

On CentOS 5, the kernel rejects `SOCK_CLOEXEC` when opening a Netlink socket. Go 1.17 through 1.19 already handle this case. The patches for Go 1.20 and later restore the fallback so `net.Interfaces` and `net.InterfaceAddrs` can enumerate network interfaces and addresses.

## Build images

Install Bash 4.4 or later, Docker, GNU `tar`, `gzip`, `sha256sum`, and either `curl` or `wget`.

```sh
./build.sh               # Build all supported releases
./build.sh 1.27.5        # Build one release and its dependencies
BUILD_JOBS=2 ./build.sh  # Build up to two releases with the same bootstrap at once
```

Use an exact version from the table above. For example, `./build.sh 1.27.5` starts with the official Go 1.17.13 binary and builds 1.20.14, 1.22.12, 1.24.13 and 1.27.5 from source. It skips the patched Go 1.17.13 build.

The script downloads and verifies the required Go archives and CentOS RPMs in `downloads/`. It tags local bootstrap images under `localhost/`, checks each built image with `go version` and exports each toolchain as a `go/`-rooted archive in `dist/`. By default it builds one release at a time.

The runnable image tags are:

- `centos5-go1.17.13`
- `centos5-go1.18.10`
- `centos5-go1.19.13`
- `centos5-go1.20.14`
- `centos5-go1.21.13`
- `centos5-go1.22.12`
- `centos5-go1.23.12`
- `centos5-go1.24.13`
- `centos5-go1.25.14`
- `centos5-go1.26.12`
- `centos5-go1.27.5`

The generated archives are:

- `dist/go1.17.13.centos5.linux-amd64.tar.gz`
- `dist/go1.18.10.centos5.linux-amd64.tar.gz`
- `dist/go1.19.13.centos5.linux-amd64.tar.gz`
- `dist/go1.20.14.centos5.linux-amd64.tar.gz`
- `dist/go1.21.13.centos5.linux-amd64.tar.gz`
- `dist/go1.22.12.centos5.linux-amd64.tar.gz`
- `dist/go1.23.12.centos5.linux-amd64.tar.gz`
- `dist/go1.24.13.centos5.linux-amd64.tar.gz`
- `dist/go1.25.14.centos5.linux-amd64.tar.gz`
- `dist/go1.26.12.centos5.linux-amd64.tar.gz`
- `dist/go1.27.5.centos5.linux-amd64.tar.gz`

For example:

```sh
docker run --rm centos5-go1.20.14 go version
docker run --rm centos5-go1.27.5 go version
```

To install an archive under `${HOME}/go` on CentOS 5, extract it under `${HOME}` and add Go to `PATH`:

```sh
tar -C "${HOME}" -xzf dist/go1.27.5.centos5.linux-amd64.tar.gz
export PATH="${HOME}/go/bin:$PATH"
go version
```

Move or remove an existing `${HOME}/go` directory before extracting an archive.

In `build.sh`, `versions` lists the supported releases in dependency order and `bootstrap` maps each series to its bootstrap toolchain.
Dockerfiles and source patches use the minor version so their names stay stable across patch releases.
For example, Go 1.27.5 uses `Dockerfile.go1.27` and `go1.27-fix.diff`.

## Test on CentOS 5

Run the following on a CentOS 5 host with GCC and glibc development headers installed.
Docker uses the host kernel, so a build on a modern host cannot exercise all the syscall fallbacks.
The script extracts the archive in a temporary directory and tests file timestamps, network interface and address discovery, loopback TCP, child processes and cgo.

```sh
./test-centos5.sh < dist/go1.27.5.centos5.linux-amd64.tar.gz
```

## Release

Use `X.Y.Z-n`, where `X.Y.Z` is the Go version and `n` is the release number starting at `1`.

1. Run `git tag -s X.Y.Z-n -m X.Y.Z-n`.
2. Run `git push origin X.Y.Z-n` and wait for the Release to be created.
3. Edit the created Release.
4. Press the `Generate release notes` button and edit the release notes.
5. Press the `Update release` button.
