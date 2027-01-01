#!/usr/bin/python3
"""Install only the bounded PVE transfer, never guest jobs or submission."""
import hashlib
import os
from pathlib import Path
import re
import stat
import shutil
import subprocess
import sys
import tempfile

RELAY = Path("/usr/local/sbin/cpan-relay.py")
JOB = Path("/etc/cron.d/cpan-relay")
SHA = "33b3099dcefaeb620124a8826aa77988cef1b13d530d314127bccb6dc10972fc"
ENV = {"PATH": "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin",
       "HOME": "/root", "LC_ALL": "C", "SHELL": "/bin/sh"}
MARK = "# cpan-relay bounded PVE v1\n"


def require(ok, msg):
    if not ok:
        raise RuntimeError(msg)


def trusted(directory):
    for d in [directory, *directory.parents]:
        st = d.lstat()
        require(stat.S_ISDIR(st.st_mode) and st.st_uid == 0 and not st.st_mode & 0o022,
                f"unsafe directory: {d}")


def conflicts():
    paths = [Path("/etc/crontab"), Path("/var/spool/cron/crontabs/root")]
    for d in ("d", "hourly", "daily", "weekly", "monthly"):
        directory = Path("/etc/cron." + d)
        if directory.is_dir():
            paths.extend(directory.iterdir())
    for path in paths:
        if not path.is_file() or not re.fullmatch(r"[\w-]+", path.name):
            continue
        with path.open("rb") as stream:
            for line in stream:
                if not line.lstrip().startswith(b"#") and re.search(
                        rb"cpan[-_]relay|relay\.py\b|--bounded\b", line, re.I):
                    raise RuntimeError(f"possible existing relay in {path}")


def publish(path, data, mode):
    # Atomic link fails on any existing destination, including broken links.
    with tempfile.NamedTemporaryFile(dir=path.parent, prefix=".cpan-") as f:
        f.write(data)
        f.flush()
        os.fchmod(f.fileno(), mode)
        os.fsync(f.fileno())
        os.link(f.name, path)


def job(pins):
    cmd = "/usr/bin/timeout 300 /usr/bin/python3 -I " + str(RELAY) + " --bounded " + " ".join(pins)
    return (MARK + "PATH=" + ENV["PATH"] + "\nSHELL=/bin/sh\n"
            + '6,21,36,51 * * * * root out=$(' + cmd + ' 2>&1); rc=$?; '
            + '/usr/bin/logger -t cpan-relay -- "rc=$rc $out"; '
            + 'if [ "$rc" -ne 0 ]; then echo "cpan-relay rc=$rc $out" >&2; exit "$rc"; fi\n').encode()


def main():
    os.umask(0o077)
    require(os.geteuid() == 0, "run as root on PVE")
    trusted(JOB.parent)
    if sys.argv[1:] == ["--disable"]:
        require(not JOB.is_symlink() and JOB.is_file() and JOB.read_bytes().startswith(MARK.encode()),
                "no managed job")
        JOB.unlink()
        print("Schedule removed. Existing transfers and files untouched.")
        return
    require(len(sys.argv)==5 and sys.argv[1] in ("--check","--install"),
            "use --check|--install RELAY_FILE FP151 FP152 or --disable")
    pins = sys.argv[3:]
    require(len(set(pins))==2 and all(re.fullmatch(r"SHA256:[A-Za-z0-9+/]{43}", p) for p in pins),
            "need two distinct pinned ED25519 fingerprints")
    trusted(RELAY.parent)
    require(not os.path.lexists(JOB), "cron file exists; no changes")
    conflicts()
    for exe in ("/usr/bin/timeout","/usr/bin/logger","/usr/bin/python3"):
        require(os.access(exe,os.X_OK), "missing "+exe)
    require(shutil.which("qm",path=ENV["PATH"]), "PVE qm not found")
    subprocess.run(["/usr/bin/systemctl","is-active","--quiet","cron.service"],
                   env=ENV,check=True,timeout=10)
    src = Path(sys.argv[2])
    require(stat.S_ISREG(src.lstat().st_mode) and src.stat().st_size < 65536, "invalid source")
    data = src.read_bytes()
    require(hashlib.sha256(data).hexdigest()==SHA, "unexpected relay version")
    present = os.path.lexists(RELAY)
    if present:
        st = RELAY.lstat()
        require(stat.S_ISREG(st.st_mode) and st.st_uid==0 and not st.st_mode & 0o022
                and RELAY.read_bytes()==data, "existing installation differs; no changes")
    with tempfile.TemporaryDirectory(dir="/root") as tmp:
        probe = Path(tmp)/"probe.py"
        probe.write_bytes(data)
        subprocess.run(["/usr/bin/python3","-I",str(probe),"--check",*pins],
                       cwd="/",env=ENV,check=True,timeout=150)
    cron = job(pins)
    subprocess.run(["/bin/sh","-n"],input=cron.split(b" root ",1)[1],env=ENV,check=True)
    print("Preflight OK. No submission.")
    if sys.argv[1]=="--install":
        if not present:
            publish(RELAY,data,0o700)
        publish(JOB,cron,0o600)
        print("Installed bounded transfer at minutes 06,21,36,51. No guest or sender jobs.")


if __name__=="__main__":
    try:
        main()
    except (RuntimeError,OSError,subprocess.SubprocessError) as exc:
        sys.exit("HOLD: "+str(exc))
