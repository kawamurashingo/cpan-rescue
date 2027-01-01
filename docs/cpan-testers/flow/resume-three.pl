#!/usr/local/bin/perl
# FreeBSD guest entry point. Only dispatch invokes the sender, with explicit per-file approvals.
use strict;
use warnings;
use Fcntl qw(O_RDONLY O_NOFOLLOW O_NONBLOCK :flock);
use POSIX qw(setgid setuid);
use Digest::SHA qw(sha256_hex);
use File::Temp qw(tempfile);
use IO::Handle;
my $mode=shift // "";
die "use --check or --send-three\n" unless !@ARGV && $mode =~ /\A--(?:check|send-three)\z/;
my $pin="37004a0801140b6465588792269966d9d040f5e74399fe6dfc14dfacb227f15b";
my $held="c7a903a2bbd8d2b3e923dd5bad4d5fea1ca521c1c24f0dc7cc4802e4bc266475";
my $control="c0fd3966de6a3e856c205e663a13051de48444754b8329124b877ea16fb80ac0";
my @approved=qw(
f9582b4cdab2e2e15149179987a72c5c3fa65b4b8b37f3c1ed8c3a64a3a6ad4a
eb66a4fb1ce9184fcfeab2ecd92d59ea87d3d595e525e6ed1cc7f2d1c89a09ea
14e597cb6e20c0543aae602191087e78a06bf7e66e9b947d10e18271559631e3
);
my @names=qw(match-simple-XS-0.002 multidimensional-0.014 mb-0.67);
my $manifest="a5bcc900140c48441300a4939beded59a6bafb6cc32150d1da0555084e87907e";
my @all=($control,$held,@approved);
die "manifest\n" unless sha256_hex(join("",map { "$_\n" } sort @all)) eq $manifest;
%ENV=(PATH=>"/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin",HOME=>"/",LC_ALL=>"C");
chdir "/" or die "cwd\n";
my $sender="/home/cpansend";
my $export="/var/cpan-sftp/export";
my $drop="/var/cpan-sftp/drop";
my $platform="amd64-freebsd-thread-multi 15.1-release-p6";
my $cap=262144;
my $batch=5;
my $hex=qr/[a-f0-9]{64}/;
umask 0077;
$|=1;

