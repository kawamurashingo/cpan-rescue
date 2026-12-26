#!/bin/sh
# Run from a reviewed, trusted copy as root inside the FreeBSD smoker VM.
set -eu
PATH=/sbin:/bin:/usr/sbin:/usr/bin:/usr/local/bin
export PATH
[ "$(uname -s)" = FreeBSD ] && [ "$(id -u)" = 0 ] || {
    echo 'Requires FreeBSD root for the system-wide fstat snapshot.' >&2
    exit 1
}
df -h / /tmp
printf "cpansmoke uid="; id -u cpansmoke
status=0
service cpansmoker onestatus || status=1
for name in knknrbK0kR bECECqzvlh PL9gWUmSmP kMJFuI49_j \
            2jvpNifKIp dZKoP6Fmls X4f532CXcY RfeTJrl4d0 \
            mInpOM2ooY rG7UWqcv7z SME9uvR8lX
do
    file=/tmp/$name
    echo "=== $file ==="
    if [ -L "$file" ] || [ ! -f "$file" ]; then
        echo 'missing or unexpected type; skipped'
        continue
    fi
    fmt='dev=%d inode=%i uid=%u links=%l bytes=%z mtime_epoch=%m'
    before=$(stat -f "$fmt" "$file")
    echo "$before"
    fstat "$file" || status=1
    after=$(stat -f "$fmt" "$file")
    if [ "$before" != "$after" ]; then
        echo 'Changed during inspection; discard this sample.'
        status=1
    fi
done

# CPAN configuration is executable Perl. Never load it as root.
cd /
/usr/bin/env -i HOME=/home/cpansmoke PATH="$PATH" /usr/bin/timeout 20 \
    /usr/local/bin/perl - <<'PERL' || status=1
use strict;
use warnings;
use POSIX qw(setgid setuid);
use Fcntl qw(O_RDONLY O_NOFOLLOW O_NONBLOCK);
my ($u,$g) = (getpwnam("cpansmoke"))[2,3];
die "Invalid account\n" unless $u && $g;
if ($> == 0) {
    $) = "$g $g";
    setgid($g) == 0 or die "setgid: $!";
    setuid($u) == 0 or die "setuid: $!";
}
die "Wrong identity\n" unless $< == $u && $> == $u && !grep { $_ != $g } split / /, $);
for my $f (qw(mInpOM2ooY rG7UWqcv7z SME9uvR8lX)) {
    sysopen(my $h, "/tmp/$f", O_RDONLY|O_NOFOLLOW|O_NONBLOCK) or do { warn "$f: $!"; next };
    my @s = stat $h;
    die "$f unexpected file" unless -f _ && $s[4] == $u && $s[3] == 1;
    sysread($h, my $buf, 160) == 160 or die "$f short read";
    print "$f ", ($buf =~ /Please tell me where I can find your apache src/i ? "MATCH" : "OTHER"), "\n";
}
require CPAN;
no warnings "once";
require CPAN::HandleConfig;
# Avoid load(), which can enter first-time setup on incomplete configs.
my $source = CPAN::HandleConfig::require_myconfig_or_config()
    or die "No existing CPAN configuration\n";
sub display {
    my ($s) = @_;
    return "(unset)" unless defined $s;
    $s =~ s/[^ -~]/?/g;
    return substr($s, 0, 256);
}
print "CPAN=$CPAN::VERSION source=", display($source), "\n";
my $cfg = $CPAN::Config;
for my $key (qw(prefs_dir inactivity_timeout yaml_module)) {
    print "$key=", display($cfg->{$key}), "\n";
}
my $yaml = CPAN::_yaml_module();
print "YAML candidate=", display($yaml),
    " available=", ($CPAN::META->has_inst($yaml) ? "yes" : "no"), "\n";
my $dir = $cfg->{prefs_dir};
die "No absolute prefs_dir\n" unless defined $dir && $dir =~ m{^/};
opendir(my $dh, $dir) or die "Cannot inspect prefs_dir: $!\n";
my ($total, $unknown, $hits) = (0, 0, 0);
while (defined(my $name = readdir $dh)) {
    next if $name eq "." || $name eq "..";
    ++$total;
    my $path = "$dir/$name";
    my $fh;
    if ($name !~ /\.ya?ml\z/i || -l $path || !-f $path ||
        !sysopen($fh, $path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)) {
        ++$unknown;
        next;
    }
    my $n = sysread($fh, my $buf, 65537);
    if (!defined $n || $n > 65536 || $n != -s $fh) {
        ++$unknown;
        next;
    }
    if ($buf =~ /mod_perl/i) {
        ++$hits;
        print "literal mod_perl in ", display($name), "\n";
    }
}
print "entries=$total uninspected=$unknown literal_hits=$hits\n";
PERL
exit "$status"
