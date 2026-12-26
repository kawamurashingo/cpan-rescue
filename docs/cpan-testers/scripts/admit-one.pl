#!/usr/local/bin/perl
# VM 151 only. No sender invocation. Keep other queue writers/schedulers idle.
use strict;
use warnings;
use POSIX qw(setuid setgid);
use Fcntl qw(O_RDONLY O_NOFOLLOW O_NONBLOCK :flock);
use Digest::SHA qw(sha256_hex);
use File::Temp qw(tempfile);
use IO::Handle;

my ($mode,$digest)=@ARGV;
die "usage: admit-one.pl --check|--enqueue SHA256\n"
    unless @ARGV==2 && $mode =~ /\A--(?:check|enqueue)\z/ && $digest =~ /\A[a-f0-9]{64}\z/;
my $dist="Dist-Zilla-Plugin-Clean-0.07";
my $arch="amd64-freebsd-thread-multi";
my $os="15.1-release-p6";
my $name="pass.$dist.$arch.$os.1798257066.55348.rpt";
my $home="/home/cpansend";
my $drop="/var/cpan-sftp/drop";
umask 0077;

sub become {
    my ($u,$g)=(getpwnam(shift))[2,3];
    die "account missing\n" unless $u && $g;
    $)="$g $g";
    setgid($g)==0 && setuid($u)==0 or die "could not drop privileges\n";
    die "identity\n" if $< != $u || $> != $u || grep { $_ != $g } split / /,$);
}

sub snapshot {
    my ($path,$staged)=@_;
    sysopen(my $fh,$path,O_RDONLY|O_NOFOLLOW|O_NONBLOCK) or die "open failed\n";
    my @s=stat $fh;
    die "metadata\n" unless -f _ && $s[3]==1 && $s[7]>0 && $s[7]<=1048576;
    die "staging metadata\n" if $staged && ($s[4]!=$> || $s[7]!=73928 || ($s[2]&0077));
    my $n=sysread($fh,my $data,$s[7]+1);
    die "unstable file\n" unless defined $n && $n==$s[7] && (stat $fh)[7]==$n;
    return $data;
}

# Open untrusted staging files only as cpanpush. Never reopen them after validation.
my $pid=open(my $reader,"-|");
die "fork\n" unless defined $pid;
if (!$pid) {
    become("cpanpush");
    chdir $drop or die "drop\n";
    die "stage link\n" if -l "clean-007";
    chdir "clean-007" or die "missing staging folder\n";
    print snapshot("ready.bin",1) or die "pipe\n";
    close STDOUT or die "pipe close\n";
    exit 0;
}
become("cpansend");
chdir $home or die "home\n";
my $data="";
while (length($data)<=73928) {
    my $n=sysread($reader,my $part,73929-length($data));
    die "read\n" unless defined $n;
    last unless $n;
    $data.=$part;
}
close $reader or die "staging read failed\n";
die "digest or size mismatch\n" unless length($data)==73928 && sha256_hex($data) eq $digest;

sub subject {
    my ($head,$body)=split /\r?\nReport:/,$_[0],2;
    die "format\n" unless defined $body && length($body) && length($head)<8192;
    my @s=$head=~/^Subject:[ \t]*([^\r\n]+)/mig;
    die "subject\n" unless @s==1;
    my @v=split " ",$s[0];
    die "grade\n" unless @v==4 && $v[0]=~/\A(?:pass|fail|unknown|na)\z/i;
    return ($v[1],$s[0],$head);
}
my (undef,$line,$head)=subject($data);
die "unexpected Subject\n" unless $line eq "PASS $dist $arch $os";
my @p=$head=~/^X-Test-Reporter-Perl:[ \t]*(\S+)/mig;
die "Perl header\n" unless @p==1;
print "Staged snapshot OK: 73928 bytes, SHA256 and Subject match\n";

# Serialize other invocations of this importer only.
sysopen(my $lock,".",O_RDONLY) or die "open home\n";
flock($lock,LOCK_EX|LOCK_NB) or die "import lock busy\n";
sub audit {
    for my $dir (qw(incoming inflight sent)) {
        my @st=lstat $dir;
        die "unsafe $dir\n" unless -d _ && $st[4]==$> && !($st[2]&0077);
        opendir(my $dh,$dir) or die "cannot check $dir\n";
        my $n=0;
        while (defined(my $f=readdir $dh)) {
            next if $f eq "." || $f eq "..";
            die "HOLD: $dir not empty\n" unless $dir eq "sent";
            die "HOLD: unexpected entry\n" unless $f=~/\.rpt\z/i;
            my $raw=snapshot("$dir/$f",0);
            my ($id)=subject($raw);
            die "HOLD: duplicate candidate\n" if sha256_hex($raw) eq $digest
                || lc($id) eq lc($dist) || $f=~/\A[^.]+\.\Q$dist\E\./i;
            ++$n;
        }
        die "HOLD: sent count changed\n" if $dir eq "sent" && $n!=20;
    }
}
audit();
print "incoming=0 inflight=0 sent=20 duplicate=0\n";
if ($mode eq "--check") {
    print "CHECK PASS; no queue changes or submission\n";
    exit 0;
}
# Keep incomplete files outside the live queue. link() refuses existing names.
my ($fh,$tmp)=tempfile(".admit-XXXXXXXX",DIR=>$home,UNLINK=>1);
print {$fh} $data or die "write\n";
$fh->sync or die "sync\n";
close $fh or die "close\n";
die "copy mismatch\n" unless sha256_hex(snapshot($tmp,1)) eq $digest;
audit();
link($tmp,"incoming/$name") or die "publish refused: $!\n";
print "ENQUEUED once; no sender invoked\n";