sub become {
    my ($u,$g)=(getpwnam(shift))[2,3];
    die "account missing\n" unless $u && $g;
    $)="$g $g";
    setgid($g)==0 && setuid($u)==0 or die "drop privileges\n";
    die "identity\n" if $< != $u || $> != $u || grep { $_ != $g } split / /,$);
}
sub lockdir {
    my ($d)=@_;
    die "unsafe directory\n" unless !-l $d && -d $d && -o $d;
    sysopen(my $h,$d,O_RDONLY|O_NOFOLLOW) or die "directory open\n";
    flock($h,LOCK_EX|LOCK_NB) or die "busy\n";
    return $h;
}
sub entries {
    my ($d)=@_;
    die "unexpected link\n" if -l $d;
    opendir(my $dh,$d) or die "directory unreadable\n";
    my @list=sort grep { $_ ne "." && $_ ne ".." } readdir $dh;
    return @list;
}
sub readfile {
    my ($file,$max,$owned)=@_;
    sysopen(my $fh,$file,O_RDONLY|O_NOFOLLOW|O_NONBLOCK) or die "open\n";
    my @s=stat $fh;
    die "metadata\n" unless @s && -f _ && $s[3]==1 && $s[7]>0 && $s[7]<=$max;
    die "owner\n" if $owned && $s[4]!=$>;
    my $n=sysread($fh,my $data,$s[7]+1);
    my @after=stat $fh;
    die "unstable\n" unless defined $n && $n==$s[7] && $after[7]==$n && $after[9]==$s[9];
    return $data;
}
sub parse {
    my ($data,$candidate)=@_;
    my ($head,$body)=split /\r?\nReport:/,$data,2;
    die "format\n" unless defined $body && length($body) && length($head)<8192;
    my @s=$head=~/^Subject:[ \t]*([^\r\n]+)/mig;
    die "subject\n" unless @s==1;
    my @f=split " ",$s[0];
    die "subject fields\n" unless @f==4 && $f[0]=~/\A(?:PASS|FAIL|NA|UNKNOWN)\z/i;
    if ($candidate) {
        my @p=$head=~/^X-Test-Reporter-Perl:[ \t]*(\S+)/mig;
        die "policy\n" unless @p==1 && $f[1]=~/\A[A-Za-z0-9][A-Za-z0-9.+_-]{0,149}\z/
            && lc($f[1]) ne "file-marker-0.14" && $s[0] eq "PASS $f[1] $platform";
    }
    return (sha256_hex(lc($f[1])),sha256_hex($data),$f[1]);
}
sub history {
    my $h=shift ? undef : lockdir($sender);
    chdir $sender or die "home\n";
    my %seen;
    for my $d (qw(incoming inflight sent)) {
        my @files=entries($d);
        die "HOLD: $d not empty\n" if $d ne "sent" && @files;
        for my $n (@files) {
            die "unexpected sent entry\n" unless $n =~ /\.rpt\z/i;
            my ($key)=parse(readfile("$d/$n",1048576,0),0);
            $seen{$key}=1;
        }
        print STDERR "$d=".scalar(@files)."\n";
    }
    die "HOLD: missing confirmed sent history\n" unless $seen{sha256_hex("dist-zilla-plugin-clean-0.07")};
    return \%seen;
}
sub worker {
    my ($f)=@_;
    my $pid=open(my $pipe,"-|");
    die "fork\n" unless defined $pid;
    if (!$pid) { $f->(); close STDOUT or die; exit 0 }
    return $pipe;
}
sub finished {
    my ($pipe)=@_;
    close $pipe or die "worker failed; ignore partial results\n";
}
sub disk {
    my ($dir)=@_;
    open(my $df,"-|","/bin/df","-Pk",$dir) or die "df\n";
    my @rows=<$df>;
    close $df or die "df failed\n";
    my @v=split " ",$rows[-1];
    die "df format\n" unless @v>=6 && $v[3]=~/^\d+$/ && $v[4]=~/^(\d+)%$/;
    my $pct=$1;
    print STDERR "disk_used=$pct% free_KiB=$v[3]\n";
    die "HOLD: disk threshold\n" if $pct>=85 || $v[3]<2097152;
}

