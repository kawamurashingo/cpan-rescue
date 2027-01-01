#!/usr/bin/python3
"""Verify a single named PASS report through isolated SFTP paths. No queue operations."""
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

def batch(vm, command):
    p = subprocess.run(client(vm), input=command+"\n", text=True,
                       capture_output=True, timeout=25)
    if p.returncode:
        raise RuntimeError(f"SFTP {vm} failed")

# Only the shell in the root-owned export directory opens the output.
# The process opening the report has already relinquished root.
CREATE = r"""
set -euC
umask 077
cd /var/cpan-sftp/export
exec 3>"$2"
trap 'rm -f "$2"' EXIT
/usr/local/bin/perl -e '
use strict;
use POSIX qw(setgid setuid);
use Fcntl qw(O_RDONLY O_NOFOLLOW O_NONBLOCK);
my ($u,$g)=(getpwnam("cpansmoke"))[2,3];
die unless $u && $g;
$)="$g $g";
setgid($g)==0 && setuid($u)==0 or die;
die if $< != $u || $> != $u || grep { $_ != $g } split / /,$);
chdir "/home/cpansmoke/reports" or die;
sysopen(my $h,$ARGV[0],O_RDONLY|O_NOFOLLOW|O_NONBLOCK) or die;
my @s=stat $h;
die unless -f _ && $s[3]==1 && $s[4]==$u && $s[7]>0 && $s[7]<=262144;
my $n=sysread($h,my $buf,262145);
die unless defined $n && $n==$s[7] && $n==(stat $h)[7];
print $buf or die;
close STDOUT or die;
' "$1" >&3
exec 3>&-
chgrp cpanpull "$2"
chmod 0640 "$2"
sha256 -q "$2"
trap - EXIT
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
         "probe", *args], timeout=20, stderr=subprocess.DEVNULL))
    if (data.get("exited") != 1 or data.get("exitcode") != 0
            or data.get("out-truncated") or data.get("err-data")):
        raise RuntimeError("VM 152 staging failed")
    return data["out-data"].strip()

def check(source, stage=False):
    match = re.fullmatch(r"pass\.([A-Za-z0-9_][A-Za-z0-9_.+-]{0,150})"
                         r"\.amd64-freebsd-thread-multi\.15\.1-release-p6\.\d+\.\d+\.rpt",
                         source, re.ASCII)
    if not match or match[1] == "File-Marker-0.14":
        raise RuntimeError("ineligible filename")
    if stage and source != ("pass.Dist-Zilla-Plugin-Clean-0.07.amd64-freebsd-thread-multi."
                            "15.1-release-p6.1798257066.55348.rpt"):
        raise RuntimeError("stage mode restricted to the audited sample")
    token = secrets.token_hex(16)
    name = "trial-" + token + ".bin"
    dest = "/drop/trial-" + token
    print("Test ID:", token, flush=True)
    print("VM 152 staging one report", flush=True)
    digest = guest(CREATE, source, name)
    if not re.fullmatch("[a-f0-9]{64}", digest):
        raise RuntimeError("source digest missing")
    try:
        batch(152, f"get /export/{name} relay.bin")
        body = Path("relay.bin").read_bytes()
        if len(body)>262144 or hashlib.sha256(body).hexdigest() != digest:
            raise RuntimeError("download mismatch")
        headers, sep, _ = body[:8192].replace(b"\r\n",b"\n").partition(b"\nReport:")
        subjects = re.findall(rb"^Subject:[ \t]*([^\n]*)", headers, re.I|re.M)
        expected = [b"PASS",match[1].encode(),b"amd64-freebsd-thread-multi",b"15.1-release-p6"]
        if not sep or len(subjects)!=1 or subjects[0].split()!=expected:
            raise RuntimeError("Subject mismatch; no upload")
        print(f"VM 152 -> PVE SHA256 and Subject OK ({len(body)} bytes)", flush=True)
    finally:
        if guest(CLEAN, source, name, digest) != "cleaned":
            raise RuntimeError("source staging cleanup unconfirmed")
    print("VM 152 staging removed; VM 151 isolated transfer", flush=True)
    if stage:
        if len(body) != 73928:
            raise RuntimeError("size differs from audited sample")
        # Fixed name: mkdir must fail on a retry instead of publishing twice.
        dest = "/drop/clean-007"
        batch(151, f"mkdir {dest}")
        batch(151, f"put relay.bin {dest}/part.bin\nget {dest}/part.bin back.bin")
        if hashlib.sha256(Path("back.bin").read_bytes()).hexdigest() != digest:
            raise RuntimeError("partial upload mismatch; hold clean-007")
        batch(151, f"rename {dest}/part.bin {dest}/ready.bin")
        print("STAGED /drop/clean-007/ready.bin SHA256=" + digest)
        print("No queue changes or submission")
        return
    batch(151, f"mkdir {dest}")
    try:
        batch(151, f"put relay.bin {dest}/test.bin\nget {dest}/test.bin back.bin")
        if hashlib.sha256(Path("back.bin").read_bytes()).hexdigest() != digest:
            raise RuntimeError("readback mismatch")
        print("VM 151 readback SHA256 OK", flush=True)
    finally:
        batch(151, f"rm {dest}/test.bin\nrmdir {dest}")
    print("REPORT TRANSFER PASS; test copies removed; no submission")

def main():
    stage = sys.argv[1:2] == ["--stage-one"]
    if stage:
        del sys.argv[1]
    if len(sys.argv) != 4:
        sys.exit("Pass pinned SHA256 fingerprints for VM 151 then 152 and one report filename")
    resource.setrlimit(resource.RLIMIT_FSIZE, (1048576, 1048576))
    os.umask(0o077)
    os.environ["LC_ALL"] = "C"
    with tempfile.TemporaryDirectory() as tmp:
        os.chdir(tmp)
        for vm, fp in zip((151,152), sys.argv[1:]):
            print(f"VM {vm} verifying host key", flush=True)
            pin(vm, fp)
        check(sys.argv[3], stage)

if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        reason = str(exc) if type(exc) is RuntimeError else type(exc).__name__
        sys.exit(f"STOP: {reason}. Inspect this test ID and, in stage mode, /drop/clean-007. Do not retry blindly.")
