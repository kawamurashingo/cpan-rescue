use strict;
use warnings;
use Test::More tests => 7;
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