sub verify_hold {
    my ($seen)=@_;
    my $key=sha256_hex("meta-0.015");
    my $dir=".relay-attempt-$key";
    my @st=lstat $dir;
    die "missing hold guard\n" unless @st && -d _ && $st[4]==$> && ($st[2]&0777)==0700;
    my ($id,$sum)=parse(readfile("$dir/uncertain.rpt",$cap,1),1);
    die "hold changed\n" unless $id eq $key && $sum eq $held && !$seen->{$key};
    die "sender changed\n" unless sha256_hex(readfile("send-batch.pl",1496,1)) eq $pin;
}
sub preflight {
    my $pipe=worker(sub {
        become("cpanpush");
        for my $i (0..2) {
            my $k=sha256_hex(lc $names[$i]);
            my $s=$approved[$i];
            my ($id,$sum)=parse(readfile("$drop/$k-$s.ready",$cap,1),1);
            die "staged copy changed\n" unless $id eq $k && $s eq $sum;
        }
    });
    finished($pipe);
    become("cpansend");
    my $lock=lockdir($sender);
    my $seen=history(1);
    verify_hold($seen);
    my @done=entries("sent");
    die "archive count changed\n" unless @done==37 && keys(%$seen)==37;
    my $ok=0;
    for my $file (@done) {
        my ($id,$sum)=parse(readfile("sent/$file",1048576,0),0);
        ++$ok if $id eq sha256_hex("meta-0.016") && $sum eq $control;
    }
    die "control missing\n" unless $ok==1;
    for my $name (@names) {
        my $k=sha256_hex(lc $name);
        die "already attempted\n" if $seen->{$k} || lstat ".relay-attempt-$k";
    }
    print "control=OK hold=OK unattempted=3 submitted=0\n";
}
sub dispatch {
    my ($once)=@_;
    my %allow=($once=>1);
    my $pipe=worker(sub {
        become("cpanpush");
        for my $file (entries($drop)) {
            next unless $file =~ /\A($hex)-($hex)\.ready\z/;
            my ($k,$s)=($1,$2);
            next unless $allow{$s};
            my $bytes=readfile("$drop/$file",$cap,1);
            my ($id,$sha)=parse($bytes,1);
            die "mismatch\n" unless $id eq $k && $sha eq $s;
            print length($bytes)."\n",$bytes or die;
        }
    });
    become("cpansend");
    $ENV{HOME}=$sender;
    $ENV{USER}=$ENV{LOGNAME}="cpansend";
    disk($sender);
    my $lock=lockdir($sender);
    my $seen=history(1);
    verify_hold($seen);
    my ($data,$key,$digest,$dist);
    while (my $line=<$pipe>) {
        die "length\n" unless $line =~ /\A([0-9]{1,6})\n\z/;
        my $size=$1;
        die "size\n" unless $size>0 && $size<=$cap;
        my $n=read($pipe,my $bytes,$size);
        die "partial\n" unless defined $n && $n==$size;
        my ($k,$s,$d)=parse($bytes,1);
        die "not approved\n" unless $allow{$s};
        next if defined $data || $seen->{$k};
        ($data,$key,$digest,$dist)=($bytes,$k,$s,$d);
    }
    finished($pipe);
    unless (defined $data) { die "HOLD: missing or previously sent\n" if defined $once; print "No new approved report\n"; return }
    my $send="$sender/send-batch.pl";
    my @s=lstat $send;
    die "sender metadata\n" unless @s && -f _ && $s[4]==$> && ($s[2]&0777)==0700 && $s[7]==1496;
    if (defined $once) {
        die "HOLD: sender changed\n" unless sha256_hex(readfile($send,1496,1)) eq $pin;
        print "Dispatching $dist\n";
    }
    my $name="pass.$dist.amd64-freebsd-thread-multi.15.1-release-p6.".time.".$$.rpt";
    my $mark=".relay-attempt-$key";
    my ($fh,$tmp)=tempfile(".verified-XXXXXXXX",DIR=>$sender,UNLINK=>1);
    print {$fh} $data or die "write\n";
    $fh->sync or die "sync\n";
    close $fh or die "close\n";
    die "snapshot\n" unless sha256_hex(readfile($tmp,$cap,1)) eq $digest;
    die "history changed\n" if history(1)->{$key};
    mkdir $mark,0700 or die "HOLD: unresolved previous attempt\n";
    link($tmp,"incoming/$name") or die "HOLD: admission failed\n";
    unlink $tmp or die "HOLD: temp cleanup\n";
    my @q=entries("incoming");
    die "HOLD: queue changed\n" if @q!=1 || $q[0] ne $name || scalar(entries("inflight"));
    my $rc=system("/usr/local/bin/perl",$send);
    die "HOLD: check sender manually, no retry\n" unless $rc==0 && history(1)->{$key}
        && sha256_hex(readfile("sent/$name",$cap,1)) eq $digest;
    print "Local sent copy verified; public listing unconfirmed\n";
}


my $check=fork();
die "fork\n" unless defined $check;
if (!$check) { preflight(); exit 0 }
die "HOLD: check failed\n" unless waitpid($check,0)==$check && $?==0;
exit if $mode eq "--check";
my $n=0;
for my $digest (@approved) {
    my $pid=fork();
    die "fork\n" unless defined $pid;
    if (!$pid) { dispatch($digest); exit 0 }
    die "HOLD: inspect queues, do not retry\n" unless waitpid($pid,0)==$pid && $?==0;
    ++$n;
    print "Verified $n/3\n";
}
