#!/usr/local/bin/perl
# Offline VM 151 console check. Never import a report or call the sender.
use strict;
use warnings;
use POSIX qw(setgid setuid);
use Fcntl qw(O_RDONLY O_NOFOLLOW O_NONBLOCK);
my $target = "Dist-Zilla-Plugin-Clean-0.07";
my ($u,$g) = (getpwnam("cpansend"))[2,3];
die "missing account\n" unless $u && $g;
if ($> == 0) {
    $) = "$g $g";
    setgid($g)==0 && setuid($u)==0 or die "drop failed\n";
}
die "identity\n" if $< != $u || $> != $u || grep { $_ != $g } split / /,$);
chdir "/home/cpansend" or die "home\n";
sub distribution {
    sysopen(my $fh,shift,O_RDONLY|O_NOFOLLOW|O_NONBLOCK) or die;
    my @st = stat $fh;
    die unless -f _ && $st[3]==1 && $st[7]>0 && $st[7]<=1048576;
    my $n = sysread($fh,my $data,$st[7]+1);
    die unless defined $n && $n==$st[7] && (stat $fh)[7]==$n;
    my ($head,$body)=split /\r?\nReport:/,$data,2;
    die unless defined $body && length($head)<8192;
    my @subjects=$head=~/^Subject:[ \t]*([^\r\n]+)/mig;
    die unless @subjects==1;
    my @v=split " ",$subjects[0];
    die unless @v==4 && $v[0]=~/\A(?:pass|fail|na|unknown)\z/i;
    return $v[1];
}
my $hold=0;
for my $dir (qw(incoming inflight sent)) {
    die "invalid directory\n" if -l $dir;
    opendir(my $dh,$dir) or die "cannot read $dir\n";
    my ($total,$name,$subject,$bad)=(0,0,0,0);
    while (defined(my $file=readdir $dh)) {
        next if $file eq "." || $file eq "..";
        if ($file !~ /\.rpt\z/i) { ++$bad; next }
        ++$total;
        ++$name if $file =~ /\A[^.]+\.\Q$target\E\./i;
        my $dist=eval { distribution("$dir/$file") };
        if ($@) { ++$bad; next }
        ++$subject if lc($dist) eq lc($target);
    }
    print "$dir total=$total filename=$name subject=$subject unverified=$bad\n";
    $hold=1 if $total!=($dir eq "sent" ? 20 : 0) || $name || $subject || $bad;
}
print $hold ? "HOLD\n" : "NO LOCAL DISTRIBUTION MATCH; no submission\n";
exit($hold ? 1 : 0);
