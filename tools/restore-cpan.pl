use strict;
use warnings;
use Digest::SHA ();
use File::Temp qw(tempfile);
use File::Spec;

# The operator keeps the trusted digest separately from the copies.
my ($expected, $dest, @copies) = @ARGV;
die "Usage: perl $0 SHA256 NEW_FILE COPY [COPY ...]\n"
    unless @copies && $expected =~ /\A[0-9a-fA-F]{64}\z/;
die "Destination exists: $dest\n" if -e $dest || -l $dest;
my ($vol, $dir) = File::Spec->splitpath($dest);
my $parent = File::Spec->catpath($vol, $dir, '');
for my $src (@copies) {
    unless (-f $src) { warn "Unavailable: $src\n"; next }
    open my $in, '<', $src or do { warn "$src: $!\n"; next };
    binmode $in or die "$src: $!";
    my ($out, $tmp) = tempfile('restore-XXXXXXXX', DIR => $parent || '.', UNLINK => 1);
    binmode $out or die "$tmp: $!";
    my $sha = Digest::SHA->new(256);
    my ($n, $buf);
    while ($n = read($in, $buf, 65536)) {
        $sha->add($buf);
        print {$out} $buf or die "$tmp: $!";
    }
    # A damaged source must not prevent recovery from another copy.
    my $source_error = defined $n ? undef : "$!";
    unless (close $in) {
        $source_error = "$!" unless defined $source_error;
    }
    close $out or die "$tmp: $!";
    if (defined $source_error) {
        warn "Cannot read source $src: $source_error\n";
        unlink $tmp or die "$tmp: $!";
        next;
    }
    if ($sha->hexdigest ne lc $expected) {
        warn "Digest mismatch: $src\n";
        unlink $tmp or die "$tmp: $!";
        next;
    }
    # Publish only the checked bytes, without clobbering a concurrent restore.
    link $tmp, $dest or die "Cannot link $dest: $!";
    print "# Verified $src -> $dest\n";
    exit 0;
}
die "No matching copy found\n";
