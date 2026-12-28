#!/pro/bin/perl

use 5.026001;
use warnings;

use Test::More;
use Data::Peek;
use Text::CSV_XS;

$| = 1;

sub show {
    my $s = shift;
    $s =~ s/\r/\\r/g;
    $s =~ s/\n/\\n/g;
    $s;
    } # show

sub rows {
    my ($attr, $data) = @_;
    my $csv = Text::CSV_XS->new ({ binary => 1, %$attr });
    open my $fh, "<", \$data or die "$!";
    my @r;
    while (my $row = $csv->getline ($fh)) {
	push @r, $row;
	}
    is (0 + $csv->error_diag, 2012, "ends with EOF: " . show ($data));
    @r;
    } # rows

sub non_empty {
    grep { @$_ > 1 || (@$_ == 1 && length $_->[0]) } @_;
    } # non_empty

# 1. A comment line ended by a bare CR must not hide the records after it
{   my @exp = (["id", "amount"], [1, 100], [2, 200]);
    for my $data ("id,amount\r#note\r1,100\r2,200\r",
		  "id,amount\r1,100\r#note\r2,200\r") {
	for my $eol (undef, "\r") {
	    my %attr = (comment_str => "#", defined $eol ? (eol => $eol) : ());
	    my @r = rows (\%attr, $data);
	    is_deeply (\@r, \@exp, "comment, eol " . (defined $eol ? "\\r" : "auto")
		. ": " . show ($data));
	    }
	}
    }

# 2. \r\r\n followed by other line endings must not lose data records
for my $data ("id,amt\r\r\n1,10\n2,20\n3,30\n4,40\n",
	      "id,amt\r\r\n1,10\r\n2,20\r\n3,30\r\n4,40\r\n") {
    my @exp = (["id", "amt"], [1, 10], [2, 20], [3, 30], [4, 40]);
    for my $ser (0, 1) {
	my @r = rows ({ skip_empty_rows => $ser }, $data);
	is_deeply ([ non_empty (@r) ], \@exp,
	    "skip_empty_rows $ser, data rows kept: " . show ($data));
	}
    }

# 3. The same lines must give the same records whatever came before them
{   my $head = join "" =>
	"Aardvark,snort\r\n", "\r\n", "Alpaca,spit\r\n", "Badger,growl\n",
	"Bat,screech\r\n", "Bear,roar\r", "Bee,buzz\r\n", "Camel,grunt\r\n";
    my $tail = join "" =>
	"Cobra,shh\r\r", "Crow,caw\r\n", "Deer,bellow\n", "Dolphin,click\r\n";
    my @tail = (["Cobra", "shh"], ["Crow", "caw"], ["Deer", "bellow"],
		["Dolphin", "click"]);
    my @head = (["Aardvark", "snort"], ["Alpaca", "spit"],
		["Badger", "growl"], ["Bat", "screech"], ["Bear", "roar"],
		["Bee", "buzz"], ["Camel", "grunt"]);

    my @r = rows ({ skip_empty_rows => 1 }, $tail);
    is_deeply (\@r, \@tail, "tail only");

    @r = rows ({ skip_empty_rows => 1 }, $head . $tail);
    is_deeply (\@r, [ @head, @tail ], "head + tail");
    }

# 4. skip_empty_rows => 2 (eof): getline stops at the first empty row
for (["id,amt\n\n1,10\n2,20\n",         [ ["id", "amt"] ]],
     ["id,amt\r\n\r\n1,10\r\n2,20\r\n", [ ["id", "amt"] ]],
     ["x\n\nab,c\nd\n",                 [ ["x"] ]],
     ["a\nb\n\nc\n",                    [ ["a"], ["b"] ]],
     ["\n,b\n",                         [ ]],
     ["\r,b\n",                         [ ]],
     ["\ra,b\n",                        [ ]],
     ["x\r\ra,b\r",                     [ ["x"] ]],
     ) {
    my ($data, $exp) = @$_;
    my @r = rows ({ skip_empty_rows => 2 }, $data);
    DDumper { __LINE__ , \@r };
    is_deeply (\@r, $exp, "skip_empty_rows 2: " . show ($data));
    }
done_testing;
__END__

# 5. allow_loose_escapes accepts a quoted field at the end of the input
for (['"a"', ["a"]], [qq{"a"\n}, ["a"]], ['"a",b', ["a", "b"]]) {
    my ($data, $exp) = @$_;
    my $csv = Text::CSV_XS->new ({ allow_loose_escapes => 1 });
    ok ($csv->parse ($data), "allow_loose_escapes parse: " . show ($data))
	or diag (0 + $csv->error_diag);
    is_deeply ([ $csv->fields ], $exp, "fields");
    }

# 6. \r\r where a record starts gives the same records as with eol => "\r"
for my $data ("\r\r", "\r\r\r", "\r\ry\r", "\r\r,b\n",
	      "x\r\n\r\ry\r\n", ("\r" x 1000) . "z\r",
	      "\"a\"\r\ry\r", "\"a\"\r\r,b\n") {
    my @auto = rows ({},             $data);
    my @cr   = rows ({ eol => "\r" }, $data);
    my $name = length $data > 30 ? "1000 CRs then z" : show ($data);
    is (scalar @auto, scalar @cr, "\\r\\r: as many records as with eol CR: $name");
    is_deeply (\@auto, \@cr, "\\r\\r: same records as with eol CR: $name");
    }
{   my @r = rows ({}, "x\n\r\r,b\n");
    is_deeply (\@r, [ ["x"], [""], [""], ["", "b"] ], "\\r\\r after an LF line");
    }

# 7. strict_eol does not report consistent bare CR line endings
foreach my $se (1, 2) {
    for (["a\rb\rc\r",   [ ["a"], ["b"], ["c"] ]],
	 ["a,b\rc,d\r",  [ ["a", "b"], ["c", "d"] ]],
	 ["\"a\"\rb\r",  [ ["a"], ["b"] ]],
	 ["a\r\rb\r",    [ ["a"], [""], ["b"] ]],
	 ["a\nb\n",      [ ["a"], ["b"] ]],
	 ["a\r\nb\r\n",  [ ["a"], ["b"] ]]) {
	my ($data, $exp) = @$_;
	my @w;
	local $SIG{__WARN__} = sub { push @w => @_ };
	my @r = rows ({ strict_eol => $se, auto_diag => 1 }, $data);
	is_deeply (\@r, $exp, "strict_eol $se: all records: " . show ($data));
	is (scalar @w, 0,     "strict_eol $se: no warning: " . show ($data));
	}
    }
{   my @w;
    local $SIG{__WARN__} = sub { push @w => @_ };
    my $data = "a\rb\nc\r";
    my $csv  = Text::CSV_XS->new ({ binary => 1, strict_eol => 1, auto_diag => 1 });
    open my $fh, "<", \$data or die "$!";
    1 while $csv->getline ($fh);
    like ("@w", qr{2016}, "strict_eol 1: mixed CR and LF still warns");
    }

done_testing;
