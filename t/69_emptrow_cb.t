#!/usr/bin/perl

# skip_empty_rows with a callback, GHSA-pc24-9mcx-v76m
#
# Every case is parsed in a perl process of its own, so a case that ends in
# a segfault is reported as "not ok" and the next one still runs.
#
# The expected results are taken from the documentation, which is quoted at
# each group. Where the documentation does not tell what is right, the case
# only tests that perl survives, and the comment says so.

use strict;
use warnings;

use Config;
use Text::CSV_XS;

my $tfn = "_69test.csv";

my @last;
sub cb_doc	{ [ 42, $., undef, "empty" ] }	# as is in the documentation
sub cb_fix	{ [ 42, 2,  undef, "empty" ] }
sub cb_def	{ [ 42, 2,  "x",   "empty" ] }
sub cb_last	{ [ @last ] }
sub cb_true	{ [ 42, 1 == 1 ] }
sub cb_false	{ [ 42, 1 == 2 ] }
sub cb_ref	{ [ 42, []  ] }
sub cb_hole	{ my @a; $a[1] = "x"; \@a }
sub cb_ro	{ my $x = "abc"; Internals::SvREADONLY ($x, 1); [ 42, $x ] }
sub cb_undef	{ [ undef ] }
sub cb_none	{ [ ] }

# name => [ method, data, attributes ]
my %case = (
    doc_plain	=> [ "getline",	"a,b\nc,d\n",		\&cb_doc	],
    doc_lf	=> [ "getline",	"a,b\n\nc,d\n",		\&cb_doc	],
    doc_crlf	=> [ "getline",	"a,b\r\n\r\nc,d\r\n",	\&cb_doc	],

    last_full	=> [ "getline",	"a,b,c\n\n",		\&cb_last, blank_is_undef => 1 ],
    last_blank	=> [ "getline",	"a,,c\n\n",		\&cb_last, blank_is_undef => 1 ],

    all		=> [ "getline_all", "\n",		\&cb_fix	],
    fragment	=> [ "fragment",    "\n",		\&cb_fix	],
    header	=> [ "header",	    "\n",		\&cb_fix	],
    parse	=> [ "parse",	    "\n",		\&cb_fix	],

    defined	=> [ "getline",	"a,b\n\nc,d\n",		\&cb_def	],
    readonly	=> [ "getline",	"a,b\n\nc,d\n",		\&cb_ro		],
    hole	=> [ "getline",	"a,b\n\nc,d\n",		\&cb_hole	],
    true	=> [ "getline",	"a,b\n\nc,d\n",		\&cb_true	],
    false	=> [ "getline",	"a,b\n\nc,d\n",		\&cb_false	],
    ref		=> [ "getline",	"a,b\n\nc,d\n",		\&cb_ref	],
    one_undef	=> [ "getline",	"a,b\n\nc,d\n",		\&cb_undef	],
    no_fields	=> [ "getline",	"a,b\n\nc,d\n",		\&cb_none	],

    empty_0	=> [ "getline",	"",			0		],
    empty_1	=> [ "getline",	"",			1		],
    empty_2	=> [ "getline",	"",			2		],
    empty_cb	=> [ "getline",	"",			\&cb_fix	],
    nl_0	=> [ "getline",	"\n",			0		],
    nl_1	=> [ "getline",	"\n",			1		],
    nl_2	=> [ "getline",	"\n",			2		],
    nl_cb	=> [ "getline",	"\n",			\&cb_fix	],
    );

# The child: parse one case and print one line for each row. A field is
# printed as "=" plus its text, undef is printed as "undef"
if (@ARGV) {
    my ($method, $data, $ser, %attr) = @{$case{$ARGV[0]}};
    my $csv = Text::CSV_XS->new ({ %attr, skip_empty_rows => $ser });
    my @row;
    if ($method eq "parse") {
	$csv->parse ($data) and push @row => [ $csv->fields ];
	}
    else {
	open my $fh, "<", $tfn or die "$tfn: $!\n";
	if ($method eq "getline") {
	    while (my $row = $csv->getline ($fh)) {
		push @row => [ @last = @$row ];
		@row > 9 and last;
		}
	    }
	elsif ($method eq "header") {
	    eval { $csv->header ($fh); };
	    }
	else {
	    @row = @{$csv->$method ($fh, $method eq "fragment" ? "row=1" : ()) || []};
	    }
	close $fh;
	}
    print join ("\t", "row", map { defined $_ ? "=$_" : "undef" } @$_), "\n" for @row;
    print "done\n";
    exit 0;
    }

require Test::More;
Test::More->import (tests => 47);

$ENV{PERL5LIB} = join $Config{path_sep} => @INC;
END { @ARGV or unlink $tfn; }

# Run a case. First test: did perl survive. Returns the rows
sub run_case {
    my ($name, $desc) = @_;
    open my $fh, ">", $tfn or die "$tfn: $!\n";
    binmode $fh;
    print   $fh $case{$name}[1];
    close   $fh;
    my @out = `"$^X" "$0" $name`;
    my $st  = $?;
    ok ($st == 0 && @out && $out[-1] eq "done\n", "$desc: perl survives") or
	diag ("child ended with status $st");
    my @row;
    foreach (@out) {
	s/^row// or next;
	chomp;
	push @row => [ map { $_ eq "undef" ? undef : substr $_, 1 } grep { length } split m/\t/ ];
	}
    return \@row;
    } # run_case

