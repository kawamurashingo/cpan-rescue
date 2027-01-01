#!/usr/local/bin/perl
# FreeBSD guest entry point. Only dispatch invokes the sender, with explicit per-file approvals.
use strict;
use warnings;
use Fcntl qw(O_RDONLY O_NOFOLLOW O_NONBLOCK :flock);
use POSIX qw(setgid setuid);
use Digest::SHA qw(sha256_hex);
use File::Temp qw(tempfile);
use IO::Handle;
my ($mode,$manifest)=@ARGV;
die "usage: guest.pl inventory|catalog|publish|export-check|export-proof|publish-limited|history|ledger|review|reconcile|triage|preview-new|audit|inspect|dispatch or classify|focus|classify-new|focus-new|pilot|pilot-new|check-new|retire-public-check|retire-public|retire-check|retire MANIFEST_SHA256\n"
    unless (@ARGV==2 && ($mode eq "classify" || $mode eq "focus" || $mode eq "classify-new" || $mode eq "focus-new" || $mode eq "pilot" || $mode eq "pilot-new" || $mode eq "check-new" || $mode eq "retire-public-check" || $mode eq "retire-public" || $mode eq "retire-check" || $mode eq "retire") && $manifest =~ /\A[a-f0-9]{64}\z/)
        || @ARGV==1 && $mode =~ /\A(?:inventory|catalog|publish|export-check|export-proof|publish-limited|history|ledger|review|reconcile|triage|preview-new|audit|inspect|dispatch)\z/;
