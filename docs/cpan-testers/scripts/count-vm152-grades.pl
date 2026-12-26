#!/usr/local/bin/perl
# Run as root inside VM 152. Drop privileges before accessing the report directory.
# Snapshot only. No report data is printed or submitted.
use strict;
use POSIX qw(setgid setuid);
use Fcntl qw(O_RDONLY O_NOFOLLOW O_NONBLOCK);
my ($u,$g)=(getpwnam("cpansmoke"))[2,3];
die unless $u && $g;
$)="$g $g";
setgid($g)==0 && setuid($u)==0 or die "$!";
die if $< != $u || $> != $u || grep { $_ != $g } split / /,$);
chdir "/home/cpansmoke/reports" or die "$!";
opendir(my $d,".") or die "$!";
my (%n,%s);
my ($total,$diff)=(0,0);
while (my $f=readdir $d) {
    next unless $f =~ /\.rpt\z/ && !-l $f && -f $f;
    ++$total;
    my $a=$f =~ /^(pass|fail|unknown|na)\./i ? uc($1) : "OTHER";
    my $b="UNREAD";
    if (sysopen(my $h,$f,O_RDONLY|O_NOFOLLOW|O_NONBLOCK)) {
        if (sysread($h,my $buf,8192)) {
            $buf =~ s/\r?\n\r?\n.*//s;
            $b=$buf =~ /^Subject:[ \t]*(PASS|FAIL|UNKNOWN|NA)\b/im ? uc($1) : "OTHER";
        }
    }
    ++$n{$a}; ++$s{$b};
    ++$diff if $a ne $b;
}
print "total=$total different=$diff\n";
for my $k (qw(PASS FAIL UNKNOWN NA OTHER UNREAD)) {
    printf "%s name=%d subject=%d\n",$k,$n{$k}||0,$s{$k}||0;
}
