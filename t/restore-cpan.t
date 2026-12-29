use strict;
use warnings;
use Test::More tests => 12;
use Digest::SHA qw(sha256_hex);
use File::Temp qw(tempdir);
my $dir = tempdir(CLEANUP => 1);
my ($good, $bad, $out) = map { "$dir/$_" } qw(good bad output);
my $bytes = "release\0\xff\n" x 10000;
for my $path ($good, $bad) {
    open my $fh, '>', $path or die $!;
    binmode $fh;
    print {$fh} $path eq $good ? $bytes : 'truncated';
    close $fh or die $!;
}
my @cmd = ($^X, 'tools/restore-cpan.pl', sha256_hex($bytes), $out);
ok(system(@cmd, $bad) != 0, 'reject corruption');
ok(!-e $out, 'no partial destination');
is(system(@cmd, "$dir/missing", $bad, $good), 0, 'recover from alternate copy');
sub contents {
    open my $fh, '<', $out or die $!;
    binmode $fh;
    local $/;
    return scalar <$fh>;
}
ok(contents() eq $bytes, 'binary bytes preserved');
$cmd[2] = sha256_hex('truncated');
ok(system(@cmd, $bad) != 0, 'refuse overwrite');
ok(contents() eq $bytes, 'existing output intact');
is_deeply([glob "$dir/restore-*"], [], 'no temporary files left');

# Simulate a source I/O failure after a successful first read of a regular
# file. Use a child Perl process so the override cannot affect other tests.
my $broken = "$dir/broken";
open my $fh, '>', $broken or die $!;
binmode $fh;
print {$fh} $bytes or die $!;
close $fh or die $!;
my $inject = <<'PERL';
BEGIN {
    require Errno;
    my @target = stat($ENV{RESTORE_BROKEN_SOURCE});
    die "Missing fault fixture" unless @target;
    my $reads = 0;
    *CORE::GLOBAL::read = sub (*\$$;$) {
        my ($fh, $buf, $length, $offset) = @_;
        my @actual = stat($fh);
        if (@actual && $actual[0] == $target[0] && $actual[1] == $target[1]
            && $reads++) {
            $! = Errno::EIO();
            return undef;
        }
        return @_ == 4 ? CORE::read($fh, $$buf, $length, $offset)
                       : CORE::read($fh, $$buf, $length);
    };
}
my $script = shift @ARGV;
my $result = do "./$script";
die $@ if $@;
die $! unless defined $result;
PERL
local $ENV{RESTORE_BROKEN_SOURCE} = $broken;
unlink $out or die $!;
$cmd[2] = sha256_hex($bytes);
my @fault_cmd = ($^X, '-e', $inject, '--', @cmd[1..$#cmd]);
my $status = system(@fault_cmd, $broken, $good);
is($status, 0, 'recover after source read error');
ok(-f $out && contents() eq $bytes, 'alternate bytes preserved after read error');
is_deeply([glob "$dir/restore-*"], [], 'discard partial temporary copy');
unlink $out or die $! if -e $out;
ok(system(@fault_cmd, $broken, "$dir/missing") != 0, 'fail if no readable matching copy');
ok(!-e $out && !glob("$dir/restore-*"), 'no destination or temporary file after read error');
