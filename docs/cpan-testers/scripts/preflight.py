#!/usr/bin/python3
"""Read-only filename preflight on the Proxmox host. No report bodies or sends."""
import json
import re
import subprocess

COMMON = r'''
use strict;
use warnings;
use POSIX qw(setgid setuid);
use Digest::SHA qw(sha256_hex);
my $user=shift;
my ($u,$g)=(getpwnam($user))[2,3];
die unless $u && $g;
$)="$g $g";
setgid($g)==0 && setuid($u)==0 or die "$!";
die if $< != $u || $> != $u || grep { $_ != $g } split / /,$);
chdir "/home/$user" or die "$!";
sub files {
    my ($dir)=@_;
    die "invalid directory" if -l $dir;
    opendir(my $dh,$dir) or die "$dir: $!";
    my @names;
    while (defined(my $n=readdir $dh)) {
        next unless $n =~ /\.rpt\z/i;
        die "unexpected entry" if -l "$dir/$n" || !-f "$dir/$n";
        push @names,$n;
    }
    return @names;
}
sub key {
    my ($n)=@_;
    die "unrecognized filename" unless
        $n =~ /\A(pass|fail|unknown|na)\.([^\r\n]+)\.[0-9]+\.[0-9]+\.rpt\z/i;
    return (lc($1),$2,sha256_hex(lc($1).".".$2));
}
'''
SENDER = r'''
    for my $dir (qw(incoming inflight)) {
        my @q=files($dir);
        die "queue not empty" if @q;
    }
    my @sent=files("sent");
    die "sent count changed" unless @sent==20;
    for (@sent) {
        my (undef,undef,$hash)=key($_);
        print "$hash\n";
    }
'''
SMOKER = r'''
my @keys=split /,/,shift;
die "missing keys" unless @keys && !grep { !/\A[a-f0-9]{64}\z/ } @keys;
my %sent=map { $_=>1 } @keys;
my (%seen,%matched);
my ($pass,$excluded,$overlap,$repeat,$candidate)=(0,0,0,0,0);
my @reports=files("reports");
for my $n (@reports) {
    my ($grade,$id,$hash)=key($n);
    next unless $grade eq "pass";
    ++$pass;
    if ($id !~ /\.amd64-freebsd-thread-multi\.15\.1-release-p6\z/
        || $id =~ /\AFile-Marker-0\.14\./) { ++$excluded; next }
    if ($sent{$hash}) { ++$overlap; $matched{$hash}=1; next }
    if ($seen{$hash}++) { ++$repeat; next }
    ++$candidate;
}
print join(" ",scalar @reports,$pass,$excluded,$overlap,scalar keys %matched,$repeat,$candidate),"\n";
'''


# Never print untrusted guest text, command arguments or raw exceptions.
def reason(data):
    msg = data.decode("utf-8", "replace") if isinstance(data, bytes) else str(data)
    for marker in ("queue not empty", "sent count changed", "unexpected entry",
                   "unrecognized filename", "invalid directory", "missing keys",
                   "can't locate digest/sha.pm", "permission denied", "no such file",
                   "not running", "not responding", "timeout", "timed out",
                   "too long", "too many", "parameter verification failed",
                   "unknown option", "usage:", "syntax error", "failed to execute",
                   "guest agent is not running", "does not exist", "died at -e"):
        if marker in msg.lower():
            return marker
    return "unclassified" if msg else "empty"


def probe(vm, user, *args):
    code = COMMON + (SENDER if vm == 151 else SMOKER)
    cmd = ["qm", "guest", "exec", str(vm), "--", "/usr/local/bin/perl",
           "-e", code, user]
    if args:
        cmd.append(",".join(args))
    label = f"VM {vm}"
    print(f"{label} checking ({sum(len(s) for s in cmd)} argument bytes)", flush=True)
    try:
        result = subprocess.run(cmd, timeout=25, capture_output=True)
    except subprocess.TimeoutExpired:
        raise SystemExit(f"{label}: host timeout (25s); check QGA before retry")
    except OSError as exc:
        raise SystemExit(f"{label}: cannot start qm errno={exc.errno}")
    if result.returncode:
        raise SystemExit(f"{label}: qm rc={result.returncode} "
                         f"stderr={reason(result.stderr)} stdout={reason(result.stdout)}")
    try:
        reply = json.loads(result.stdout)
    except (ValueError, RecursionError):
        raise SystemExit(f"{label}: invalid JSON bytes={len(result.stdout)} "
                         f"stderr={reason(result.stderr)}")
    if not isinstance(reply, dict):
        raise SystemExit(f"{label}: unexpected JSON type")
    if reply.get("exited") != 1:
        raise SystemExit(f"{label}: guest completion missing; check QGA")
    if reply.get("out-truncated") or reply.get("err-truncated"):
        raise SystemExit(f"{label}: truncated guest output")
    rc = reply.get("exitcode")
    if rc != 0 or reply.get("err-data"):
        status = rc if type(rc) is int else "missing"
        raise SystemExit(f"{label}: guest rc={status} stderr={reason(reply.get('err-data',''))}")
    data = reply.get("out-data")
    if not isinstance(data, str) or not data.strip():
        raise SystemExit(f"{label}: missing or empty out-data")
    print(f"{label}: guest completed", flush=True)
    return data.splitlines()


def main():
    sent = probe(151, "cpansend")
    if len(sent) != 20 or not all(re.fullmatch("[0-9a-f]{64}", h) for h in sent):
        raise SystemExit("VM 151 invalid sender snapshot")
    rows = probe(152, "cpansmoke", *sorted(set(sent)))
    if len(rows) != 1 or not re.fullmatch(r"[0-9]{1,9}( [0-9]{1,9}){6}", rows[0]):
        raise SystemExit("VM 152 invalid smoker snapshot")
    total, passed, excluded, overlap, matched, repeat, candidates = map(int, rows[0].split())
    if not (passed <= total and matched <= min(overlap, len(set(sent)))
            and passed == excluded + overlap + repeat + candidates):
        raise SystemExit("Counts do not reconcile")
    print("sent_files=20 sent_keys=%d matched_keys=%d" % (len(set(sent)), matched))
    print(f"reports={total} pass={passed} excluded={excluded} sent_overlap={overlap}")
    print(f"local_repeats={repeat} candidate_keys={candidates}")


if __name__ == "__main__":
    main()
