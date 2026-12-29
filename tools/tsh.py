#!/usr/bin/env python3
"""Run one command on the phone's telnet shell, print its output and exit
with its exit status.

usage: tsh.py "command"     (no command runs uname -a)

The initramfs and Nura listen on 172.16.42.1:23 over the USB gadget.
telnetlib left the standard library in Python 3.13, and busybox telnetd is
happy with its options ignored rather than refused, so stripping the IAC
triplets out of what comes back is the whole protocol. Echo and the prompt
are turned off first, so only the command's own output comes back.
"""

import re
import socket
import sys

PHONE = ("172.16.42.1", 23)
IAC = re.compile(rb"\xff[\xfb-\xfe].")

command = " ".join(sys.argv[1:]) or "uname -a"

try:
    sock = socket.create_connection(PHONE, timeout=10)
except OSError as error:
    sys.exit(f"tsh: no shell at {PHONE[0]} ({error.strerror or error}). "
             "Is the phone booted into Linux and plugged in?")
# long commands, like the Nura install, go quiet for minutes
sock.settimeout(600)


def read_until(pattern):
    buf = bytearray()
    while True:
        try:
            chunk = sock.recv(4096)
        except socket.timeout:
            chunk = b""
        if not chunk:
            sys.stdout.write(buf.decode("utf-8", "replace"))
            sys.exit("tsh: the phone stopped answering")
        buf += IAC.sub(b"", chunk)
        match = re.search(pattern, buf)
        if match:
            return buf, match


# The quotes split the markers, so the shell's echo of these lines never
# matches. The command goes only after echo is off.
sock.sendall(b'stty -echo; PS1=; echo __tsh_""start__\n')
read_until(rb"__tsh_start__\r?\n")
# own line, so a command ending in & still parses
sock.sendall((command + '\necho __tsh_""end__ $?\n').encode())
out, end = read_until(rb"__tsh_end__ (\d+)\r?\n")

sys.stdout.write(out[: end.start()].replace(b"\r\n", b"\n").decode("utf-8", "replace"))
sys.exit(int(end[1]))
