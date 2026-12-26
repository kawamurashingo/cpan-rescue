#!/usr/bin/python3
"""Read-only filename preflight on the Proxmox host. No report bodies or sends."""
import json
import re
import subprocess

GUEST = r'''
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
if ($user eq "cpansend") {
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
    exit;
}
my %sent=map { $_=>1 } @ARGV;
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


def probe(vm, user, *args):
    cmd = ["qm", "guest", "exec", str(vm), "--", "/usr/local/bin/perl",
           "-e", GUEST, user, *args]
    raw = subprocess.check_output(cmd, timeout=25, stderr=subprocess.DEVNULL)
    reply = json.loads(raw)
    if (reply.get("exited") != 1 or reply.get("exitcode") != 0
            or reply.get("out-truncated") or reply.get("err-truncated")
            or reply.get("err-data")):
        raise SystemExit(f"VM {vm} probe failed or incomplete. Recheck queues and filename format.")
    return reply["out-data"].splitlines()


def main():
    sent = probe(151, "cpansend")
    if len(sent) != 20 or not all(re.fullmatch("[0-9a-f]{64}", h) for h in sent):
        raise SystemExit("Invalid sender snapshot")
    rows = probe(152, "cpansmoke", *sorted(set(sent)))
    if len(rows) != 1 or not re.fullmatch(r"[0-9]{1,9}( [0-9]{1,9}){6}", rows[0]):
        raise SystemExit("Invalid smoker snapshot")
    total, passed, excluded, overlap, matched, repeat, candidates = map(int, rows[0].split())
    if not (passed <= total and matched <= min(overlap, len(set(sent)))
            and passed == excluded + overlap + repeat + candidates):
        raise SystemExit("Counts do not reconcile")
    print("sent_files=20 sent_keys=%d matched_keys=%d" % (len(set(sent)), matched))
    print(f"reports={total} pass={passed} excluded={excluded} sent_overlap={overlap}")
    print(f"local_repeats={repeat} candidate_keys={candidates}")


if __name__ == "__main__":
    try:
        main()
    except (subprocess.SubprocessError, ValueError, KeyError, TypeError, AttributeError):
        raise SystemExit("Incomplete guest response. No transfer attempted.")
