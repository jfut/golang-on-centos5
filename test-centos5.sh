#!/usr/bin/env bash
set -euo pipefail

# Run against the host kernel, since Docker shares the build host's newer kernel.
work=$(mktemp -d /tmp/centos5-go.XXXXXXXX)
trap 'cd /; find "$work" -depth -delete' EXIT
cd "$work"
tar -xzf -
export GOROOT="$work/go" GOPATH="$work/gopath" GOCACHE="$work/cache"
export PATH="$GOROOT/bin:$PATH" GOENV=off GOTOOLCHAIN=local GOPROXY=off
go version

cat > main.go <<'EOF'
package main

import (
	"fmt"
	"net"
	"os"
	"os/exec"
	"time"
)

func check(err error) {
	if err != nil {
		panic(err)
	}
}

func main() {
	t := time.Unix(123456789, 0)
	check(os.Chtimes("main.go", t, t))
	info, err := os.Stat("main.go")
	check(err)
	if !info.ModTime().Equal(t) {
		panic("unexpected modification time")
	}

	listener, err := net.Listen("tcp4", "127.0.0.1:0")
	check(err)
	defer listener.Close()
	client, err := net.DialTimeout("tcp4", listener.Addr().String(), 5*time.Second)
	check(err)
	defer client.Close()
	server, err := listener.Accept()
	check(err)
	server.Close()

	check(exec.Command("/bin/true").Run())
	fmt.Println("Chtimes, TCP and exec OK")
}
EOF
CGO_ENABLED=0 go build -o native main.go
./native

cat > cgo.go <<'EOF'
package main

// static int answer(void) { return 42; }
import "C"
import "fmt"

func main() {
	if C.answer() != 42 {
		panic("unexpected C result")
	}
	fmt.Println("cgo OK")
}
EOF
CGO_ENABLED=1 go build -o with-cgo cgo.go
./with-cgo
