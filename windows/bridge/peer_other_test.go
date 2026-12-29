//go:build !windows

package main

func currentUserForTest() (string, error) { return "", nil }
