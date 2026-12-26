#!/usr/bin/python3
"""Proxmox host: apply and test one reviewed FreeBSD transfer profile."""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile

BASE = Path("/root/.ssh/cpan-transfer")
PROFILES = {"151": ("cpanpush", "/drop", "-d /drop -u 077"),
            "152": ("cpanpull", "/export", "-R -d /export")}

HEADER = r"""set -eu
umask 077
cd /etc/ssh
b=cpan-backup
u=$1
src=$2
opts=$3
key=cpan-keys/$u
s=/usr/sbin/sshd
"""
PREPARE = r"""
test -f sshd_config && test ! -L sshd_config || exit 1
test ! -e cpan-keys && test ! -L cpan-keys || exit 1
id "$u" >/dev/null
test "$(cat "cpan-staging/$u.pub")" = "$4"
for d in / /var /var/cpan-sftp; do
  test ! -L "$d"
  test "$(stat -f %u "$d")" = 0
  mode=$(stat -f %Lp "$d")
  test "$((0$mode & 022))" = 0
done
mkdir -m 700 "$b"
cp -p sshd_config "$b/original"
cp -p "$b/original" "$b/candidate"
printf 'restrict,from="%s" %s\n' "$src" "$4" > "$b/authorized"
cat >> "$b/candidate" <<EOF

Match User $u
    AllowUsers $u@$src
    AuthenticationMethods publickey
    AuthorizedKeysFile /etc/ssh/cpan-keys/%u
    ChrootDirectory /var/cpan-sftp
    ForceCommand internal-sftp $opts
    DisableForwarding yes
    PermitTTY no
    PermitUserRC no
EOF
"""
VERIFY = r"""
$s -t -f /etc/ssh/$b/candidate
ctx=host=pve,addr=$src
$s -T -f /etc/ssh/sshd_config -C user=root,$ctx > "$b/old"
$s -T -f /etc/ssh/$b/candidate -C user=root,$ctx > "$b/new"
cmp -s "$b/old" "$b/new"
$s -T -f /etc/ssh/$b/candidate -C user=$u,$ctx > "$b/profile"
for line in "allowusers $u@$src" "authenticationmethods publickey" \
 "authorizedkeysfile /etc/ssh/cpan-keys/%u" "chrootdirectory /var/cpan-sftp" \
 "forcecommand internal-sftp $opts" "disableforwarding yes" \
 "permittty no" "permituserrc no"; do
 grep -Fxq "$line" "$b/profile" || exit 1
done
cmp -s sshd_config "$b/original"
"""
ROLLBACK = r"""
if test -f "$key"; then
  cmp -s "$key" "$b/authorized"
  mv "$key" "$b/disabled"
fi
if cmp -s sshd_config "$b/candidate"; then
  $s -t -f /etc/ssh/$b/original
  cp -p "$b/original" "$b/restore"
  mv "$b/restore" sshd_config
else
  cmp -s sshd_config "$b/original"
fi
$s -t
/usr/sbin/service sshd reload
"""
APPLY = r"""
cmp -s sshd_config "$b/original"
mkdir -m 755 cpan-keys
cp -p "$b/candidate" "$b/install"
mv "$b/install" sshd_config
$s -t
/usr/sbin/service sshd reload
install -o root -g wheel -m 0644 "$b/authorized" "$key"
"""

def run(cmd, **kw):
    return subprocess.run(cmd, check=True, capture_output=True,
                          timeout=25, text=True, **kw).stdout

def guest(vm, script, *args):
    raw = run(["qm", "guest", "exec", vm, "--", "/bin/sh", "-c",
               HEADER + script, "sftp", *args])
    data = json.loads(raw)
    if (data.get("exited") != 1 or data.get("exitcode") != 0 or
            data.get("out-truncated") or data.get("err-truncated")):
        raise RuntimeError("guest failed")

def pin(ip, expected, known):
    lines = run(["ssh-keyscan", "-T", "5", "-t", "ed25519", ip]).splitlines()
    if len(lines) != 1 or not lines[0].startswith(ip + " ssh-ed25519 "):
        raise RuntimeError("host key missing")
    key = lines[0].split()
    if len(key) != 3 or not re.fullmatch("[A-Za-z0-9+/=]+", key[2]):
        raise RuntimeError("host key format")
    known.write_text(lines[0] + "\n")
    if run(["ssh-keygen", "-lf", str(known)]).split()[1] != expected:
        raise RuntimeError("host fingerprint mismatch")

def test_login(ip, user, path, known):
    output = run(["sftp", "-F", "/dev/null", "-b", "-", "-i", str(BASE/user),
                  "-oIdentitiesOnly=yes", "-oIdentityAgent=none", "-oBatchMode=yes",
                  "-oStrictHostKeyChecking=yes", "-oGlobalKnownHostsFile=/dev/null",
                  "-oUserKnownHostsFile=" + str(known), "-oHostKeyAlgorithms=ssh-ed25519",
                  "-oConnectTimeout=6", user+"@"+ip], input=f"pwd\ncd {path}\nbye\n")
    if "Remote working directory: "+path not in output.splitlines():
        raise RuntimeError("unexpected SFTP directory")

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("vm", choices=PROFILES)
    parser.add_argument("fingerprint")
    parser.add_argument("--rollback", action="store_true")
    a = parser.parse_args()
    vm = a.vm
    user, path, opts = PROFILES[vm]
    ip = f"10.{vm}.0.2"
    args = (user, f"10.{vm}.0.1", opts)
    os.umask(0o077)
    os.environ["LC_ALL"] = "C"
    if a.rollback:
        guest(vm, ROLLBACK, *args)
        print("Rollback completed")
        return
    with tempfile.TemporaryDirectory() as work:
        known = Path(work)/"known_hosts"
        print("Checking pinned host and client key", flush=True)
        pin(ip, a.fingerprint, known)
        pub = (BASE/(user+".pub")).read_text().strip()
        if not re.fullmatch(r"ssh-ed25519 [A-Za-z0-9+/=]+ "+user+"@pve", pub):
            raise RuntimeError("unexpected client key")
        derived = run(["ssh-keygen", "-y", "-P", "", "-f", str(BASE/user)])
        if derived.split()[:2] != pub.split()[:2]:
            raise RuntimeError("client key mismatch")
        print("Preparing /etc/ssh/cpan-backup/original", flush=True)
        guest(vm, PREPARE, *args, pub)
        print("Checking root and transfer profiles", flush=True)
        guest(vm, VERIFY, *args)
        try:
            print("Applying and reloading sshd", flush=True)
            guest(vm, APPLY, *args)
            print("Checking SFTP login", flush=True)
            test_login(ip, user, path, known)
        except (Exception, KeyboardInterrupt):
            print("Attempting rollback; verify via serial console if unavailable", flush=True)
            guest(vm, ROLLBACK, *args)
            raise SystemExit("Rollback completed; check SSH logs before retrying")
        print(f"VM {vm} SFTP OK: {user} {path}")

if __name__ == "__main__":
    try:
        main()
    except (Exception, KeyboardInterrupt) as exc:
        raise SystemExit("STOP: "+type(exc).__name__+"; verify guest state before retrying")
