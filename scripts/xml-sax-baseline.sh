#!/usr/bin/env bash
# Reproduce the released XML::SAX stack without installing into system Perl.
# Usage: bash scripts/xml-sax-baseline.sh (Linux; bash, Perl, make, curl, tar, sha256sum)
# Optional: set XML_SAX_LIBXML_PATH to an absolute Perl library directory containing
# a prebuilt, ABI-compatible XML::LibXML (including its auto/ directory).
set -euo pipefail
umask 077
export LC_ALL=C
unset PERL5LIB PERLLIB PERL5OPT PERL_MM_OPT PERL_LOCAL_LIB_ROOT PERL_MB_OPT HARNESS_OPTIONS HARNESS_PERL_SWITCHES
libxml_path=${XML_SAX_LIBXML_PATH:-}
if [[ -n "$libxml_path" && ( "$libxml_path" != /* || ! -r "$libxml_path/XML/LibXML.pm" ) ]]; then
    echo 'XML_SAX_LIBXML_PATH must be an absolute library directory containing XML/LibXML.pm' >&2
    exit 2
fi
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
cd "$tmp"
export HOME="$tmp"
perl -e 'print "Perl $^V on $^O\n"'

fetch() {
    local path=$1 hash=$2 file
    file=$(basename "$path")
    curl --fail --silent --show-error --location --max-time 90 \
        "https://cpan.metacpan.org/authors/id/$path" -o "$file"
    printf '%s  %s\n' "$hash" "$file" | sha256sum --check
    tar -xzf "$file"
}
fetch G/GR/GRANTM/XML-SAX-Base-1.09.tar.gz \
    66cb355ba4ef47c10ca738bd35999723644386ac853abbeb5132841f5e8a2ad0
fetch G/GR/GRANTM/XML-SAX-1.02.tar.gz \
    4506c387043aa6a77b455f00f57409f3720aa7e553495ab2535263b4ed1ea12a
fetch P/PE/PERIGRIN/XML-NamespaceSupport-1.12.tar.gz \
    47e995859f8dd0413aa3f22d350c4a62da652e854267aa0586ae544ae2bae5ef

build_and_test() {
    echo "=== $1 ==="
    (cd "$1"; perl Makefile.PL </dev/null; make test)
}

build_and_test XML-NamespaceSupport-1.12
build_and_test XML-SAX-Base-1.09
export PERL5LIB="$tmp/XML-SAX-Base-1.09/blib/lib:$tmp/XML-NamespaceSupport-1.12/blib/lib"
# The SAX distribution's install step can edit ParserDetails.ini. Do not run it.
build_and_test XML-SAX-1.02
export PERL5LIB="$tmp/XML-SAX-1.02/blib/lib:$PERL5LIB"
perl - "$tmp" "$libxml_path" <<'PERL'
use strict;
use warnings;
use Test::More;
use XML::NamespaceSupport;
use XML::SAX;
use XML::SAX::Base;
use XML::SAX::ParserFactory;
my ($root, $libxml_path) = @ARGV;
is($XML::NamespaceSupport::VERSION, '1.12', 'pinned NamespaceSupport');
is($XML::SAX::Base::VERSION, '1.09', 'pinned SAX Base');
is($XML::SAX::VERSION, '1.02', 'pinned SAX');
like($INC{'XML/NamespaceSupport.pm'}, qr{^\Q$root\E/XML-NamespaceSupport-1\.12/blib/lib/}, 'NamespaceSupport loaded from scratch build');
like($INC{'XML/SAX/Base.pm'}, qr{^\Q$root\E/XML-SAX-Base-1\.09/blib/lib/}, 'Base loaded from scratch build');
like($INC{'XML/SAX.pm'}, qr{^\Q$root\E/XML-SAX-1\.02/blib/lib/}, 'SAX loaded from scratch build');

{
    package Local::Collect;
    sub new { bless { elements => [], text => '' }, shift }
    sub start_element {
        my ($self, $element) = @_;
        push @{$self->{elements}}, [$element->{LocalName}, $element->{NamespaceURI}];
    }
    sub characters { $_[0]->{text} .= $_[1]->{Data} }
}
my $sink = Local::Collect->new;
my $filter = XML::SAX::Base->new(Handler => $sink);
my $parser = XML::SAX::ParserFactory->parser(
    ParserPackage => 'XML::SAX::PurePerl', Handler => $filter,
);
isa_ok($parser, 'XML::SAX::PurePerl');
$parser->parse_string('<root xmlns="urn:example"><child>A &amp; B</child></root>');
is_deeply($sink->{elements}, [['root', 'urn:example'], ['child', 'urn:example']],
    'namespaced element events reach a downstream handler through SAX Base');
is($sink->{text}, 'A & B', 'text and predefined entity arrive at the downstream handler');

if (length $libxml_path) {
    # Load the optional parser only after pinning and loading the baseline modules.
    local @INC = ($libxml_path, @INC);
    require XML::LibXML;
    require XML::LibXML::SAX::Parser;
    is($INC{'XML/LibXML.pm'}, "$libxml_path/XML/LibXML.pm", 'LibXML loaded from the requested library directory');
    diag("XML::LibXML $XML::LibXML::VERSION, libxml2 " . XML::LibXML::LIBXML_RUNTIME_VERSION());
    my $libxml_sink = Local::Collect->new;
    my $libxml_filter = XML::SAX::Base->new(Handler => $libxml_sink);
    # Use the class directly: an unregistered parser can silently fall back to PurePerl.
    my $libxml_parser = XML::LibXML::SAX::Parser->new(Handler => $libxml_filter);
    isa_ok($libxml_parser, 'XML::LibXML::SAX::Parser');
    $libxml_parser->parse_string('<root xmlns="urn:example"><child>A &amp; B</child></root>');
    is_deeply($libxml_sink->{elements}, $sink->{elements}, 'LibXML sends the same namespaced element events');
    is($libxml_sink->{text}, $sink->{text}, 'LibXML sends the same decoded text');
}

# Verify byte-stream decoding, not only the ASCII parse_string sample.
for my $case (
    ['utf8', 'UTF-8', "\xe6\x97\xa5", chr(0x65e5)],
    ['latin1', 'ISO-8859-1', "\xe9", chr(0xe9)],
) {
    my ($label, $encoding, $bytes, $expected) = @$case;
    my $filename = "$root/$label.xml";
    open my $fh, '>:raw', $filename or die "open fixture: $!";
    print {$fh} '<?xml version="1.0" encoding="', $encoding,
        '"?><root xmlns="urn:example"><child>', $bytes, '</child></root>'
        or die "write fixture: $!";
    close $fh or die "close fixture: $!";
    my $sink = Local::Collect->new;
    my $filter = XML::SAX::Base->new(Handler => $sink);
    my $parser = XML::SAX::ParserFactory->parser(
        ParserPackage => 'XML::SAX::PurePerl', Handler => $filter,
    );
    $parser->parse_file($filename);
    is_deeply($sink->{elements}, [['root', 'urn:example'], ['child', 'urn:example']],
        "$label file: namespaced events");
    is($sink->{text}, $expected, "$label file: decoded character");
}
done_testing;
PERL
