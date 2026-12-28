#!/usr/local/bin/perl
# VM 151 only. Preserve the existing attempt guard. No sender or network calls.
use strict;
use warnings;
use POSIX qw(setgid setuid);
use Fcntl qw(:flock O_RDONLY O_NOFOLLOW O_NONBLOCK);
use Digest::SHA qw(sha256_hex);
my $mode=shift // "";
die "use --check or --isolate\n" if @ARGV || $mode !~ /\A--(?:check|isolate)\z/;
my $target="c7a903a2bbd8d2b3e923dd5bad4d5fea1ca521c1c24f0dc7cc4802e4bc266475";
my $control="c0fd3966de6a3e856c205e663a13051de48444754b8329124b877ea16fb80ac0";
my $prefix="pass.meta-0.015.amd64-freebsd-thread-multi.15.1-release-p6";
my $mark=".relay-attempt-".sha256_hex("meta-0.015");
my $home="/home/cpansend";
umask 0077;
my ($u,$g)=(getpwnam("cpansend"))[2,3];
die "account\n" unless $u && $g;
$)="$g $g";
setgid($g)==0 && setuid($u)==0 or die "drop privileges\n";
die "identity\n" if $< != $u || $> != $u || grep { $_ != $g } split / /,$);
chdir $home or die "home\n";
sysopen(my $lock,".",O_RDONLY|O_NOFOLLOW) or die "open home\n";
flock($lock,LOCK_EX|LOCK_NB) or die "busy\n";
for my $d ($home,"incoming","inflight","sent",$mark) {
    my @s=lstat $d;
    die "unsafe or missing directory: $d\n" unless @s && -d _ && $s[4]==$> && !($s[2]&0022);
    die "guard permissions\n" if $d eq $mark && ($s[2]&0777)!=0700;
}
sub files {
    opendir(my $dh,shift) or die "directory\n";
    return sort grep { $_ ne "." && $_ ne ".." } readdir $dh;
}
sub report {
    my ($path)=@_;
    sysopen(my $h,$path,O_RDONLY|O_NOFOLLOW|O_NONBLOCK) or die "open\n";
    my @s=stat $h;
    die "unsafe report\n" unless @s && -f _ && $s[4]==$> && $s[3]==1 && $s[7]>0 && $s[7]<=1048576;
    my $n=sysread($h,my $raw,$s[7]+1);
    die "short read\n" unless defined $n && $n==$s[7];
    my ($head,$body)=split /\r?\nReport:/,$raw,2;
    my @subj=$head=~/^Subject:[ \t]*([^\r\n]+)/mig;
    die "subject\n" unless defined $body && @subj==1;
    my @fields=split " ",$subj[0];
    die "invalid report\n" unless @fields==4;
    return (lc($fields[1]),sha256_hex($raw),"$s[0]:$s[1]");
}
my @in=files("incoming");
my @busy=files("inflight");
my @sent=files("sent");
my @guard=files($mark);
print "incoming=".scalar(@in)." inflight=".scalar(@busy)." sent=".scalar(@sent)."\n";
die "unexpected queue state\n" unless !@in && @busy==1 && $busy[0] =~ /\A\Q$prefix\E\.[0-9]+\.[0-9]+\.rpt\z/ && @sent==37 && !@guard;
my %seen;
for my $file (@sent) {
    die "unexpected archive\n" unless $file =~ /\.rpt\z/;
    my ($id,$hash)=report("sent/$file");
    die "duplicate or already archived\n" if exists $seen{$id} || $id eq "meta-0.015";
    $seen{$id}=$hash;
}
die "missing control\n" unless ($seen{"meta-0.016"} // "") eq $control;
my $src="inflight/$busy[0]";
my ($id,$sha,$inode)=report($src);
die "unexpected inflight\n" unless $id eq "meta-0.015" && $sha eq $target;
print "control=OK inflight_digest=OK attempt_guard=OK\n";
if ($mode eq "--check") {
    print "CHECK PASS moved=0 submitted=0\n";
    exit;
}
my $dest="$mark/uncertain.rpt";
die "destination exists\n" if lstat $dest;
rename($src,$dest) or die "isolation failed: $!\n";
my (undef,$after,$node)=report($dest);
die "inspect manually\n" unless $after eq $target && $inode eq $node && !lstat($src);
print "ISOLATED meta-0.015 sent=37 submitted=0 guard=preserved\n";
print "Still pending in relay and audit. Never retry on absence alone.\n";
