package main

import (
	"errors"
	"net"
	"syscall"
	"unsafe"
)

func standardUser(token syscall.Token) (string, error) {
	var elevated, n uint32
	err := syscall.GetTokenInformation(token, 20, (*byte)(unsafe.Pointer(&elevated)), 4, &n)
	if err != nil || n != 4 || elevated != 0 {
		return "", errors.New("cannot verify standard user")
	}
	user, err := token.GetTokenUser()
	if err != nil {
		return "", err
	}
	return user.User.Sid.String()
}

// Ask Winsock for the connected process, never trust a PID from a file.
func verifyPeer(c *net.UnixConn) (peer, error) {
	raw, err := c.SyscallConn()
	if err != nil {
		return peer{}, err
	}
	var pid, n uint32
	var ioctl error
	err = raw.Control(func(fd uintptr) {
		const getPeerPID = 0x58000100 // SIO_AF_UNIX_GETPEERPID
		ioctl = syscall.WSAIoctl(syscall.Handle(fd), getPeerPID, nil, 0, (*byte)(unsafe.Pointer(&pid)), 4, &n, nil, 0)
	})
	if err != nil || ioctl != nil || pid == 0 {
		return peer{}, errors.New("unknown socket peer")
	}
	h, err := syscall.OpenProcess(0x1000, false, pid)
	if err != nil {
		return peer{}, err
	}
	defer syscall.CloseHandle(h)
	var remote syscall.Token
	if err = syscall.OpenProcessToken(h, syscall.TOKEN_QUERY, &remote); err != nil {
		return peer{}, err
	}
	defer remote.Close()
	local, err := syscall.OpenCurrentProcessToken()
	if err != nil {
		return peer{}, err
	}
	defer local.Close()
	a, err := standardUser(local)
	if err != nil {
		return peer{}, err
	}
	b, err := standardUser(remote)
	if err != nil || a == "" || a != b {
		return peer{}, errors.New("different socket user")
	}
	var start, end, kernel, user syscall.Filetime
	err = syscall.GetProcessTimes(h, &start, &end, &kernel, &user)
	return peer{pid, start.Nanoseconds()}, err
}
