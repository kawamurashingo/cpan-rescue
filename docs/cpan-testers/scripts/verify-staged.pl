#!/usr/local/bin/perl
# Local VM 151 inspection. No queue writes or sender invocations.
use strict;
use warnings;
use POSIX qw(setuid setgid);
use Fcntl qw(O_RDONLY O_NOFOLLOW O_NONBLOCK);
use Digest::SHA qw(sha256_hex);
my $expected=shift // "";
die "expected PVE digest required\n" unless $expected =~ /\A[a-f0-9]{64}\z/ && !@ARGV;
my ($u,$g)=(getpwnam("cpanpush"))[2,3];
die "account\n" unless $u && $g;
$)="$g $g";
setgid($g)==0 && setuid($u)==0 or die "drop failed\n";
die "identity\n" if $< != $u || $> != $u || grep { $_ != $g } split / /,$);
chdir "/var/cpan-sftp/drop" or die "drop\n";
die "stage\n" if -l "clean-007";
chdir "clean-007" or die "missing stage\n";
sysopen(my $fh,"ready.bin",O_RDONLY|O_NOFOLLOW|O_NONBLOCK) or die "missing ready.bin\n";
my @s=stat $fh;
die "metadata\n" unless -f _ && $s[3]==1 && $s[4]==$u && $s[7]==73928 && !($s[2]&0077);
my $n=sysread($fh,my $body,73929);
die "digest mismatch\n" unless defined $n && $n==73928 && sha256_hex($body) eq $expected;
my ($head,$text)=split /\r?\nReport:/,$body,2;
die "format\n" unless defined $text && length($text) && length($head)<8192;
my @subjects=$head=~/^Subject:[ \t]*([^\r\n]+)/mig;
my @perl=$head=~/^X-Test-Reporter-Perl:[ \t]*(\S+)/mig;
die "headers\n" unless @subjects==1 && @perl==1;
die "unexpected subject\n" unless $subjects[0] eq "PASS Dist-Zilla-Plugin-Clean-0.07 amd64-freebsd-thread-multi 15.1-release-p6";
print "STAGED COPY VERIFIED: 73928 bytes; digest and Subject OK; no submission\n";
