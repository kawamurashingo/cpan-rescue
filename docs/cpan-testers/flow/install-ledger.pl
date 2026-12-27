#!/usr/local/bin/perl
# FreeBSD sender VM: install only the ledger schedule, never dispatch.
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
my $job="/etc/cron.d/cpan-ledger";
my $dest="/usr/local/libexec/cpan-relay.pl";
my $pin="5c6c1f281c225ff5f6053726a1cbf8de1ae3edc86bc276dabfe0ed26e630e7db";
my $url="https://raw.githubusercontent.com/kawamurashingo/cpan-rescue/161b18f1b9b0c059f4729ee5d208dfb14e077553/docs/cpan-testers/flow/guest.pl";
my $cron=<<'CRON';
# VM 151: refresh sent.v1 only
SHELL=/bin/sh
PATH=/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin
0,15,30,45 * * * * root out=$(/usr/bin/timeout 120 /usr/local/bin/perl /usr/local/libexec/cpan-relay.pl ledger 2>&1); rc=$?; /usr/bin/logger -p user.notice -t cpan-ledger "rc=$rc $out"; if [ "$rc" -ne 0 ]; then echo "cpan-ledger rc=$rc $out" >&2; exit "$rc"; fi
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
    my ($h,$tmp)=tempfile(".ledger-XXXXXXXX",DIR=>$dir,UNLINK=>1);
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
    print "Removed ledger schedule only.\n";
    exit;
}
trusted($_) for qw(/usr /usr/local /usr/local/libexec /root);
die "wrong VM\n" unless getpwnam("cpanpush") && getpwnam("cpansend") && -d "/var/cpan-sftp/drop" && -d "/home/cpansend/sent";
die "existing ledger job\n" if lstat $job;
die "cron inactive\n" if system("/usr/sbin/service","cron","onestatus");
for (qw(/usr/bin/timeout /usr/bin/logger /usr/bin/fetch /usr/local/bin/perl)) {
    die "missing $_\n" unless -x $_;
}
for my $path ("/etc/crontab",glob("/etc/cron.d/*"),glob("/usr/local/etc/cron.d/*"),"/var/cron/tabs/root","/var/cron/tabs/cpansend") {
    next unless -f $path;
    open my $fh,"<",$path or die "cannot inspect $path: $!";
    while (<$fh>) {
        next if /^\s*#/;
        die "check conflicting job in $path\n" if /cpan-relay|cpan-ledger|guest\.pl\s+(?:ledger|dispatch|pilot)|send-batch\.pl/i;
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
my $dir=tempdir("ledger-check-XXXXXXXX",DIR=>"/root",CLEANUP=>1);
my $test="$dir/guest.pl";
publish($test,$data,0700);
die "history check failed\n" if system("/usr/bin/timeout","120","/usr/local/bin/perl",$test,"history");
print "Preflight OK. No submission.\n";
exit if $mode eq "--check";
publish($dest,$data,0700) unless $present;
die "ledger refresh failed; schedule not installed\n" if system("/usr/bin/timeout","120","/usr/local/bin/perl",$dest,"ledger");
publish($job,$cron,0600);
print "Installed ledger at minutes 00,15,30,45. No dispatch.\n";
