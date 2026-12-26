#!/usr/bin/python3
"""Proxmox smoke test. The only QGA requests create/clean one VM 152 fixture."""
import hashlib
import json
import os
from pathlib import Path
import re
import resource
import secrets
import subprocess
import sys
import tempfile

BASE = Path("/root/.ssh/cpan-transfer")
USERS = {151: "cpanpush", 152: "cpanpull"}

def pin(vm, expected):
    ip = f"10.{vm}.0.2"
    known = Path(f"known-{vm}")
    line = subprocess.check_output(["ssh-keyscan", "-T", "5", "-t", "ed25519", ip],
                                   stderr=subprocess.DEVNULL, timeout=10, text=True)
    if not re.fullmatch(re.escape(ip) + r" ssh-ed25519 [A-Za-z0-9+/=]+\n?", line):
        raise ValueError("invalid host key")
    known.write_text(line)
    fp = subprocess.check_output(["ssh-keygen", "-lf", str(known)], text=True).split()[1]
    if fp != expected:
        raise ValueError("host key changed")

def client(vm):
    user = USERS[vm]
    return ["sftp", "-F", "/dev/null", "-b", "-", "-i", str(BASE/user),
            "-oIdentitiesOnly=yes", "-oIdentityAgent=none", "-oBatchMode=yes",
            "-oStrictHostKeyChecking=yes", "-oGlobalKnownHostsFile=/dev/null",
            "-oUserKnownHostsFile=" + str(Path(f"known-{vm}").absolute()),
            "-oHostKeyAlgorithms=ssh-ed25519", "-oConnectTimeout=6",
            f"{user}@10.{vm}.0.2"]

def batch(vm, command, deny=False):
    p = subprocess.run(client(vm), input=command+"\n", text=True,
                       capture_output=True, timeout=25)
    if deny:
        if p.returncode == 0:
            batch(vm, "rmdir " + command.split()[1])
            raise RuntimeError("unexpected write permission")
        if p.returncode != 1 or "permission denied" not in p.stderr.lower() or "mkdir" not in p.stderr.lower():
            raise RuntimeError("write rejection inconclusive")
    elif p.returncode:
        raise RuntimeError(f"SFTP {vm} failed")

CREATE = r"""
set -euC
umask 077
cd /var/cpan-sftp/export
/usr/local/bin/perl -e 'print $ARGV[0] x 2048' "$1" > "$2"
chgrp cpanpull "$2"
chmod 0640 "$2"
sha256 -q "$2"
"""
CLEAN = r"""
set -eu
cd /var/cpan-sftp/export
test -f "$2" && test ! -L "$2" || exit 1
test "$(sha256 -q "$2")" = "$3"
rm "$2"
echo cleaned
"""

def guest(script, *args):
    data = json.loads(subprocess.check_output(
        ["qm", "guest", "exec", "152", "--", "/bin/sh", "-c", script,
         "fixture", *args], timeout=20, stderr=subprocess.DEVNULL))
    if (data.get("exited") != 1 or data.get("exitcode") != 0
            or data.get("out-truncated") or data.get("err-data")):
        raise RuntimeError("VM 152 fixture operation failed")
    return data["out-data"].strip()

def check():
    token = secrets.token_hex(16)
    name = "probe-" + token + ".bin"
    dest = "/drop/probe-" + token
    digest = hashlib.sha256(token.encode()*2048).hexdigest()
    print("Test ID:", token, flush=True)
    print("VM 152 creating 65536 bytes", flush=True)
    if guest(CREATE, token, name) != digest:
        raise RuntimeError("source mismatch")
    try:
        print("VM 152 SFTP download", flush=True)
        batch(152, f"get /export/{name} relay.bin")
        if hashlib.sha256(Path("relay.bin").read_bytes()).hexdigest() != digest:
            raise RuntimeError("download mismatch")
        print("VM 152 -> PVE SHA256 OK", flush=True)
        batch(152, "mkdir /export/deny-"+token, deny=True)
        print("VM 152 mkdir denied OK", flush=True)
        print("VM 151 SFTP upload and readback", flush=True)
        batch(151, f"mkdir {dest}\nput relay.bin {dest}/test.bin\nget {dest}/test.bin back.bin")
        if hashlib.sha256(Path("back.bin").read_bytes()).hexdigest() != digest:
            raise RuntimeError("readback mismatch")
        print("VM 151 readback SHA256 OK", flush=True)
        batch(151, f"rm {dest}/test.bin\nrmdir {dest}")
    finally:
        print("VM 152 cleanup", flush=True)
        if guest(CLEAN, token, name, digest) != "cleaned":
            raise RuntimeError("cleanup unconfirmed")
    print("TRANSFER TEST PASS; test files removed")

def main():
    if len(sys.argv) != 3:
        sys.exit("Pass pinned SHA256 fingerprints for VM 151 then 152")
    resource.setrlimit(resource.RLIMIT_FSIZE, (1048576, 1048576))
    os.umask(0o077)
    os.environ["LC_ALL"] = "C"
    with tempfile.TemporaryDirectory() as tmp:
        os.chdir(tmp)
        for vm, fp in zip((151,152), sys.argv[1:]):
            print(f"VM {vm} verifying host key", flush=True)
            pin(vm, fp)
        check()

if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        reason = str(exc) if type(exc) is RuntimeError else type(exc).__name__
        sys.exit(f"STOP: {reason}. Check only this test ID for leftover files.")
