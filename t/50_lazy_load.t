use strict;
use warnings;

# Capture %INC immediately after loading URI::XSEscape, before Test::More
# pulls in Exporter and Carp on its own.
my (%after_load, %after_fast_calls, %fast_results);
BEGIN {
    delete $ENV{PERL_URI_XSESCAPE};
    require URI::XSEscape;
    URI::XSEscape->import(qw(uri_escape uri_escape_utf8 uri_unescape));

    %after_load = map { $_ => exists $INC{$_} }
        qw(XSLoader.pm URI/Escape.pm Exporter.pm Carp.pm);

    $fast_results{e}      = uri_escape('a b!');
    $fast_results{eu}     = uri_escape_utf8("\x{43F}!");
    $fast_results{u}      = uri_unescape('a%20b');
    $fast_results{e_up}   = uri_escape('a b', undef);
    $fast_results{eu_up}  = uri_escape_utf8('a b', undef);
    $fast_results{e_und}  = uri_escape(undef);
    $fast_results{u_und}  = uri_unescape(undef);
    $fast_results{e_amp}  = &uri_escape('a b');

    %after_fast_calls = map { $_ => exists $INC{$_} }
        qw(URI/Escape.pm Exporter.pm Carp.pm);
}

use Test::More;

ok($after_load{'XSLoader.pm'},      'XSLoader is loaded');
ok(!$after_load{'URI/Escape.pm'},   'URI::Escape is not loaded on use');
ok(!$after_load{'Exporter.pm'},     'Exporter is not loaded on use');
ok(!$after_load{'Carp.pm'},         'Carp is not loaded on use');

is($fast_results{e},     'a%20b!',  'uri_escape fast path result');
is($fast_results{eu},    '%D0%BF!', 'uri_escape_utf8 fast path result');
is($fast_results{u},     'a b',     'uri_unescape fast path result');
is($fast_results{e_up},  'a%20b',   'uri_escape with undef pattern result');
is($fast_results{eu_up}, 'a%20b',   'uri_escape_utf8 with undef pattern result');
is($fast_results{e_und}, undef,     'uri_escape(undef) result');
is($fast_results{u_und}, undef,     'uri_unescape(undef) result');
is($fast_results{e_amp}, 'a%20b',   '&uri_escape fast path result');

ok(!$after_fast_calls{'URI/Escape.pm'}, 'URI::Escape stays unloaded after fast calls');
ok(!$after_fast_calls{'Exporter.pm'},   'Exporter stays unloaded after fast calls');
ok(!$after_fast_calls{'Carp.pm'},       'Carp stays unloaded after fast calls');

# Empty import exports nothing
{
    package EmptyImportTest;
    URI::XSEscape->import();
    package main;
    ok(!EmptyImportTest->can('uri_escape'),      'empty import does not export uri_escape');
    ok(!EmptyImportTest->can('uri_escape_utf8'), 'empty import does not export uri_escape_utf8');
    ok(!EmptyImportTest->can('uri_unescape'),    'empty import does not export uri_unescape');
}

# Invalid export croaks with the expected message
ok(!eval { URI::XSEscape->import('no_such_func'); 1 }, 'unknown export croaks');
like($@, qr/^"no_such_func" is not exported by the URI::XSEscape module/, '... says so');

# Pattern argument lazily loads URI::Escape without overriding it
is(URI::XSEscape::uri_escape('abc', 'a-z'), '%61%62%63', 'pattern call delegates to URI::Escape');
ok($INC{'URI/Escape.pm'}, 'URI::Escape is now loaded after pattern call');
isnt(\&URI::Escape::uri_escape, \&URI::XSEscape::uri_escape,
    'URI::Escape::uri_escape is not overridden when PERL_URI_XSESCAPE is unset');

# Importing %escapes works and populates the hash
{
    package EscapesImportTest;
    URI::XSEscape->import('%escapes');
    our %escapes;
    package main;
    is($EscapesImportTest::escapes{'%'}, '%25', '%escapes is exported and populated');
}

done_testing;
