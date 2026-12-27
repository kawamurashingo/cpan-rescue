#!/usr/local/bin/perl
# FreeBSD sender VM: install only the audit schedule, never dispatch.
use strict;
use warnings;
use Digest::SHA qw(sha256_hex);
use File::Temp qw(tempfile tempdir);
use IO::Handle;
my $mode=shift // "";
die "use --check, --install or --disable\n" unless !@ARGV && $mode =~ /\A--(?:check|install|disable)\z/;
die "FreeBSD root only\n" unless $^O eq "freebsd" && $<==0 && $>==0;
umask 0077;
chdir "/" or die "$!";
%ENV=(PATH=>"/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin",HOME=>"/root",LC_ALL=>"C");
my $job="/etc/cron.d/cpan-audit";
my $dest="/usr/local/libexec/cpan-audit.pl";
my $pin="02894cd468cdc716b64108358ffc3b61ab8c945805142923e9f39083f9a6af36";
my $url="https://raw.githubusercontent.com/kawamurashingo/cpan-rescue/664f89148e87db78bf162e9d0a9185ecbf775bd1/docs/cpan-testers/flow/guest.pl";
my $cron=<<'CRON';
# VM 151: count private hints without approval or submission
SHELL=/bin/sh
PATH=/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin
12,27,42,57 * * * * root out=$(/usr/bin/timeout 120 /usr/local/bin/perl /usr/local/libexec/cpan-audit.pl audit 2>&1); rc=$?; /usr/bin/logger -p user.notice -t cpan-audit "rc=$rc $out"; if [ "$rc" -ne 0 ]; then echo "cpan-audit rc=$rc $out" >&2; exit "$rc"; fi
CRON

sub trusted {
    my ($path)=@_;
    my @s=lstat $path;
    die "unsafe directory $path\n" unless @s && -d _ && !$s[4] && !($s[2]&0022);
}
sub existing {
    my ($path)=@_;
    my @s=lstat $path;
    die "unsafe file $path\n" unless @s && -f _ && !$s[4] && !($s[2]&0022) && $s[7]<65536;
    open my $h,"<",$path or die "read $path: $!";
    local $/;
    return scalar <$h>;
}
sub publish {
    my ($path,$bytes,$perm)=@_;
    my ($dir)=$path =~ m{^(.+)/[^/]+$};
    my ($h,$tmp)=tempfile(".audit-XXXXXXXX",DIR=>$dir,UNLINK=>1);
    print {$h} $bytes or die "write: $!";
    $h->sync or die "sync: $!";
    close $h or die "close: $!";
    chmod $perm,$tmp or die "chmod: $!";
    link $tmp,$path or die "cannot install $path: $!";
    unlink $tmp or die "temporary file: $!";
}
trusted($_) for qw(/etc /etc/cron.d);
if ($mode eq "--disable") {
    die "not this managed schedule\n" unless existing($job) eq $cron;
    unlink $job or die "$!";
    print "Removed audit schedule only.\n";
    exit;
}
trusted($_) for qw(/usr /usr/local /usr/local/libexec /root);
die "wrong VM\n" unless getpwnam("cpanpush") && getpwnam("cpansend") && -d "/var/cpan-sftp/drop" && -d "/home/cpansend/sent";
die "existing audit job\n" if lstat $job;
die "cron inactive\n" if system("/usr/sbin/service","cron","onestatus");
for (qw(/usr/bin/timeout /usr/bin/logger /usr/bin/fetch /usr/local/bin/perl)) {
    die "missing $_\n" unless -x $_;
}
for my $path ("/etc/crontab",glob("/etc/cron.d/*"),glob("/usr/local/etc/cron.d/*"),"/var/cron/tabs/root","/var/cron/tabs/cpansend") {
    next unless -f $path;
    open my $fh,"<",$path or die "cannot inspect $path: $!";
    while (<$fh>) {
        next if /^\s*#/;
        die "check conflicting job in $path\n" if /cpan-audit|cpan-relay\.pl\s+(?:audit|dispatch|pilot)|guest\.pl\s+(?:audit|dispatch|pilot)|send-batch\.pl/i;
    }
}
my $present=lstat $dest;
my $data;
if ($present) {
    $data=existing($dest);
} else {
    open my $fetch,"-|","/usr/bin/fetch","-q","-T","30","-o","-",$url or die "fetch: $!";
    { local $/; $data=<$fetch> }
    close $fetch or die "download failed\n";
}
die "guest digest mismatch\n" unless defined $data && sha256_hex($data) eq $pin;
my $dir=tempdir("audit-check-XXXXXXXX",DIR=>"/root",CLEANUP=>1);
my $test="$dir/guest.pl";
publish($test,$data,0700);
die "audit check failed\n" if system("/usr/bin/timeout","120","/usr/local/bin/perl",$test,"audit");
print "Preflight OK. No submission.\n";
exit if $mode eq "--check";
publish($dest,$data,0700) unless $present;
publish($job,$cron,0600);
print "Installed audit at minutes 12,27,42,57. No dispatch.\n";
