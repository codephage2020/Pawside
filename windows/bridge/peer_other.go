//go:build !windows

package main

import (
	"errors"
	"net"
	"os"
	"syscall"
)

// Local protocol tests on Unix hosts.
func verifyPeer(c *net.UnixConn) (peer, error) {
	f, err := os.Stat(c.RemoteAddr().String())
	if err != nil {
		return peer{}, err
	}
	if st, ok := f.Sys().(*syscall.Stat_t); ok && st.Uid == uint32(os.Geteuid()) {
		return peer{st.Uid, 0}, nil
	}
	return peer{}, errors.New("different socket user")
}
