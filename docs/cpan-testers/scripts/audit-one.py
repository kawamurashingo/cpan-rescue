#!/usr/bin/python3
"""Read-only, non-atomic comparison of one tested file with the sender snapshot."""
import json
import re
import subprocess
import sys

SOURCE = "pass.Dist-Zilla-Plugin-Clean-0.07.amd64-freebsd-thread-multi.15.1-release-p6.1798257066.55348.rpt"
PROBE = r'''
use strict;
use warnings;
use POSIX qw(setgid setuid);
use Fcntl qw(O_RDONLY O_NOFOLLOW O_NONBLOCK);
use Digest::SHA qw(sha256_hex);
my ($user,$file,$sha,$key)=@ARGV;
my ($u,$g)=(getpwnam($user))[2,3];
die unless $u && $g;
$)="$g $g";
setgid($g)==0 && setuid($u)==0 or die;
die if $< != $u || $> != $u || grep { $_ != $g } split / /,$);
chdir "/home/$user" or die;
sub read_one {
    sysopen(my $h,shift,O_RDONLY|O_NOFOLLOW|O_NONBLOCK) or die;
    my @s=stat $h;
    die unless -f _ && $s[3]==1 && $s[7]>0 && $s[7]<=1048576;
    my $n=sysread($h,my $b,$s[7]+1);
    die unless defined $n && $n==$s[7] && (stat $h)[7]==$n;
    my ($head,$body)=split /\r?\nReport:/,$b,2;
    die unless defined $body && length($head)<8192;
    my @s1=$head=~/^Subject:[ \t]*([^\r\n]+)/mig;
    my @p=$head=~/^X-Test-Reporter-Perl:[ \t]*(\S+)/mig;
    die unless @s1==1 && @p==1;
    my @v=split " ",$s1[0];
    die unless @v==4;
    return (sha256_hex($b),sha256_hex(join(" ",@v[1..3],$p[0])),join(" ",@v),$n);
}
my $wanted="PASS Dist-Zilla-Plugin-Clean-0.07 amd64-freebsd-thread-multi 15.1-release-p6";
'''
SMOKER = r'''
die if -l "reports";
my ($a,$b,$s,$n)=read_one("reports/$file");
die unless $s eq $wanted && $n==73928;
opendir(my $d,"reports") or die;
my $count=grep { /^pass\.Dist-Zilla-Plugin-Clean-0\.07\.amd64-freebsd-thread-multi\.15\.1-release-p6\.\d+\.\d+\.rpt\z/i } readdir $d;
print "$a $b $count\n";
'''
SENDER = r'''
for my $dir (qw(inflight incoming sent)) {
    die if -l $dir;
    opendir(my $d,$dir) or die;
    my ($n,$exact,$same,$subject,$bad)=(0,0,0,0,0);
    while (defined(my $f=readdir $d)) {
        next unless $f=~/\.rpt\z/i;
        ++$n;
        my ($a,$b,$s)=eval { read_one("$dir/$f") };
        if ($@) { ++$bad; next }
        ++$exact if $a eq $sha;
        ++$same if $b eq $key;
        ++$subject if $s eq $wanted;
    }
    print "$dir $n $exact $same $subject $bad\n";
}
'''

def guest(vm, account, code, *args):
    print(f"VM {vm} read-only audit", flush=True)
    cmd = ["qm","guest","exec",str(vm),"--","/usr/local/bin/perl","-e",
           PROBE+code,account,SOURCE,*args]
    try:
        p = subprocess.run(cmd,timeout=25,capture_output=True)
        if p.returncode:
            sys.exit(f"VM {vm} qm rc={p.returncode}; stop and check QGA")
        r = json.loads(p.stdout)
        if (r.get("exited")!=1 or r.get("exitcode")!=0 or r.get("err-data")
                or r.get("out-truncated") or r.get("err-truncated")):
            sys.exit(f"VM {vm}: incomplete or invalid report probe; HOLD")
        return r["out-data"].splitlines()
    except Exception as e:
        sys.exit(f"VM {vm}: {type(e).__name__}; HOLD")

def main():
    rows=guest(152,"cpansmoke",SMOKER)
    if len(rows)!=1 or not re.fullmatch(r"[0-9a-f]{64} [0-9a-f]{64} [1-9][0-9]{0,6}",rows[0]):
        sys.exit("Invalid source snapshot; HOLD")
    sha,key,count=rows[0].split()
    print("source_subject=OK bytes=73928 local_filename_matches="+count)
    rows=guest(151,"cpansend",SENDER,sha,key)
    if len(rows)!=3:
        sys.exit("Missing queue result; HOLD")
    hold=count!="1"
    for folder,line in zip(("inflight","incoming","sent"),rows):
        if not re.fullmatch(folder+r"( [0-9]{1,7}){5}",line):
            sys.exit("Invalid queue result; HOLD")
        n,exact,same,subject,bad=map(int,line.split()[1:])
        print(f"{folder}: total={n} exact={exact} environment={same} subject={subject} unreadable={bad}")
        hold |= n!=(20 if folder=="sent" else 0) or any((exact,same,subject,bad))
    if hold:
        sys.exit("HOLD: inspect counts before proceeding; no submission")
    print("NO MATCH in local snapshot; no submission")

if __name__=="__main__":
    main()
