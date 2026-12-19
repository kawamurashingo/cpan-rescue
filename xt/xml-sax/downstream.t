# Optional downstream check for Open Steward issue #90.
# With XML::Simple and XML::LibXML installed, run from an unpacked XML-SAX
# release after perl Makefile.PL && make test:
#   prove -Iblib/lib /path/to/downstream.t
# Put XML-SAX-Base and XML-NamespaceSupport lib dirs on PERL5LIB if needed.
# No registry edits. The uninstalled tree can warn about ParserDetails.ini.
# Verified 2026-12-19 on Debian 13, Perl 5.40.1 with XML-SAX 1.02,
# Base 1.09, NamespaceSupport 1.12, Simple 2.25 and LibXML 2.0134.
# The release suite passed 113 checks with make test. Plain prove -lr t
# on a fresh tree fails t/99cleanup.t because it expects a blib registry.
use strict;
use warnings;
use Test::More;
use XML::SAX;
use XML::Simple;
use XML::LibXML ();
diag "Perl $] SAX $XML::SAX::VERSION ($INC{q(XML/SAX.pm)}) Simple $XML::Simple::VERSION LibXML $XML::LibXML::VERSION";
my $xml = '<root><item id="a">one</item><item id="b">two</item></root>';
for my $p (qw(XML::SAX::PurePerl XML::LibXML::SAX)) {
 local $XML::Simple::PREFERRED_PARSER = $p;
 local $XML::SAX::ParserPackage = $p;
 isa_ok(XML::SAX::ParserFactory->parser(Handler => XML::Simple->new),$p);
 is_deeply(XMLin($xml, KeyAttr=>[], ForceArray=>['item']), {item=>[{id=>'a',content=>'one'},{id=>'b',content=>'two'}]}, "$p repeated items");
 is_deeply(XMLin('<r><x>A &amp; B</x></r>'),{x=>'A & B'},"$p entity");
 eval {XMLin('<r><x></r>')};
 ok($@, "$p rejects malformed input");
}
done_testing;