my $smoke="/home/cpansmoke/reports";
my $sender="/home/cpansend";
my $export="/var/cpan-sftp/export";
my $drop="/var/cpan-sftp/drop";
my $platform="amd64-freebsd-thread-multi 15.1-release-p6";
my $cap=262144;
my $batch=5;
my $export_cap=15; # active blobs only. Private archives take additional disk space.
my $budget=$mode eq "publish" ? $batch : 0;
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
sub save {
    my ($dir,$file,$data,$group,$replace)=@_;
    my ($h,$tmp)=tempfile(".pending-XXXXXXXX",DIR=>$dir,UNLINK=>0);
    eval {
        print {$h} $data or die "write\n";
        $h->sync or die "sync\n";
        close $h or die "close\n";
        if (defined $group) {
            chown(0,$group,$tmp)==1 or die "group\n";
            chmod(0640,$tmp)==1 or die "mode\n";
        }
        if ($replace) { rename($tmp,"$dir/$file") or die "publish index\n" }
        else { link($tmp,"$dir/$file") or die "publish blob\n"; unlink($tmp) or die "unlink\n" }
        1;
    } or do { my $e=$@; unlink $tmp; die $e };
}
sub inventory {
    my ($out,$known,$skip)=@_;
    become("cpansmoke");
    chdir $smoke or die "reports\n";
    my (%seen,$total,$other,$hold,$dups,$published);
    ($total,$other,$hold,$dups,$published)=(0,0,0,0,0);
    for my $n (reverse entries(".")) {
        next unless $n =~ /\.rpt\z/i;
        ++$total;
        if ($n !~ /^pass\./i) { ++$other; next }
        my @st=lstat $n;
        if (!@st || !-f _ || time-$st[9]<300) { ++$hold; next }
        my $data;
        my ($key,$sha,$dist)=eval {
            $data=readfile($n,$cap,1);
            parse($data,1)
        };
        if ($@ || $n !~ /\Apass\.\Q$dist\E\.amd64-freebsd-thread-multi\.15\.1-release-p6\.[0-9]+\.[0-9]+\.rpt\z/) {
            ++$hold; next;
        }
        if ($seen{$key}++) { ++$dups; next }
        if ($out) {
            my $size=0;
            if (!$skip->{$key} && $published<$budget && !$known->{$sha}) {
                $size=length($data);
                ++$published;
            }
            print "$key $sha $size\n" or die;
            print $data or die if $size;
        }
    }
    my $unique=scalar keys %seen;
    print STDERR "reports=$total nonpass=$other held=$hold duplicates=$dups unique=$unique\n";
    die "no eligible reports\n" unless $unique;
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
# Only an operator-owned list of exact reviewed digests can allow a submission.
# Keep the list small. The SFTP accounts cannot create or modify approvals.
sub dispatch {
    my ($once,$pin)=@_;
    my $allow="/etc/cpan-relay.approved";
    my @allowed;
    if (defined $once) {
        @allowed=($once);
    } else {
        my @st=lstat $allow;
        die "HOLD: no protected approvals\n" unless @st && -f _ && $st[4]==0 && !($st[2]&0077);
        @allowed=split /\n/,readfile($allow,16384,1);
        die "approval format\n" if !@allowed || grep { !/\A$hex\z/ } @allowed;
    }
    my %allow=map { $_=>1 } @allowed;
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

my $hint=qr{(?:\@|/home/|/root/|password|secret|token|api[_-]?key|authorization|private key|(?:10|127|192\.168|172\.(?:1[6-9]|2\d|3[01]))\.\d)}i;
# Private review only. Supply up to five expected digests on stdin.
# Redirect stdout to a fresh root-only file; stderr has no report text.
sub private_output {
    my @out=stat STDOUT;
    die "need empty private output\n" unless @out && -f _ && $out[3]==1
        && $out[4]==0 && !($out[2]&0077) && !$out[7];
}
sub inspect {
    private_output();
    become("cpanpush");
    my (%want,@reports);
    while (my $line=<STDIN>) {
        chomp $line;
        die "digest list\n" unless $line =~ /\A$hex\z/ && !$want{$line}++ && keys(%want)<=$batch;
    }
    die "empty list\n" unless %want;
    for my $file (entries($drop)) {
        next unless $file =~ /\A($hex)-($hex)\.ready\z/;
        my ($key,$digest)=($1,$2);
        next unless exists $want{$digest};
        my $raw=readfile("$drop/$file",$cap,1);
        my ($id,$sha,$dist)=parse($raw,1);
        die "unexpected report\n" unless $key eq $id && $digest eq $sha && delete $want{$digest};
        my @flags;
        my $n=0;
        for my $line (split /\n/,$raw) {
            ++$n;
            push @flags,$n if $line =~ $hint;
        }
        my $size=length $raw;
        $raw =~ s/([^\x20-\x7e\n])/sprintf("\\x%02X",ord $1)/ge;
        my $number=0;
        push @reports,["$dist bytes=$size flagged_lines=".scalar(@flags),
            "=== $dist SHA256=$sha ===\nCheck original lines: ".join(",",@flags)."\n".
            join("",map { sprintf("%6d  %s\n",++$number,$_) } split /\n/,$raw,-1)];
    }
    die "missing report\n" if %want;
    for my $r (@reports) {
        print STDOUT $r->[1],"\n" or die "output\n";
    }
    close STDOUT or die "close\n";
    print STDERR "$_->[0]\n" for @reports;
    print STDERR "Private preview only. No approval or submission.\n";
}

# Manifest = SHA256 of sorted lowercase report digests, each ending in LF.
# focus writes unredacted lines only to a protected file. Hints are not approvals.
sub verified_holds {
    my ($seen)=@_;
    my %held;
    for my $dir (entries(".")) {
        next unless $dir =~ /\A\.relay-attempt-/;
        die "bad attempt name\n" unless $dir =~ /\A\.relay-attempt-($hex)\z/;
        my $key=$1;
        my @st=lstat $dir;
        die "unsafe guard\n" unless @st && -d _ && $st[4]==$> && ($st[2]&0777)==0700;
        my @files=entries($dir);
        next if !@files && $seen->{$key};
        die "HOLD: unresolved attempt or archive conflict\n"
            unless !$seen->{$key} && @files==1 && $files[0] eq "uncertain.rpt";
        my ($id,$sum)=parse(readfile("$dir/uncertain.rpt",$cap,1),1);
        die "wrong guard\n" unless $key eq $id;
        $held{$key}=$sum;
    }
    my $meta=sha256_hex("meta-0.015");
    die "HOLD: expected meta isolation missing or changed\n"
        unless ($held{$meta}//"") eq "c7a903a2bbd8d2b3e923dd5bad4d5fea1ca521c1c24f0dc7cc4802e4bc266475";
    return %held;
}

sub classify {
    my $preview_new=$mode eq "preview-new";
    my $fresh=$preview_new || $mode eq "pilot-new" || $mode eq "check-new" || $mode eq "focus-new" || $mode eq "classify-new";
    # Read authoritative history in a separate worker, never as cpanpush.
    my $history_pipe=worker(sub {
        become("cpansend");
        my $lock=lockdir($sender);
        my $seen=history(1);
        if ($fresh) {
            my %holds=verified_holds($seen);
            print "hold $_ $holds{$_}\n" for keys %holds;
        }
        print "$_\n" for keys %$seen;
    });
    my $focus=($preview_new || $mode eq "focus" || $mode eq "focus-new");
    private_output() if $focus;
    my @preview;
    become("cpanpush");
    my (%sent,%held);
    while (my $line=<$history_pipe>) {
        if ($fresh && $line =~ /\Ahold ($hex) ($hex)\n\z/) {
            $held{$1}=$2;
            next;
        }
        die "invalid history key\n" unless $line =~ /\A($hex)\n\z/;
        $sent{$1}=1;
    }
    finished($history_pipe);
    die "empty history\n" unless %sent;
    my $isolated=scalar keys %held;
    my (@ids,@summary,%totals,%pending);
    my $audit=($mode eq "audit");
    for my $file (entries($drop)) {
        die "HOLD: incomplete transfer\n" if ($audit || $fresh) && $file =~ /\A\.part-/;
        next unless $file =~ /\.ready\z/;
        die "unexpected entry\n" unless $file =~ /\A($hex)-($hex)\.ready\z/;
        my ($key,$digest)=($1,$2);
        next if $sent{$key};
        die "HOLD: duplicate pending key\n" if ($audit || $fresh) && $pending{$key}++;
        die "too many unsent reports\n" if @ids >= $batch;
        my $raw=readfile("$drop/$file",$cap,1);
        my ($id,$sha,$dist)=parse($raw,1);
        die "report mismatch\n" unless $key eq $id && $digest eq $sha;
        if ($fresh && exists $held{$key}) {
            die "HOLD: staged hold mismatch\n" unless delete($held{$key}) eq $sha;
            next;
        }
        push @ids,"$sha\n";
        my (%counts,%keywords);
        my $number=0;
        push @preview,"\n=== $dist ===\n" if $focus;
        for my $line (split /\n/,$raw) {
            ++$number;
            my $rest=$line;
            my $build=($rest =~ s{/home/cpansmoke/\.cpan/build/}{}g);
            my @hints;
            push @hints,"secret" if $rest =~ m{password|passwd|secret|token|api[_-]?key|authorization|private key|://[^/\s:]+:[^/\s]+@|bearer\s+}i;
            push @hints,"email" if $rest =~ /[a-z0-9_.+-]+\@[a-z0-9-]+(?:\.[a-z0-9-]+)+/i;
            push @hints,"home" if $rest =~ m{/(?:home|root|Users)/}i;
            push @hints,"ip" if $rest =~ /(?<![\d.])(?:192\.168|172\.(?:1[6-9]|2\d|3[01]))\.\d{1,3}\.\d{1,3}(?![\d.])|(?<![\d.])(?:10|127)\.\d{1,3}\.\d{1,3}\.\d{1,3}(?![\d.])/;
            my $old=($line =~ $hint);
            $counts{flagged}++ if $old;
            $counts{$_}++ for @hints;
            if ($focus && (@hints || ($old && (!$build || $rest =~ $hint)))) {
                my $safe=$line;
                $safe =~ s/([^\x20-\x7e])/sprintf("\\x%02X",ord $1)/ge;
                my $tag=@hints ? join(",",@hints) : "other";
                push @preview,"[$tag] line $number: $safe\n";
                if (grep { $_ eq "secret" } @hints) {
                    my %labels;
                    for my $word (qw(password passwd secret token authorization bearer)) {
                        $labels{$word}=1 if $rest =~ /\Q$word\E/i;
                    }
                    $labels{api_key}=1 if $rest =~ /api[_-]?key/i;
                    $labels{private_key}=1 if $rest =~ /private key/i;
                    $labels{url_credentials}=1 if $rest =~ m{://[^/\s:]+:[^/\s]+@};
                    $keywords{$_}++ for keys %labels;
                }
            }
            if (@hints) { ++$counts{$old ? "review" : "extra"} }
            elsif ($build && $rest !~ $hint) { ++$counts{build_only} }
            elsif ($old) { ++$counts{other} }
        }
        if ($audit) {
            $totals{$_}+=$counts{$_} for keys %counts;
            next;
        }
        if ($preview_new) {
            push @summary,"candidate $sha $dist\n";
        } elsif ($focus) {
            my $labels=join(" ",map { "$_=$keywords{$_}" } sort keys %keywords);
            push @summary,"$dist keywords: ".($labels || "none")."\n";
            next;
        }
        push @summary, "$dist ".join(" ",map { "$_=".($counts{$_}||0) }
            qw(flagged build_only other review extra secret email home ip))."\n";
    }
    # No per-report data, digests or approvals in unattended mode.
    if ($audit) {
        my $status=@ids ? "MANUAL_REVIEW" : "EMPTY";
        print "status=$status pending=".scalar(@ids)." ".
            join(" ",map { "$_=".($totals{$_}||0) }
                 qw(flagged build_only other review extra secret email home ip)).
            " submitted=0\n";
        return;
    }
    die "HOLD: missing staged hold or excess pending\n" if $fresh && (keys(%held) || keys(%pending)>$batch);
    my $digest_set=sha256_hex(join("",sort @ids));
    if ($preview_new) {
        die "HOLD: need one isolated and four unattempted reports\n"
            unless $isolated==1 && @ids==$batch-1;
        push @summary,"isolated=1 unattempted=4 manifest=$digest_set\n";
    } else {
        die "changed batch\n" unless @ids && $digest_set eq $manifest;
    }
    if ($focus) {
        print STDOUT @preview or die "output\n";
        close STDOUT or die "close\n";
        print STDERR @summary;
        print STDERR "Private lines only in preview. No approval or submission.\n";
        return;
    }
    print @summary;
    print ($mode =~ /\A(?:pilot|pilot-new|check-new)\z/ ? "Batch preflight passed\n" : "Counts only. No approval or submission.\n");
}

# Manual pilot: a temporary protected list, never the cron approval file.
sub pilot {
    my $count=$mode eq "pilot" ? $batch : $batch-1;
    my @dir=stat ".";
    my @st=lstat "approved.once";
    die "private directory and list required\n" unless @dir && $dir[4]==0 && !($dir[2]&0077)
        && @st && -f _ && $st[4]==0 && ($st[2]&0777)==0600;
    my @list=split /\n/,readfile("approved.once",512,1);
    my $pin=shift @list;
    die "approval list\n" unless defined($pin) && $pin =~ /\A$hex\z/ && @list==$count
        && !(grep { !/\A$hex\z/ } @list)
        && sha256_hex(join("",map { "$_\n" } sort @list)) eq $manifest;
    my %unique=map { $_=>1 } @list;
    die "duplicate approval\n" unless keys(%unique)==$count;
    my $check=fork();
    die "fork\n" unless defined $check;
    if (!$check) { classify(); exit 0 }
    die "HOLD: preflight failed\n" unless waitpid($check,0)==$check && $?==0;
    if ($mode ne "pilot") {
        my $verify=fork();
        die "fork\n" unless defined $verify;
        if (!$verify) {
            become("cpansend");
            my $lock=lockdir($sender);
            my $seen=history(1);
            my %holds=verified_holds($seen);
            die "HOLD: expected one isolation\n" unless keys(%holds)==1;
            die "HOLD: sender changed\n" unless sha256_hex(readfile("send-batch.pl",1496,1)) eq $pin;
            exit 0;
        }
        die "HOLD: sender check failed\n" unless waitpid($verify,0)==$verify && $?==0;
        if ($mode eq "check-new") {
            print "CHECK PASS isolated=1 approved=$count submitted=0\n";
            return;
        }
    }
    unlink "approved.once" or die "cannot consume approvals\n";
    my $n=0;
    for my $sha (@list) {
        my $pid=fork();
        die "fork\n" unless defined $pid;
        if (!$pid) { dispatch($sha,$pin); exit 0 }
        die "HOLD: inspect queues before any further action\n" unless waitpid($pid,0)==$pid && $?==0;
        ++$n;
        print "Verified $n/$count\n";
    }
}
# Compare staged and archived bytes without deleting, renaming or approving.
# Compare retained copies with the published index and a fresh, unprivileged
# source inventory. A matching set does not establish submission or approval.
sub export_proof {
    my ($known)=@_;
    die "HOLD: empty export\n" unless keys %$known;
    my (%indexed,%seen);
    my $catalog=readfile("$export/catalog.v1",8_000_000,1);
    die "catalog truncated\n" unless $catalog =~ /\n\z/ && $catalog !~ /\n\n/;
    for my $row (split /\n/,$catalog) {
        die "catalog format\n" unless $row =~ /\A($hex) ($hex) ([01])\z/;
        my ($key,$sha,$has)=($1,$2,$3);
        die "duplicate key\n" if $seen{$key}++;
        next unless $has;
        die "catalog mismatch\n" unless $known->{$sha} && !exists $indexed{$sha};
        $indexed{$sha}=$key;
    }
    die "unindexed copies\n" unless keys(%indexed)==keys(%$known);
    $budget=0;
    my $pipe=worker(sub { inventory(1,{}) });
    while (my $row=<$pipe>) {
        die "source inventory\n" unless $row =~ /\A($hex) ($hex) 0\n\z/;
        my ($key,$sha)=($1,$2);
        next unless exists $indexed{$sha};
        die "source key mismatch\n" unless $indexed{$sha} eq $key;
        delete $indexed{$sha};
    }
    finished($pipe);
    die "HOLD: missing or changed source\n" if keys %indexed;
    my $sum=sha256_hex(join("",map { "$_\n" } sort keys %$known));
    print "matched=".scalar(keys %$known)." manifest=$sum deleted=0 submitted=0\n";
    return $catalog;
}

# A completed archive is also the exclusion list. Refuse incomplete archives
# during cron. Only an explicit operator command may resume a partial move.
sub archives {
    my ($known,$moving)=@_;
    my %skip;
    for my $name (entries($export)) {
        next unless $name =~ /\A\.retired-(?:(1[0-4]|[1-9])-)?($hex)\z/;
        my ($count,$id)=($1 // $export_cap,$2);
        my $dir="$export/$name";
        my @st=lstat $dir;
        die "unsafe archive\n" unless @st && -d _ && $st[4]==$> && ($st[2]&07777)==0700;
        my %items;
        for my $file (entries($dir)) {
            die "archive entry\n" unless $file =~ /\A($hex)\.blob\z/;
            my $digest=$1;
            my ($k,$s)=parse(readfile("$dir/$file",$cap,1),1);
            die "archive conflict\n" if $s ne $digest || $known->{$s} || exists $items{$k};
            $items{$k}=$s;
        }
        my $sum=sha256_hex(join("",map { "$_\n" } sort values %items));
        if (defined $manifest && $id eq $manifest && $mode =~ /^retire/) {
            die "archive type mismatch\n" if $count != ($mode =~ /^retire-public/ ? 12 : $export_cap);
            die "already archived\n" if $sum eq $id;
            $moving->{$_}=1 for values %items;
            next;
        }
        die "HOLD: incomplete archive\n" unless keys(%items)==$count && $sum eq $id;
        for my $key (keys %items) {
            die "duplicate archive key\n" if $skip{$key}++;
        }
    }
    return \%skip;
}

sub retire_set {
    my ($known,$moving,$gid)=@_;
    my %all=(%$known,%$moving);
    die "HOLD: expected full export\n" unless keys(%all)==$export_cap;
    my $catalog=export_proof(\%all);
    my $partial=$mode =~ /^retire-public/;
    my %chosen=%all;
    my $protected=sha256_hex("meta-0.015");
    my $hold_digest="c7a903a2bbd8d2b3e923dd5bad4d5fea1ca521c1c24f0dc7cc4802e4bc266475";
    # Public matches from pilots 4-6. Require the operator's independent
    # digest of the twelve original report hashes as well as these keys.
    my %public=map { sha256_hex(lc $_)=>1 } qw(
        meta-0.016 match-simple-XS-0.002 multidimensional-0.014 mb-0.67
        libwww-perl-6.83 local-lib-2.000029 libxml-perl-0.08 match-simple-0.012
        libnet-3.19 libintl-perl-1.38 libnet-3.18 libnet-3.17
    );
    my $held=0;
    for my $line (split /\n/,$catalog) {
        my ($key,$sha,$active)=split / /,$line;
        next unless $active;
        if ($key eq $protected || $sha eq $hold_digest) {
            die "HOLD: protected report\n" unless $partial && $key eq $protected
                && $sha eq $hold_digest && $known->{$sha};
            ++$held;
        }
        delete $chosen{$sha} if $partial && !$public{$key};
    }
    my $n=$partial ? 12 : $export_cap;
    die "HOLD: isolation missing\n" if $partial && $held!=1;
    die "HOLD: unexpected partial move\n" if grep { !$chosen{$_} } keys %$moving;
    die "HOLD: selected set mismatch\n" unless keys(%chosen)==$n &&
        sha256_hex(join("",map { "$_\n" } sort keys %chosen)) eq $manifest;
    my @move=sort grep { $chosen{$_} } keys %$known;
    my $remaining=keys(%all)-$n;
    print "selected=$n protected=$held remaining=$remaining selected_manifest=$manifest\n";
    print "to_move=".scalar(@move)." already_moved=".scalar(keys %$moving)."\n";
    return if $mode =~ /-check\z/;
    my $dir="$export/.retired-".($partial ? "$n-" : "").$manifest;
    die "install archive-aware cron helper first\n" unless $0 eq "/usr/local/libexec/cpan-relay.pl";
    if (!-d $dir) {
        mkdir($dir,0700) or die "archive mkdir\n";
    }
    for my $sha (@move) {
        my $file="$sha.blob";
        die "archive collision\n" if lstat "$dir/$file";
        rename("$export/$file","$dir/$file") or die "move failed\n";
    }
    for my $sha (keys %chosen) {
        $catalog =~ s/ \Q$sha\E 1$/ $sha 0/m or die "catalog flag\n";
    }
    save($export,"catalog.v1",$catalog,$gid,1);
    print "archived=$n active=$remaining originals_preserved=1 submitted=0\n";
}

sub reconcile {
    my $pipe=worker(sub {
        become("cpanpush");
        my %keys;
        for my $file (entries($drop)) {
            die "HOLD: incomplete transfer\n" if $file =~ /\A\.part-/;
            next unless $file =~ /\.ready\z/;
            die "invalid staging entry\n" unless $file =~ /\A($hex)-($hex)\.ready\z/;
            my ($k,$s)=($1,$2);
            my ($key,$sha,$dist)=parse(readfile("$drop/$file",$cap,1),1);
            die "staging mismatch\n" if $key ne $k || $sha ne $s || $keys{$key}++;
            print "$key $sha $dist\n" or die "pipe\n";
        }
    });
    become("cpansend");
    my $lock=lockdir($sender);
    my $seen=history(1);
    my %sent;
    for my $f (entries("sent")) {
        die "unexpected sent file\n" unless $f =~ /\.rpt\z/i;
        my ($key,$sha)=parse(readfile("sent/$f",1048576,0),0);
        $sent{$key}{$sha}++;
    }
    # Triage runs under the sender lock. Never treat an unresolved attempt
    # as sent, and never offer its staged copy as a fresh candidate.
    my (%held,@fresh);
    if ($mode eq "triage") {
        %held=verified_holds($seen);
    }
    my $isolated=scalar keys %held;
    my ($exact,$pending,$different)=(0,0,0);
    while (my $line=<$pipe>) {
        die "bad row\n" unless $line =~ /\A($hex) ($hex) ([A-Za-z0-9][A-Za-z0-9.+_-]{0,149})\n\z/;
        my ($key,$sha,$dist)=($1,$2,$3);
        die "name mismatch\n" unless sha256_hex(lc $dist) eq $key;
        if (!$seen->{$key}) {
            ++$pending;
            if (exists $held{$key}) {
                die "HOLD: staged hold mismatch\n" unless delete($held{$key}) eq $sha;
            } else {
                push @fresh,"candidate $sha $dist\n";
            }
        }
        elsif ($sent{$key}{$sha} && $sent{$key}{$sha}==1 && keys(%{$sent{$key}})==1) { ++$exact }
        else { ++$different }
    }
    finished($pipe);
    print "exact_archive=$exact pending=$pending different_or_ambiguous=$different deleted=0 submitted=0\n";
    die "HOLD: investigate archive differences\n" if $different;
    if ($mode eq "triage") {
        die "HOLD: missing staged hold or excess pending\n" if keys(%held) || $pending>$batch;
        print "isolated=$isolated unattempted=".scalar(@fresh)." no submission\n";
        print @fresh if -t STDOUT;
    }
}

if ($mode eq "reconcile" || $mode eq "triage") {
    reconcile();
} elsif ($mode eq "pilot" || $mode eq "pilot-new" || $mode eq "check-new") {
    pilot();
} elsif ($mode eq "classify" || $mode eq "focus" || $mode eq "classify-new" || $mode eq "focus-new" || $mode eq "preview-new" || $mode eq "audit") {
    classify();
} elsif ($mode eq "inspect") {
    inspect();
} elsif ($mode eq "dispatch") {
    dispatch();
} elsif ($mode eq "inventory") {
    disk($smoke);
    inventory(0,{});
} elsif ($mode eq "history") {
    become("cpansend");
    disk($sender);
    my $seen=history();
    print "unique_sent=".scalar(keys %$seen)." history OK\n";
} elsif ($mode eq "ledger") {
    my $pipe=worker(sub {
        become("cpansend");
        my $seen=history();
        print "$_\n" for sort keys %$seen;
    });
    become("cpanpush");
    disk($drop);
    my $lock=lockdir($drop);
    my $data="";
    while (my $line=<$pipe>) {
        die "ledger\n" unless $line =~ /\A$hex\n\z/ && length($data)<8_000_000;
        $data.=$line;
    }
    finished($pipe);
    die "empty ledger\n" unless length $data;
    save($drop,"sent.v1",$data,undef,1);
    print "Ledger refreshed. No queue changes.\n";
} elsif ($mode eq "review") {
    my $pipe=worker(sub {
        become("cpanpush");
        for my $n (entries($drop)) {
            next unless $n =~ /\A($hex)-($hex)\.ready\z/;
            my ($k,$s)=($1,$2);
            my ($id,$sha,$dist)=parse(readfile("$drop/$n",$cap,1),1);
            die "invalid ready file\n" unless $id eq $k && $sha eq $s;
            print "$id $sha $dist\n";
        }
    });
    become("cpansend");
    disk($sender);
    my $seen=history();
    my ($new,$dup)=(0,0);
    my @preview;
    while (my $row=<$pipe>) {
        die "row\n" unless $row =~ /\A($hex) ($hex) ([A-Za-z0-9][A-Za-z0-9.+_-]{0,149})\n\z/;
        my ($key,$digest,$dist)=($1,$2,$3);
        die "name mismatch\n" unless sha256_hex(lc $dist) eq $key;
        if ($seen->{$key}++) { ++$dup; next }
        ++$new;
        push @preview,"candidate $digest $dist\n" if $new<=$batch;
    }
    finished($pipe);
    print @preview if -t STDOUT;
    print "new=$new duplicate=$dup no queue changes or submission\n";
} else {
    disk($export);
    my $lock=lockdir($export);
    my $gid=getgrnam("cpanpull");
    die "group\n" unless $gid;
    my %known=map { /\A($hex)\.blob\z/ ? ($1=>1) : () } entries($export);
    my %moving;
    my $skip=archives(\%known,\%moving);
    print "excluded_keys=".scalar(keys %$skip)."\n" if %$skip;
    if ($mode =~ /^retire/ || $mode eq "publish-limited" || $mode eq "export-check" || $mode eq "export-proof") {
        my $count=scalar keys %known;
        die "HOLD: too many retained blobs\n" if $count>$export_cap;
        for my $name (entries($export)) {
            next if $name eq "catalog.v1" || $name =~ /\A\.retired-(?:(?:1[0-4]|[1-9])-)?$hex\z/;
            die "HOLD: unexpected export entry\n" unless $name =~ /\A($hex)\.blob\z/;
            my $digest=$1;
            die "HOLD: retained blob mismatch\n"
                unless sha256_hex(readfile("$export/$name",$cap,1)) eq $digest;
        }
        if ($mode =~ /^retire/) {
            retire_set(\%known,\%moving,$gid);
            exit 0;
        }
        if ($mode eq "export-proof") {
            export_proof(\%known);
            exit 0;
        }
        my $room=$export_cap-$count;
        $budget=$room<$batch ? $room : $batch;
        print "retained=$count limit=$export_cap max_add=$budget\n";
        if ($mode eq "export-check") {
            inventory(0,{});
            exit 0;
        }
    }
    my $pipe=worker(sub { inventory(1,\%known,$skip) });
    my ($index,$added)=("",0);
    while (my $row=<$pipe>) {
        die "bad record\n" unless $row =~ /\A($hex) ($hex) ([0-9]{1,6})\n\z/;
        my ($key,$sha,$size)=($1,$2,$3);
        die "limit\n" if $size>$cap || length($index)>8_000_000;
        if ($size) {
            die "unexpected content\n" if $skip->{$key} || ++$added>$budget;
            my $n=read($pipe,my $buf,$size);
            die "short read\n" unless defined $n && $n==$size && sha256_hex($buf) eq $sha;
            save($export,"$sha.blob",$buf,$gid,0);
            $known{$sha}=1;
        }
        $index.="$key $sha ".($known{$sha}?1:0)."\n";
    }
    finished($pipe);
    die "empty catalog\n" unless length $index;
    save($export,"catalog.v1",$index,$gid,1);
    print "Catalog refreshed; added=$added\n";
}