# Neither documentation nor test suite of 1.65 tell if an undef returned by
# the callback should be returned as undef or as "", so both are accepted
sub no_undef {
    [ map {[ map { defined $_ ? $_ : "" } @$_ ]} @{$_[0]} ];
    }

# 1. The callback from the documentation
#
#  "$csv->skip_empty_rows (sub { [ 42, $., undef, "empty" ] });"
#  "The callback is invoked and its result used instead."
{   my $r = run_case ("doc_plain", "Documented callback, no empty line");
    is_deeply ($r, [[qw( a b )],[qw( c d )]],			"All rows");

    foreach my $eol ("lf", "crlf") {
	$r = run_case ("doc_$eol", "Documented callback, empty line, $eol");
	is_deeply (no_undef ($r),
	    [[qw( a b )],[ 42, 2, "", "empty" ],[qw( c d )]],	"Row replaced");
	}
    }

# 2. Repeat the previous row, with blank_is_undef
#
#  "the blank_is_undef attribute will cause unquoted empty fields to be set
#   to undef"
#  "The callback is invoked and its result used instead."
{   my $r = run_case ("last_full", "Repeat a,b,c");
    is_deeply ($r, [[qw( a b c )],[qw( a b c )]],		"Row repeated");

    $r = run_case ("last_blank", "Repeat a,,c");
    is_deeply ($r->[0], [ "a", undef, "c" ],			"Blank is undef");
    is_deeply (no_undef ($r), [[ "a", "", "c" ],[ "a", "", "c" ]], "Row repeated");
    }

# 3. The other methods that parse
#
#  "The callback is invoked and its result used instead."
{   foreach my $m ("all", "fragment") {
	my $r = run_case ($m, "Single newline, $m");
	is_deeply (no_undef ($r), [[ 42, 2, "", "empty" ]],	"Row replaced");
	}

    # Open: the documentation of header () does not tell what should happen
    # if the first line is empty and skip_empty_rows is a callback
    run_case ("header", "Single newline, header");

    # Open: "This attribute is ineffective when using parse and fields", but
    # t/67_emptrow.t for this advisory expects the fields of the callback
    run_case ("parse", "Single newline, parse");
    }

# 4. Other values in the returned list
#
#  "The callback is invoked and its result used instead."
{   my $r = run_case ("defined", "All defined");
    is_deeply ($r, [[qw( a b )],[ 42, 2, "x", "empty" ],[qw( c d )]], "Row replaced");

    $r = run_case ("readonly", "Read-only string");
    is_deeply ($r, [[qw( a b )],[ 42, "abc" ],[qw( c d )]],	"Row replaced");

    $r = run_case ("hole", "Element that does not exist");
    is_deeply (no_undef ($r), [[qw( a b )],[ "", "x" ],[qw( c d )]], "Row replaced");

    # Not in the documentation of 1.65. Added for 1.66:
    #  "All references, booleans and objects are not allowed and are silently
    #   replaced with ""."
    $r = run_case ("ref", "Not a basic type: ref");
    is_deeply ($r, [[qw( a b )],[ 42, "" ],[qw( c d )]],	"Replaced ref with empty string");
    # "true" and "false" are not detectable as such in XS and silently replaced with "" or 1
    $r = run_case ("true",  "Boolean");
    is_deeply ($r, [[qw( a b )],[ 42, 1  ],[qw( c d )]],	"Replaced true with 1 string");
    $r = run_case ("false", "Boolean");
    is_deeply ($r, [[qw( a b )],[ 42, "" ],[qw( c d )]],	"Replaced false with '' string");

    # Open: the documentation has "sub { [] }" as example, but does not tell
    # what the result is for a list with no fields or with only one undef
    run_case ("one_undef", "Only one undef");
    run_case ("no_fields", "No fields");
    }

# 5. Empty file and file with a single newline
#
#  "This attribute defines the behavior for empty rows: an eol immediately
#   following the start of line."
# An empty file has no eol, so it has no empty row and there is no row at all
{   foreach my $ser (0, 1, 2, "cb") {
	my $r = run_case ("empty_$ser", "Empty file, skip_empty_rows $ser");
	is_deeply ($r, [],					"No rows");
	}

    #  0: "The result will be one single empty field."
    #  1: "The row will be skipped."
    #  2: "The parsing will stop as if an EOF was detected."
    # cb: "The callback is invoked and its result used instead."
    my %exp = (0 => [[ "" ]], 1 => [], 2 => [], cb => [[ 42, 2, "", "empty" ]]);
    foreach my $ser (0, 1, 2, "cb") {
	my $r = run_case ("nl_$ser", "Single newline, skip_empty_rows $ser");
	is_deeply (no_undef ($r), $exp{$ser},			"Rows as documented");
	}
    }

1;
