package main

import "syscall"

func currentUserForTest() (string, error) {
	tok, e := syscall.OpenCurrentProcessToken()
	if e != nil {
		return "", e
	}
	defer tok.Close()
	return standardUser(tok)
}
