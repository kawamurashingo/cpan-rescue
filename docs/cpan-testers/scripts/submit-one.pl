#!/usr/local/bin/perl
# VM 151. Run only with other queue writers and scheduled senders idle.
use strict;
use warnings;
use Fcntl qw(O_RDONLY O_NOFOLLOW O_NONBLOCK :flock);
use Digest::SHA qw(sha256_hex);
use POSIX qw(setgid setuid);

my ($mode,$expected)=@ARGV;
die "usage: submit-one.pl --check|--send-once SHA256\n"
    unless @ARGV==2 && $mode =~ /\A--(?:check|send-once)\z/
    && $expected =~ /\A[a-f0-9]{64}\z/;
my $home="/home/cpansend";
my $dist="Dist-Zilla-Plugin-Clean-0.07";
my $arch="amd64-freebsd-thread-multi";
my $os="15.1-release-p6";
my $name="pass.$dist.$arch.$os.1798257066.55348.rpt";
my $marker=".attempt-clean-007";
my $sender="$home/send-batch.pl";
my ($uid,$gid)=(getpwnam("cpansend"))[2,3];
die "account\n" unless $uid && $gid;
if ($>==0) {
    $)="$gid $gid";
    setgid($gid)==0 && setuid($uid)==0 or die "drop privileges\n";
}
die "identity\n" if $< != $uid || $> != $uid || grep { $_ != $gid } split / /,$);
$ENV{HOME}=$home;
$ENV{USER}=$ENV{LOGNAME}="cpansend";
umask 0077;
chdir $home or die "home\n";
sysopen(my $lock,".",O_RDONLY) or die "lock open\n";
flock($lock,LOCK_EX|LOCK_NB) or die "busy\n";
$|=1;

sub queue {
    my ($dir)=@_;
    my @s=lstat $dir;
    die "unsafe $dir\n" unless @s && -d _ && $s[4]==$uid && !($s[2]&0077);
    opendir(my $dh,$dir) or die "opendir\n";
    return grep { $_ ne "." && $_ ne ".." } readdir $dh;
}
sub report {
    my ($path,$target)=@_;
    sysopen(my $fh,$path,O_RDONLY|O_NONBLOCK|O_NOFOLLOW) or die "report open\n";
    my @s=stat $fh;
    die "report metadata\n" unless @s && -f _ && $s[3]==1 && $s[7]>0 && $s[7]<=1048576;
    die "target metadata\n" if $target && ($s[4]!=$uid || $s[7]!=73928 || ($s[2]&0777)!=0600);
    my $n=sysread($fh,my $buf,$s[7]+1);
    die "unstable\n" unless defined $n && $n==$s[7] && (stat $fh)[7]==$n;
    my ($head,$body)=split /\r?\nReport:/,$buf,2;
    die "format\n" unless defined $body && length($body) && length($head)<8192;
    my @subjects=$head=~/^Subject:[ \t]*([^\r\n]+)/mig;
    die "subject\n" unless @subjects==1;
    my @fields=split " ",$subjects[0];
    die "fields\n" unless @fields==4;
    my $sha=sha256_hex($buf);
    if ($target) {
        die "target mismatch\n" unless $sha eq $expected && $subjects[0] eq "PASS $dist $arch $os";
    } else {
        die "possible duplicate\n" if lc($fields[1]) eq lc($dist) || $sha eq $expected;
    }
}
sub counts {
    my @in=queue("incoming");
    my @flight=queue("inflight");
    my @sent=queue("sent");
    print "incoming=",scalar @in," inflight=",scalar @flight," sent=",scalar @sent,"\n";
    return (\@in,\@flight,\@sent);
}
my ($in,$flight,$sent)=counts();
die "HOLD: previous attempt\n" if -e $marker || -l $marker;
die "HOLD: queue changed\n" unless @$in==1 && $in->[0] eq $name && !@$flight && @$sent==20;
for my $f (@$sent) {
    die "HOLD: sent entry\n" if $f !~ /\.rpt\z/i || $f =~ /\A[^.]+\.\Q$dist\E\./i;
    report("sent/$f",0);
}
my @s=lstat $sender;
die "HOLD: unexpected sender\n" unless @s && -f _ && $s[4]==$uid && ($s[2]&0777)==0700 && $s[7]==1496;
report("incoming/$name",1);
print "PASS verified; 73928 bytes, digest OK, duplicate=0\n";
exit 0 if $mode eq "--check";
# Persistent marker intentionally survives all outcomes, including interruption.
mkdir $marker,0700 or die "HOLD: cannot reserve attempt\n";
my @now=queue("incoming");
die "HOLD: changed before invocation\n" unless @now==1 && $now[0] eq $name && !scalar(queue("inflight"));
print "Invoking existing sender once. Do not retry if interrupted.\n";
my $status=system("/usr/local/bin/perl",$sender);
print "sender_wait_status=$status\n";
($in,$flight,$sent)=counts();
die "HOLD: inspect without retrying\n" unless $status==0 && !@$in && !@$flight && @$sent==21;
report("sent/$name",1);
print "LOCAL SENT VERIFIED; public listing unconfirmed\n";
