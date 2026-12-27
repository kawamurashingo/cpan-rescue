#!/usr/bin/python3
"""Read-only comparison by default. Explicit relay writes only isolated .ready files."""
import fcntl
import hashlib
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

HEX = r"[a-f0-9]{64}"

def indexes():
    batch(151, "get /drop/sent.v1 history")
    batch(152, "get /export/catalog.v1 catalog")
    ledger = set()
    for line in Path("history").read_text("ascii").splitlines():
        if not re.fullmatch(HEX, line):
            raise RuntimeError("invalid ledger")
        ledger.add(line)
    if hashlib.sha256(b"dist-zilla-plugin-clean-0.07").hexdigest() not in ledger:
        raise RuntimeError("missing confirmed history")
    records = {}
    for line in Path("catalog").read_text("ascii").splitlines():
        if not re.fullmatch(f"{HEX} {HEX} [01]", line):
            raise RuntimeError("invalid catalog")
        key, sha, ready = line.split()
        if key in records:
            raise RuntimeError("duplicate catalog key")
        records[key] = (sha,ready)
    if not records:
        raise RuntimeError("empty catalog")
    return ledger, records

def listing():
    out = subprocess.run(client(151), input="ls -1a /drop\n", capture_output=True,
                         timeout=25, text=True, check=True).stdout
    files = set()
    for row in out.splitlines():
        name = row.strip().split("/")[-1]
        if name.startswith(".part-"):
            raise RuntimeError("unfinished upload; inspect drop")
        if name.endswith(".ready"):
            if not re.fullmatch(f"{HEX}-{HEX}\\.ready", name) or name[:64] in files:
                raise RuntimeError("invalid or duplicate staging entry")
            files.add(name[:64])
    return files

def relay(active, bounded=False):
    sent, reports = indexes()
    staged = listing()
    pending = staged - sent
    slots = max(0, 5 - len(pending))
    candidates = [k for k in reports if k not in sent and k not in staged]
    ready = [k for k in candidates if reports[k][1]=="1"]
    print(f"history_keys={len(sent)} catalog={len(reports)} sent_matches={len(sent.intersection(reports))} "
          f"already_staged={len((reports.keys()-sent)&staged)} candidates={len(candidates)} available={len(ready)}", flush=True)
    print(f"staged_sent={len(staged & sent)} pending={len(pending)} slots={slots} "
          f"pending_outside_catalog={len(pending - reports.keys())}", flush=True)
    if not active:
        print("DRY RUN; no report bodies transferred")
        return
    done = 0
    if bounded and (len(pending) > 5 or pending - reports.keys()):
        raise RuntimeError("inspect pending staging entries")
    limit = slots if bounded else 5
    for key in ready[:limit]:
        sha = reports[key][0]
        batch(152, f"get /export/{sha}.blob data")
        data = Path("data").read_bytes()
        if not 0<len(data)<=262144 or hashlib.sha256(data).hexdigest()!=sha:
            raise RuntimeError("source mismatch")
        head, sep, _ = data[:8192].replace(b"\r\n",b"\n").partition(b"\nReport:")
        fields = re.findall(rb"^Subject:[ \t]*([^\n]+)",head,re.I|re.M)
        m = re.fullmatch(rb"PASS ([A-Za-z0-9][A-Za-z0-9._+-]{0,149}) amd64-freebsd-thread-multi 15\.1-release-p6",fields[0]) if len(fields)==1 else None
        if not sep or not m or m[1].lower()==b"file-marker-0.14" or hashlib.sha256(m[1].lower()).hexdigest()!=key:
            raise RuntimeError("report metadata mismatch")
        tmp = "/drop/.part-"+secrets.token_hex(16)
        dest = f"/drop/{key}-{sha}.ready"
        batch(151, f"put data {tmp}\nget {tmp} back")
        if hashlib.sha256(Path("back").read_bytes()).hexdigest()!=sha:
            raise RuntimeError("readback mismatch")
        batch(151, f"rename {tmp} {dest}")
        done+=1
    print(f"relayed={done}; no queue changes or submission")

def main():
    if len(sys.argv)!=4 or sys.argv[1] not in ("--check","--relay","--bounded"):
        sys.exit("relay.py --check|--relay|--bounded VM151_FINGERPRINT VM152_FINGERPRINT")
    os.umask(0o077)
    os.environ["LC_ALL"]="C"
    resource.setrlimit(resource.RLIMIT_FSIZE,(9_000_000,9_000_000))
    with (BASE/"relay.lock").open("a") as lock, tempfile.TemporaryDirectory() as tmp:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        os.chdir(tmp)
        for vm, fp in zip((151,152),sys.argv[2:]):
            pin(vm,fp)
        relay(sys.argv[1]!="--check", bounded=sys.argv[1]=="--bounded")

if __name__=="__main__":
    try:
        main()
    except Exception as exc:
        sys.exit("HOLD: "+(str(exc) if type(exc) is RuntimeError else type(exc).__name__))
