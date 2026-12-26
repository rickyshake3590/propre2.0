#!/usr/bin/perl
# ProPre2.0 timer server - Perl edition.
# Perl comes built into every Mac, so nothing needs to be installed.
# Does exactly what server.py does: same addresses, same rules, same timers.
#
#   perl server.pl            run in the foreground (Ctrl+C to stop)
#   perl server.pl --daemon   run in the background, logging to server.log
use strict;
use warnings;
use IO::Socket::INET;
use IO::Select;
use JSON::PP;
use Time::HiRes ();
use Digest::MD5 qw(md5_hex);
use FindBin qw($Bin);
use POSIX qw(setsid strftime);
use Sys::Hostname ();

my $ROOT = $Bin;

# Seconds since the Mac started. Used for every timer, because the time of day can jump when macOS corrects it.
sub mono { return Time::HiRes::clock_gettime(Time::HiRes::CLOCK_MONOTONIC()); }

my $PORT = $ENV{PROPRE_PORT} || 3000;
# Listens on the network so a second computer (e.g. E2) can mirror the output screen.
# Other computers are view-only: they can fetch the live state and output.html, nothing else.
# Set PROPRE_HOST=127.0.0.1 to keep the server private to this computer.
my $HOST = $ENV{PROPRE_HOST} || '0.0.0.0';
my $DATA = $ENV{PROPRE_DATA} || "$ROOT/timers.json";
my $OUTPUT_DATA = $ENV{PROPRE_OUTPUT_DATA} || "$ROOT/output-settings.json";   # this computer's screen choice
my $LINK_DATA = $ENV{PROPRE_LINK_DATA} || "$ROOT/link.json";                    # this computer's Link code
my $LEGACY_DB = "$ROOT/timers.db";   # timers from the old Python version are imported once

my @TYPES     = qw(countdown countup altar-call blank text);
my @POSITIONS = qw(top-left top-center top-right middle-left middle-center middle-right
                   bottom-left bottom-center bottom-right);
my @SIZES     = qw(extra-small small medium large);
my @COLOURS   = qw(white yellow red);
my @HIGHLIGHTS = qw(blue teal purple pink orange olive);   # dashboard only, never on the output
my @INSET_SIZES = qw(extra-small small medium);   # size of a small timer inside a big one
my %STATIC_TYPES = ('.html' => 'text/html; charset=utf-8', '.ttf' => 'font/ttf', '.js' => 'application/javascript; charset=utf-8');
my %REASON = (200 => 'OK', 201 => 'Created', 400 => 'Bad Request', 403 => 'Forbidden',
              404 => 'Not Found', 500 => 'Internal Server Error');

my $JSON = JSON::PP->new->utf8->allow_nonref->canonical;

my @timers;
my $next_id = 1;
my %live = (timer => undef, elapsed => 0, isRunning => 0, stamp => mono());

# Output window settings. "screen" is a screen's id (empty: automatic); "modes" is the resolution and frame rate
# wanted for each screen id. A change is only tried at first: unless it is kept in time, the old settings come back,
# so a picture that never appears cannot leave the operator stuck.
my $TRIAL_SECONDS = 15;
my $TEST_SECONDS  = 60;    # the test pattern goes away by itself, in case it is forgotten
my %output = (screen => '', modes => {});
my ($trial, $trial_ends, $test_ends, $identify) = (undef, 0, 0, 0);
my ($output_status, $output_seen) = (undef, 0);

# Link: two Macs that run the same timers. Each has its own full copy, so both carry on if the cable comes out.
# ProPre2.0.app passes messages between the two servers (app/Link.swift); all the decisions are made here.
#
# The timer list has a version, "$tver", and "@tpast" holds the versions it was made from. A list replaces the other
# Mac's list by itself only if it was made from it. Lists that were edited apart are left alone until a person
# chooses one. Clicks ("%session") are shared only while both Macs have the same list; the latest click wins.
my ($tver, @tpast) = (undef);
my %session = (ver => undef, state => undef, changed_at => undef, adj => 0);
# "live": this Mac may change things. Off is standby: it follows the other Mac and refuses every change made here.
# last: the Mac this one was paired with, kept after Unlink so that one click pairs them again.
# invite: a new id each time "Pair again" is pressed. The other Mac accepts each one once (invite_done).
my %link = (node => '', code => '', on => 0, live => 1, last => undef, host => '', invite => '', invite_done => '');
my %peer = (seen => 0, msg => undef, status => {}, app_seen => 0, near => 0, idle => 0);   # near: heard at all / idle: it is unlinked
my $attempt = 0;                         # goes up when somebody asks to search again
my ($force, $force_done) = ('', '');     # a "send my timers" request on its way out / the last one that came in
my $version_top = 0;                     # the highest version number seen on either Mac

# ---------------------------------------------------------------- storage

sub now_stamp { return strftime('%Y-%m-%d %H:%M:%S', gmtime()); }

sub norm {
    my ($r) = @_;
    return undef unless ref($r) eq 'HASH' && defined $r->{id} && defined $r->{name};
    return {
        id                => int($r->{id}),
        name              => "$r->{name}",       # the label on the dashboard
        # The header on the output. Timers from before the two were separate used their name, so they keep it.
        title             => (defined $r->{title} && !ref $r->{title} ? "$r->{title}" : "$r->{name}"),
        duration_seconds  => int($r->{duration_seconds} || 0),
        type              => (defined $r->{type} ? "$r->{type}" : 'countdown'),
        position          => (defined $r->{position} ? "$r->{position}" : 'middle-center'),
        size              => (defined $r->{size} ? "$r->{size}" : 'large'),
        colour            => (defined $r->{colour} ? "$r->{colour}" : 'white'),
        show_title        => (!defined $r->{show_title} || $r->{show_title} ? 1 : 0),
        show_current_time => ($r->{show_current_time} ? 1 : 0),
        count_over        => ($r->{count_over} ? 1 : 0),   # after 0:00 a countdown counts up in red
        text              => (defined $r->{text} && !ref $r->{text} ? "$r->{text}" : ''),
        inset_id          => (defined $r->{inset_id} && !ref $r->{inset_id} && $r->{inset_id} =~ /^\d+$/ ? 0 + $r->{inset_id} : undef),
        inset_position    => (defined $r->{inset_position} ? "$r->{inset_position}" : 'bottom-right'),
        inset_size        => (defined $r->{inset_size} ? "$r->{inset_size}" : 'small'),
        highlight         => (in_list($r->{highlight}, @HIGHLIGHTS) ? "$r->{highlight}" : ''),
        group_name        => substr(clean_text($r->{group_name}), 0, 30),
        created_at        => (defined $r->{created_at} ? "$r->{created_at}" : now_stamp()),
        updated_at        => (defined $r->{updated_at} ? "$r->{updated_at}" : now_stamp()),
    };
}

# Fresh values every time, so numbers are written as numbers and text as text.
sub out {
    my ($t) = @_;
    return {
        id                => 0 + $t->{id},
        name              => "$t->{name}",
        title             => "$t->{title}",
        duration_seconds  => 0 + $t->{duration_seconds},
        type              => "$t->{type}",
        position          => "$t->{position}",
        size              => "$t->{size}",
        colour            => "$t->{colour}",
        show_title        => ($t->{show_title} ? 1 : 0),
        show_current_time => ($t->{show_current_time} ? 1 : 0),
        count_over        => ($t->{count_over} ? 1 : 0),
        text              => "$t->{text}",
        inset_id          => (defined $t->{inset_id} ? 0 + $t->{inset_id} : undef),
        inset_position    => "$t->{inset_position}",
        inset_size        => "$t->{inset_size}",
        highlight         => "$t->{highlight}",
        group_name        => "$t->{group_name}",
        created_at        => "$t->{created_at}",
        updated_at        => "$t->{updated_at}",
    };
}

sub new_version { return ++$version_top . ".$link{node}"; }

sub saw_version {
    my ($v) = @_;
    $version_top = $1 if defined $v && $v =~ /\A(\d{1,12})\./ && $1 > $version_top;
}

# Same answer on both Macs: the higher number, then the higher computer id
sub version_cmp {
    my ($x, $y) = @_;
    my ($xn, $xi) = split /\./, (defined $x ? $x : '0.'), 2;
    my ($yn, $yi) = split /\./, (defined $y ? $y : '0.'), 2;
    return $xn <=> $yn || ($xi || '') cmp ($yi || '');
}

# Call after changing the timers
sub save {
    push @tpast, $tver if defined $tver;
    $tver = new_version();
    write_timers();
}

sub write_timers {
    splice @tpast, 0, @tpast - 300 if @tpast > 300;
    my $tmp = "$DATA.tmp";
    my $fh;
    unless (open($fh, '>:raw', $tmp)) { warn "Could not save timers: $!\n"; return; }
    print $fh JSON::PP->new->utf8->pretty->canonical->encode(
        { next_id => 0 + $next_id, version => $tver, past => \@tpast, timers => [ map { out($_) } @timers ] });
    close $fh;
    rename $tmp, $DATA or warn "Could not save timers: $!\n";
}

sub load_link {
    if (open(my $fh, '<:raw', $LINK_DATA)) {
        my $d = eval { JSON::PP->new->utf8->decode(do { local $/; <$fh> }) };
        if (ref($d) eq 'HASH' && ($d->{node} || '') =~ /\A[0-9a-f]{12}\z/) {
            %link = (node => $d->{node}, code => clean_code($d->{code}), on => ($d->{on} ? 1 : 0),
                     live => (!defined $d->{live} || $d->{live} ? 1 : 0));
            $link{on} = 0 unless length $link{code};
            $link{host} = clean_host($d->{host});
            my $last = $d->{last};
            $link{last} = { code => clean_code($last->{code}), name => clean_name($last->{name}), live => ($last->{live} ? 1 : 0) }
                if ref($last) eq 'HASH' && length clean_code($last->{code});
            for my $k (qw(invite invite_done)) { $link{$k} = is_invite($d->{$k}) ? $d->{$k} : ''; }
        }
    }
    return if length $link{node};
    $link{node} = substr(md5_hex(random_bytes()), 0, 12);
    save_link();
}

sub is_invite { my ($v) = @_; return defined $v && !ref $v && $v =~ /\A[0-9a-f]{16}\z/; }
# An IP address typed in by hand, with a port only if it is not the usual one
sub clean_host {
    my ($v) = @_;
    return '' if !defined $v || ref $v;
    $v =~ s/\s//g;
    return '' unless $v =~ /\A(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})(?::(\d{1,5}))?\z/;
    return (grep { $_ > 255 } $1, $2, $3, $4) || (defined $5 && ($5 < 1 || $5 > 65535)) ? '' : $v;
}
sub clean_name { my ($v) = @_; return defined $v && !ref $v ? substr("$v", 0, 60) : ''; }

sub standby { return $link{on} && !$link{live}; }

sub save_link {
    my $tmp = "$LINK_DATA.tmp";
    my $old = umask 077;   # the code is a password, so only this user can read the file
    my $ok = open(my $fh, '>:raw', $tmp);
    umask $old;
    unless ($ok) { warn "Could not save the Link code: $!\n"; return; }
    print $fh JSON::PP->new->utf8->pretty->canonical->encode(\%link);
    close $fh;
    rename $tmp, $LINK_DATA or warn "Could not save the Link code: $!\n";
}

sub random_bytes {
    open(my $fh, '<:raw', '/dev/urandom') or die "No random numbers: $!\n";
    read($fh, my $bytes, 32) == 32 or die "No random numbers\n";
    return $bytes;
}

# No letters or digits that look alike
my $CODE_LETTERS = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
sub new_code { return join '', map { substr($CODE_LETTERS, ord($_) % 32, 1) } split //, substr(random_bytes(), 0, 8); }
sub clean_code {
    my ($v) = @_;
    return '' if !defined $v || ref $v;
    $v = uc $v;
    $v =~ s/[\s-]//g;
    return $v =~ /\A[$CODE_LETTERS]{8}\z/ ? $v : '';
}

sub load_output {
    return unless open(my $fh, '<:raw', $OUTPUT_DATA);
    my $d = eval { JSON::PP->new->utf8->decode(do { local $/; <$fh> }) };
    my $clean = ref($d) eq 'HASH' ? clean_output($d->{screen}, $d->{modes}) : undef;
    if ($clean) { %output = %$clean; } else { warn "Could not read $OUTPUT_DATA - using the automatic screen.\n"; }
}

sub save_output {
    my $tmp = "$OUTPUT_DATA.tmp";
    my $fh;
    unless (open($fh, '>:raw', $tmp)) { warn "Could not save output settings: $!\n"; return; }
    print $fh JSON::PP->new->utf8->pretty->canonical->encode(\%output);
    close $fh;
    rename $tmp, $OUTPUT_DATA or warn "Could not save output settings: $!\n";
}

sub migrate_legacy {
    return 0 unless -f $LEGACY_DB;
    my $raw = '';
    eval {
        open(my $ph, '-|', 'sqlite3', '-json', $LEGACY_DB,
             'SELECT * FROM timers ORDER BY created_at ASC, id ASC') or die "no sqlite3\n";
        local $/;
        $raw = <$ph>;
        close $ph;
    };
    return 0 unless defined $raw && length $raw;
    my $rows = eval { JSON::PP->new->utf8->decode($raw) };
    return 0 unless ref($rows) eq 'ARRAY';
    my $count = 0;
    for my $r (@$rows) {
        my $t = norm($r) or next;
        push @timers, $t;
        $next_id = $t->{id} + 1 if $t->{id} >= $next_id;
        $count++;
    }
    return $count;
}

sub is_version { my ($v) = @_; return defined $v && !ref $v && $v =~ /\A\d{1,12}\.[0-9a-f]{0,16}\z/ ? 1 : 0; }

sub load_timers {
    if (-f $DATA) {
        my $text = do { local $/; open(my $fh, '<:raw', $DATA) or die "Cannot read $DATA: $!\n"; <$fh> };
        my $d = eval { JSON::PP->new->utf8->decode($text) };
        if (ref($d) eq 'HASH') {
            for my $r (@{ $d->{timers} || [] }) {
                my $t = norm($r) or next;
                push @timers, $t;
                $next_id = $t->{id} + 1 if $t->{id} >= $next_id;
            }
            $next_id = $d->{next_id} if defined $d->{next_id} && $d->{next_id} > $next_id;
            if (is_version($d->{version})) {
                $tver = $d->{version};
                @tpast = grep { is_version($_) } @{ ref($d->{past}) eq 'ARRAY' ? $d->{past} : [] };
                saw_version($_) for $tver, @tpast;
            }
        } else {
            warn "Could not read $DATA - starting with no timers.\n";
        }
    } else {
        my $n = migrate_legacy();
        if ($n) { print "Imported $n timer(s) from timers.db\n"; save(); }
    }
    $tver = new_version() unless defined $tver;
}

# ---------------------------------------------------------------- helpers

sub parse_int {
    my ($v) = @_;
    return undef if !defined $v || ref $v;
    return undef unless $v =~ /^\s*[+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?\s*$/;
    return int($v);
}

sub in_list {
    my ($v, @list) = @_;
    return 0 if !defined $v || ref $v;
    for my $x (@list) { return 1 if $x eq $v; }
    return 0;
}

# A colour is a preset name or a #rrggbb value from the colour wheel
sub valid_colour {
    my ($v) = @_;
    return 0 if !defined $v || ref $v;
    return 1 if in_list($v, @COLOURS);
    return $v =~ m{\A#[0-9a-fA-F]{6}\z} ? 1 : 0;
}

sub json_reply { my ($status, $data) = @_; return ($status, 'application/json', $JSON->encode($data)); }
sub err        { my ($status, $msg) = @_; return json_reply($status, { error => $msg }); }
sub forbid     { return err(403, 'Only the main computer can do that'); }

# Countup, blank and text slides have no length, so 0 is allowed for them; the other types need at least 1 second
sub min_duration { my ($type) = @_; return ($type eq 'countup' || $type eq 'blank' || $type eq 'text') ? 0 : 1; }

sub clean_text {
    my ($v) = @_;
    return '' if !defined $v || ref $v;
    $v =~ s/^\s+|\s+$//g;
    return $v;
}

# A small timer goes inside a big one. It must be a countdown, countup or altar call, not the big timer itself,
# and it can have a small timer of its own, as long as the chain never loops back. Returns (id or undef, error or undef).
sub check_inset {
    my ($val, $self) = @_;
    return (undef, undef) if !defined $val || (!ref $val && $val eq '');
    return (undef, 'Small timer must be a timer number') if ref $val || $val !~ /^\s*\d+\s*$/;
    my $target = find_timer(int $val) or return (undef, 'Small timer not found');
    return (undef, 'A timer cannot be its own small timer') if defined $self && $target->{id} == $self;
    return (undef, 'Blank and text slides cannot be a small timer') if $target->{type} eq 'blank' || $target->{type} eq 'text';
    for my $o (@timers) {
        next if defined $self && $o->{id} == $self;
        return (undef, 'That timer is already the small timer of another timer')
            if defined $o->{inset_id} && $o->{inset_id} == $target->{id};
    }
    # Walk down from the chosen timer: reaching this timer again would make a loop
    my $cur = $target;
    for (1 .. 50) {
        last unless defined $cur;
        return (undef, 'A small timer cannot contain the timer that holds it') if defined $self && $cur->{id} == $self;
        $cur = defined $cur->{inset_id} ? find_timer($cur->{inset_id}) : undef;
    }
    return (int $val, undef);
}

# The live state holds a chain: the shown timer's small timer, its small timer, and so on
sub norm_node {
    my ($n, $depth) = @_;
    $depth ||= 0;
    return undef unless ref($n) eq 'HASH' && ref($n->{timer}) eq 'HASH' && $depth < 8;
    my $el = $n->{elapsed};
    my $e = (defined $el && !ref $el && $el =~ /^\s*-?[\d.]+(?:[eE][+-]?\d+)?\s*$/) ? 0 + $el : 0;
    return { timer => $n->{timer}, elapsed => $e, isRunning => ($n->{isRunning} ? 1 : 0),
             inset => norm_node($n->{inset}, $depth + 1) };
}

sub out_node {
    my ($n, $now) = @_;
    return undef unless $n;
    return { timer => $n->{timer},
             elapsed => 0 + ($n->{elapsed} + ($n->{isRunning} ? $now - $live{stamp} : 0)),
             isRunning => ($n->{isRunning} ? JSON::PP::true : JSON::PP::false),
             inset => out_node($n->{inset}, $now) };
}

# Returns the settings if they are valid, or undef
sub clean_output {
    my ($screen, $modes) = @_;
    $screen = '' unless defined $screen;
    return undef if ref $screen || $screen !~ /\A[0-9A-Fa-f-]{0,40}\z/ || ref($modes) ne 'HASH';
    my %m;
    for my $id (keys %$modes) {
        my $v = $modes->{$id};
        return undef unless $id =~ /\A[0-9A-Fa-f-]{1,40}\z/;
        return undef unless defined $v && !ref $v && $v =~ /\A\d{2,5}x\d{2,5}\@\d{1,3}\.\d\di?\z/;
        $m{$id} = "$v";
    }
    return { screen => "$screen", modes => \%m };
}

sub output_now {
    $trial = undef if $trial && mono() >= $trial_ends;
    return $trial || \%output;
}

sub output_reply {
    my $now = mono();
    my $use = output_now();
    return json_reply(200, {
        settings => $use,
        trial    => ($trial ? 0 + ($trial_ends - $now) : undef),
        test     => ($test_ends > $now ? JSON::PP::true : JSON::PP::false),
        running  => ($output_status && $now - $output_seen < 4 ? JSON::PP::true : JSON::PP::false),
        status   => $output_status });
}

# ---------------------------------------------------------------- the running timers, shared by every dashboard

# What the dashboard keeps: order, selected timer, open small timers, and for each timer that is not at rest
# its elapsed seconds (e), running (r), paused (p) and start time to show (c). Returns undef if it is not valid.
sub clean_session {
    my ($d) = @_;
    return undef unless ref($d) eq 'HASH' && ref($d->{run} || {}) eq 'HASH';
    my $ids = sub { [ map { 0 + $_ } grep { defined $_ && !ref $_ && /\A\d{1,9}\z/ } @{ ref($_[0]) eq 'ARRAY' ? $_[0] : [] } ] };
    my %run;
    for my $id (keys %{ $d->{run} || {} }) {
        my $r = $d->{run}{$id};
        return undef unless $id =~ /\A\d{1,9}\z/ && ref($r) eq 'HASH';
        my $e = $r->{e};
        $e = 0 unless defined $e && !ref $e && $e =~ /\A-?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?\z/;
        $run{$id} = { e => 0 + $e, r => ($r->{r} ? 1 : 0), p => ($r->{p} ? 1 : 0),
                      c => (defined $r->{c} && !ref $r->{c} ? substr("$r->{c}", 0, 20) : undef) };
    }
    my ($sel) = @{ $ids->([ $d->{selected} ]) };
    return { order => $ids->($d->{order}), open => $ids->($d->{open}), selected => $sel,
             cleared => ($d->{cleared} ? 1 : 0), off => ($d->{off} ? 1 : 0), run => \%run };
}

# The live picture and the session share one time stamp, $live{stamp}
sub session_now {
    my $s = $session{state} or return undef;
    my $add = mono() - $live{stamp};
    return { %$s, run => { map { my $r = $s->{run}{$_}; ($_ => { %$r, e => 0 + ($r->{e} + ($r->{r} ? $add : 0)) }) } keys %{ $s->{run} } } };
}

sub live_now {
    my $now = mono();
    return { timer => $live{timer}, elapsed => 0 + ($live{elapsed} + ($live{isRunning} ? $now - $live{stamp} : 0)),
             isRunning => ($live{isRunning} ? JSON::PP::true : JSON::PP::false), inset => out_node($live{inset}, $now),
             off => ($live{off} ? JSON::PP::true : JSON::PP::false) };   # off: the output window shows black, and stays open
}

sub set_live {
    my ($d) = @_;
    my $t = $d->{timer};
    $t = undef unless ref($t) eq 'HASH' && %$t;
    my $el = $d->{elapsed};
    $el = (defined $el && !ref $el && $el =~ /^\s*-?[\d.]+(?:[eE][+-]?\d+)?\s*$/) ? 0 + $el : 0;
    # The small timers inside the shown timer share the same time stamp
    %live = (timer => $t, elapsed => $el, isRunning => ($d->{isRunning} ? 1 : 0), stamp => mono(), inset => norm_node($d->{inset}), off => ($d->{off} ? 1 : 0));
}

# adj goes up when only the clock was corrected, so dashboards take the new times
sub session_key { return defined $session{ver} ? "$session{ver}/$session{adj}" : ''; }

# A dashboard says what it has, and gets back whatever is newer
sub session_reply {
    my ($body) = @_;
    my %reply = (session_key => session_key(), timers_version => $tver, link => link_status());
    $reply{session} = session_now() if defined $session{ver} && ($body->{session_key} || '') ne $reply{session_key};
    $reply{timers} = [ map { out($_) } @timers ] if ($body->{timers_version} || '') ne $tver;
    return json_reply(200, \%reply);
}

# ---------------------------------------------------------------- Link

sub same_timers {
    my ($x, $y) = @_;
    my $flat = sub { $JSON->encode([ map { my %t = %{ out($_) }; delete @t{qw(created_at updated_at)}; \%t } sort { $a->{id} <=> $b->{id} } @{ $_[0] } ]) };
    return $flat->($x) eq $flat->($y);
}

# Keeps a dated copy of the timers next to the timers file. False if that failed, and then nothing may be replaced.
sub backup_timers {
    my ($why) = @_;
    return 1 unless @timers;
    my $file = $DATA;
    $file =~ s/(\.json)?\z/strftime("-before-$why-%Y%m%d-%H%M%S.json", localtime())/e;
    my $fh;
    if (open($fh, '>:raw', $file)
        && print($fh JSON::PP->new->utf8->pretty->canonical->encode({ next_id => 0 + $next_id, timers => [ map { out($_) } @timers ] }))
        && close($fh)) { return 1; }
    warn "Could not back up the timers: $!\n";
    return 0;
}

# Timers from a bundle file. They get new ids, so they never mix with timers that are already here or running.
# The whole file is checked before anything changes. Returns an error text, or undef when done.
sub import_timers {
    my ($list, $replace) = @_;
    return 'This file has no timers in it.' unless ref($list) eq 'ARRAY' && @$list;
    return 'This file has too many timers (at most 500).' if @$list > 500;
    my (@new, %new_id);
    my $id = $next_id;
    for my $r (@$list) {
        return 'This is not a ProPre2.0 timer bundle.'
            unless ref($r) eq 'HASH' && defined $r->{id} && !ref $r->{id} && $r->{id} =~ /\A\d{1,9}\z/ && !$new_id{$r->{id}}
                && clean_text($r->{name}) ne '' && (!defined $r->{duration_seconds} || (!ref $r->{duration_seconds} && $r->{duration_seconds} =~ /\A\d{1,7}\z/));
        my $t = peer_timer($r) or return 'This is not a ProPre2.0 timer bundle.';
        $t->{name}  = substr(clean_text($t->{name}), 0, 60);
        $t->{title} = substr(clean_text($t->{title}), 0, 60);
        return "The timer \"$t->{name}\" in this file has no length." if $t->{duration_seconds} < min_duration($t->{type});
        $new_id{$t->{id}} = $id;
        $t->{id} = $id++;
        push @new, $t;
    }
    # Small timers follow their big timer. A small timer has one big timer, and never holds itself.
    my (%by_id, %used);
    $by_id{$_->{id}} = $_ for @new;
    for my $t (@new) {
        my $small = defined $t->{inset_id} ? $new_id{$t->{inset_id}} : undef;
        $t->{inset_id} = undef;
        next if !defined $small || $used{$small} || $t->{type} =~ /\A(?:text|blank)\z/ || $by_id{$small}{type} =~ /\A(?:text|blank)\z/;
        my $loop = 0;
        for (my $x = $small; defined $x; $x = $by_id{$x}{inset_id}) { if ($x == $t->{id}) { $loop = 1; last; } }
        next if $loop;
        $t->{inset_id} = $small;
        $used{$small} = 1;
    }
    return 'Your timers could not be backed up, so nothing was changed.' if $replace && !backup_timers('import');
    @timers = $replace ? @new : (@timers, @new);
    $next_id = $id;
    save();
    return undef;
}

sub take_timers {
    my ($msg, $list, $backup) = @_;
    return 0 if $backup && !backup_timers('link');
    my %seen;
    @tpast = grep { !$seen{$_}++ } @tpast, $tver, grep { is_version($_) } @{ $msg->{past} };
    @timers = @$list;
    $tver = $msg->{tver};
    @tpast = grep { $_ ne $tver } @tpast;
    for ($msg->{next_id}, map { $_->{id} + 1 } @timers) { $next_id = $_ if defined $_ && !ref $_ && /\A\d{1,9}\z/ && $_ > $next_id; }
    write_timers();
    return 1;
}

# A timer from the other Mac, with anything unexpected replaced by its normal value
sub peer_timer {
    my $t = norm($_[0]) or return undef;
    $t->{type}           = 'countdown'     unless in_list($t->{type}, @TYPES);
    $t->{position}       = 'middle-center' unless in_list($t->{position}, @POSITIONS);
    $t->{size}           = 'large'         unless in_list($t->{size}, @SIZES);
    $t->{colour}         = 'white'         unless valid_colour($t->{colour});
    $t->{inset_position} = 'bottom-right'  unless in_list($t->{inset_position}, @POSITIONS);
    $t->{inset_size}     = 'small'         unless in_list($t->{inset_size}, @INSET_SIZES);
    return $t;
}

# The name of the big screen the output is on now, or '' when there is none
sub screen_name {
    return '' unless ref($output_status) eq 'HASH' && mono() - $output_seen < 4 && length($output_status->{output} || '');
    for my $s (@{ ref($output_status->{screens}) eq 'ARRAY' ? $output_status->{screens} : [] }) {
        return clean_name($s->{name}) || 'Screen' if ref($s) eq 'HASH' && ($s->{id} || '') eq $output_status->{output};
    }
    return '';
}

sub link_message {
    return { node => $link{node}, tver => $tver, past => \@tpast, next_id => 0 + $next_id, timers => [ map { out($_) } @timers ],
             sver => $session{ver}, session => session_now(), live => live_now(), force => $force, invite => $link{invite}, screen => screen_name(), may_change => $link{live},
             age => (defined $session{changed_at} ? 0 + (mono() - $session{changed_at}) : undef) };
}

# Goes up when there is news for the other Mac
sub link_key { return join '|', $link{live}, $tver, (defined $session{ver} ? $session{ver} : ''), $force, $link{invite}, $link{on}, screen_name(); }

sub take_message {
    my ($msg, $by_hand) = @_;
    return unless ref($msg) eq 'HASH' && is_version($msg->{tver}) && ref($msg->{timers}) eq 'ARRAY';
    return if !defined $msg->{node} || ref $msg->{node} || $msg->{node} !~ /\A[0-9a-f]{12}\z/ || $msg->{node} eq $link{node};
    $msg->{past} = [] unless ref($msg->{past}) eq 'ARRAY';
    my @list = grep { defined } map { peer_timer($_) } @{ $msg->{timers} };
    saw_version($_) for $msg->{tver}, (is_version($msg->{sver}) ? $msg->{sver} : ());

    if ($msg->{tver} ne $tver) {
        my $forced = $by_hand;
        if (defined $msg->{force} && !ref $msg->{force} && length $msg->{force} && $msg->{force} ne $force_done) {
            $force_done = $msg->{force};
            $forced = 1;
        }
        if ($forced) {
            take_timers($msg, \@list, 1) or return;
            @session{qw(ver state changed_at)} = (undef, undef, undef);   # take its running timers as well
        } elsif (same_timers(\@timers, \@list)) {
            # The same timers under two versions: both Macs settle on the higher one
            if (version_cmp($msg->{tver}, $tver) > 0) { take_timers($msg, \@list, 0); }
        } elsif (grep { defined $_ && $_ eq $tver } @{ $msg->{past} }) {
            take_timers($msg, \@list, 0);
        }
    }
    $peer{instep} = $msg->{tver} eq $tver ? 1 : 0;
    # One of us still has to follow the other: not a real difference
    $peer{differ} = !$peer{instep} && !same_timers(\@timers, \@list) && !(grep { $_ eq $msg->{tver} } @tpast) ? 1 : 0;
    $force = '' if $peer{instep};
    return unless $peer{instep} && is_version($msg->{sver});

    my $theirs = clean_session($msg->{session}) or return;
    my $age = $msg->{age};
    $age = undef if ref $age || (defined $age && $age !~ /\A\d+(?:\.\d+)?(?:[eE][+-]?\d+)?\z/);
    my $take;
    if (defined $session{ver} && $session{ver} eq $msg->{sver}) {
        # Same clicks: the Mac with the lower id keeps the time, and the other follows it
        return unless $msg->{node} lt $link{node};
        my $mine = session_now()->{run};
        return unless grep { $theirs->{run}{$_}{r} && $mine->{$_} && abs($mine->{$_}{e} - $theirs->{run}{$_}{e}) > 0.08 } keys %{ $theirs->{run} };
        $session{adj}++;
        $take = 1;
    } elsif (!defined $session{ver}) {
        $take = 1;
    } else {
        my $my_age = defined $session{changed_at} ? mono() - $session{changed_at} : undef;
        if (defined $age && defined $my_age && abs($age - $my_age) > 0.25) { $take = $age < $my_age; }
        elsif (defined $age != defined $my_age) { $take = defined $age; }
        else { $take = version_cmp($msg->{sver}, $session{ver}) > 0; }   # clicked at the same moment
    }
    return unless $take;
    set_live(ref($msg->{live}) eq 'HASH' ? $msg->{live} : {});
    @session{qw(ver state changed_at)} = ($msg->{sver}, $theirs, defined $age ? mono() - $age : undef);
}

sub link_status {
    my $now = mono();
    my $st = $peer{status};
    my $up = $link{on} && $st->{connected} && $now - $peer{app_seen} < 3 && $peer{msg} && $now - $peer{seen} < 4;
    my $text = sub { my ($v) = @_; return defined $v && !ref $v ? substr("$v", 0, 200) : ''; };
    return { available => ($now - $peer{app_seen} < 3 && $peer{app_seen} ? JSON::PP::true : JSON::PP::false),
             on => ($link{on} ? JSON::PP::true : JSON::PP::false), code => $link{code},
             searching => ($st->{searching} ? JSON::PP::true : JSON::PP::false), gave_up => ($st->{gave_up} ? JSON::PP::true : JSON::PP::false),
             address => clean_host($st->{address}), host => $link{host},
             last => ($link{last} ? { name => $link{last}{name}, same => ($link{last}{code} eq $link{code} ? JSON::PP::true : JSON::PP::false) } : undef),
             near => ($st->{connected} && $now - $peer{app_seen} < 3 && $now - $peer{near} < 4 ? JSON::PP::true : JSON::PP::false),
             other_off => ($st->{connected} && $now - $peer{idle} < 4 ? JSON::PP::true : JSON::PP::false),
             connected => ($up ? JSON::PP::true : JSON::PP::false),
             name => $text->($st->{name}) || ($link{last} && (!$link{on} || $link{last}{code} eq $link{code}) ? $link{last}{name} : ''), wired => ($st->{wired} ? JSON::PP::true : JSON::PP::false), problem => $text->($st->{problem}),
             live => (standby() ? JSON::PP::false : JSON::PP::true),
             other_live => ($up && $peer{msg}{may_change} ? JSON::PP::true : JSON::PP::false),
             other_screen => ($up ? clean_name($peer{msg}{screen}) : ''),
             differ => ($up && $peer{differ} ? JSON::PP::true : JSON::PP::false),
             mine => scalar(@timers), theirs => ($up ? scalar @{ $peer{msg}{timers} } : 0) };
}

sub link_action {
    my ($what, $body) = @_;
    if ($what eq 'exchange') {   # from ProPre2.0.app, many times a second
        ($peer{app_seen}, $peer{status}) = (mono(), ref($body->{status}) eq 'HASH' ? $body->{status} : {});
        my $msg = ref($body->{message}) eq 'HASH' ? $body->{message} : undef;
        if ($msg) {
            $peer{near} = mono();
            $peer{idle} = $msg->{idle} ? mono() : 0;
            ($peer{seen}, $peer{msg}) = (0, undef) if $msg->{idle};
            # Somebody pressed "Pair again" on the other Mac. Its message can only get here with the code of the last pairing.
            if (is_invite($msg->{invite}) && $msg->{invite} ne $link{invite_done}) {
                $link{invite_done} = $msg->{invite};
                if (!$link{on} && $link{last}) { @link{qw(code on live)} = ($link{last}{code}, 1, ($msg->{may_change} ? 0 : 1)); }
                save_link();
            }
        }
        if ($link{on} && $msg && ref($msg->{timers}) eq 'ARRAY') {
            ($peer{seen}, $peer{msg}) = (mono(), $msg);
            my $name = clean_name($peer{status}{name});
            if (length $name && (!$link{last} || $link{last}{code} ne $link{code} || $link{last}{name} ne $name)) {
                $link{last} = { code => $link{code}, name => $name, live => $link{live} };
                save_link();
            }
            take_message($msg);
        }
        my $key = link_key();
        # Unlinked, but paired before: keep in touch with that Mac without sharing anything, so one click there or here is enough
        my $idle = !$link{on} && $link{last};
        return json_reply(200, { on => ($link{on} || $idle ? JSON::PP::true : JSON::PP::false), code => ($idle ? $link{last}{code} : $link{code}),
                                 node => $link{node}, key => $key, attempt => $attempt, host => $link{host},
                                 ($body->{beat} || ($body->{key} || '') ne $key
                                    ? (message => ($link{on} ? link_message() : { idle => 1, node => $link{node} })) : ()) });
    }
    if ($what eq 'live') {
        $link{live} = $body->{on} ? 1 : 0;
        save_link();
        return json_reply(200, link_status());
    }
    # Search again, or connect to an IP address when searching does not find the other Mac
    if ($what eq 'retry') {
        return err(400, 'Link is off.') unless $link{on};
        if (exists $body->{host}) {
            my $host = clean_host($body->{host});
            return err(400, 'That is not an IP address. It looks like 192.168.1.20.') unless length $host;
            return err(400, 'That is the address of this Mac. Type the address of the other one.') if $host eq clean_host($peer{status}{address});
            $link{host} = $host;
            save_link();
        }
        $attempt++;
        $peer{status} = { %{ $peer{status} }, gave_up => 0, searching => 1 };   # until the app says how it is going
        return json_reply(200, link_status());
    }
    # The Mac that makes the code starts live, and the one that joins starts on standby
    if ($what eq 'start') { @link{qw(code on live)} = (new_code(), 1, 1); @link{qw(invite host)} = ('', ''); }
    elsif ($what eq 'join') {
        my $code = clean_code($body->{code});
        return err(400, 'That is not a Link code. It has 8 letters and numbers.') unless length $code;
        @link{qw(code on live)} = ($code, 1, 0);
        @link{qw(invite host)} = ('', '');
    }
    elsif ($what eq 'leave') {
        $link{last}{live} = $link{live} if $link{last} && $link{last}{code} eq $link{code};   # the same role next time
        @link{qw(code on live invite)} = ('', 0, 1, '');
    }
    elsif ($what eq 'again') {
        return err(400, 'No Mac was paired before. Make a Link code first.') unless $link{last};
        @link{qw(code on live)} = ($link{last}{code}, 1, $link{last}{live}) unless $link{on} && $link{code} eq $link{last}{code};
        $link{invite} = substr(md5_hex(random_bytes()), 0, 16);
        $attempt++;
        $peer{status} = { %{ $peer{status} }, gave_up => 0 };
    }
    elsif ($what eq 'forget') { @link{qw(last host)} = (undef, ''); }
    elsif ($what eq 'send' || $what eq 'fetch') {
        return err(400, 'The other Mac is not connected') unless link_status()->{connected};
        return err(400, 'This Mac is on standby. Press the green button to go live first.') if $what eq 'send' && standby();
        if ($what eq 'send') { $force = new_version(); }
        else { take_message($peer{msg}, 1); }
        return json_reply(200, link_status());
    }
    else { return err(404, 'Not found'); }
    @peer{qw(seen msg differ instep)} = (0, undef, 0, 0);
    $force = '';
    save_link();
    return json_reply(200, link_status());
}

sub parse_body {
    my ($raw) = @_;
    $raw = '{}' unless defined $raw && length $raw;
    my $d = eval { $JSON->decode($raw) };
    return ref($d) eq 'HASH' ? $d : undef;
}

sub local_hostname {
    if ($^O eq 'darwin') {
        my $n = `/usr/sbin/scutil --get LocalHostName 2>/dev/null`;
        if (defined $n) { $n =~ s/^\s+|\s+$//g; return "$n.local" if length $n; }
    }
    return Sys::Hostname::hostname();
}

sub local_addresses {
    my @found;
    my $text = `/sbin/ifconfig 2>/dev/null` || `ifconfig 2>/dev/null` || '';
    while ($text =~ /\binet (\d+\.\d+\.\d+\.\d+)/g) {
        my $ip = $1;
        next if $ip =~ /^127\./;
        push @found, $ip unless grep { $_ eq $ip } @found;
    }
    return \@found;
}

# ---------------------------------------------------------------- routing

sub serve_static {
    my ($path, $local) = @_;
    my $rel = $path eq '/' ? 'index.html' : $path;
    $rel =~ s/%([0-9a-fA-F]{2})/chr(hex($1))/eg;
    $rel =~ s{^/+}{};
    return forbid() if !$local && !($rel eq 'output.html' || $rel =~ m{^fonts/});
    return err(404, 'Not found') if $rel =~ m{(?:^|/)\.\.(?:/|$)} || $rel =~ /\0/ || $rel =~ m{\\};
    my ($ext) = $rel =~ /(\.[^.\/]+)$/;
    my $ctype = defined $ext ? $STATIC_TYPES{lc $ext} : undef;
    my $file = "$ROOT/$rel";
    return err(404, 'Not found') unless defined $ctype && -f $file;
    my $data = do { local $/; open(my $fh, '<:raw', $file) or return err(404, 'Not found'); <$fh> };
    return (200, $ctype, $data);
}

sub find_timer {
    my ($id) = @_;
    return undef unless defined $id;
    for my $t (@timers) { return $t if $t->{id} == $id; }
    return undef;
}

sub route {
    my ($method, $path, $rawbody, $local) = @_;

    if ($method eq 'GET') {
        if ($path eq '/api/network') {
            return forbid() unless $local;
            return json_reply(200, { hostname => local_hostname(), addresses => local_addresses(), port => 0 + $PORT });
        }
        if ($path eq '/api/timers') {
            return forbid() unless $local;
            return json_reply(200, [ map { out($_) } @timers ]);
        }
        if ($path eq '/api/live') {
            return json_reply(200, live_now());
        }
        if ($path eq '/api/output') {
            return forbid() unless $local;
            return output_reply();
        }
        return serve_static($path, $local);
    }

    return forbid() unless $local;
    return err(403, 'This Mac is on standby. Press the green button to go live first.') if standby() && $path =~ m{^/api/timers};

    if ($method eq 'POST') {
        my $body = parse_body($rawbody) or return err(400, 'Invalid JSON');

        if ($path eq '/api/live') {
            if (exists $body->{session}) {
                # From a dashboard. If something newer is here already, the dashboard gets that instead.
                my $clean = clean_session($body->{session}) or return err(400, 'Invalid session');
                my $have = $session{ver};
                return session_reply({}) if standby() && $body->{changed};
                return session_reply($body) if defined $have && ($body->{session_key} || '') !~ m{\A\Q$have\E/};
                if ($body->{changed} || !defined $have) {
                    set_live($body);
                    # A dashboard that has just opened did not click anything, so it must not win over the other Mac
                    @session{qw(ver state changed_at)} = (new_version(), $clean, $body->{changed} ? mono() : undef);
                }
                return json_reply(200, { session_key => session_key(), taken => JSON::PP::true });
            }
            set_live($body);
            return json_reply(200, { success => JSON::PP::true });
        }
        return session_reply($body) if $path eq '/api/session';
        return link_action($1, $body) if $path =~ m{^/api/link/([a-z]+)$};
        if ($path eq '/api/output/status') {   # from the output window, twice a second
            ($output_status, $output_seen) = ($body, mono());
            my $use = output_now();
            return json_reply(200, { %$use, identify => 0 + $identify,
                                     test => ($test_ends > $output_seen ? JSON::PP::true : JSON::PP::false) });
        }
        if ($path eq '/api/output/try') {
            my $clean = clean_output($body->{screen}, $body->{modes}) or return err(400, 'Invalid output settings');
            ($trial, $trial_ends) = ($clean, mono() + $TRIAL_SECONDS);
            return output_reply();
        }
        if ($path eq '/api/output/keep') {
            output_now();
            return err(400, 'Too late: the old settings are already back') unless $trial;
            %output = %$trial;
            $trial = undef;
            save_output();
            return output_reply();
        }
        if ($path eq '/api/output/undo')     { $trial = undef; return output_reply(); }
        if ($path eq '/api/output/identify') { $identify++; return output_reply(); }
        if ($path eq '/api/output/test') {
            $test_ends = $body->{on} ? mono() + $TEST_SECONDS : 0;
            return output_reply();
        }
        if ($path eq '/api/timers/import') {
            my $problem = import_timers($body->{timers}, $body->{replace});
            return err(400, $problem) if defined $problem;
            return json_reply(200, { timers => [ map { out($_) } @timers ] });
        }
        return err(404, 'Not found') unless $path eq '/api/timers';

        my $name = $body->{name};
        return err(400, 'Timer name is required')
            if !defined $name || ref $name || $name =~ /^\s*$/;
        $name =~ s/^\s+|\s+$//g;

        my $title = exists $body->{title} ? clean_text($body->{title}) : $name;

        my $type = $body->{type}; $type = 'countdown' if !defined $type || (!ref $type && $type eq '');
        return err(400, 'Type must be one of: ' . join(', ', @TYPES)) unless in_list($type, @TYPES);

        my $duration = parse_int($body->{duration_seconds});
        my $minimum = min_duration($type);
        return err(400, "Duration must be at least $minimum second(s)")
            if !defined $duration || $duration < $minimum;

        my $position = $body->{position};
        return err(400, 'Position must be one of: ' . join(', ', @POSITIONS)) unless in_list($position, @POSITIONS);

        my $size = $body->{size}; $size = 'large' if !defined $size || (!ref $size && $size eq '');
        return err(400, 'Size must be one of: ' . join(', ', @SIZES)) unless in_list($size, @SIZES);

        my $colour = $body->{colour}; $colour = 'white' if !defined $colour || (!ref $colour && $colour eq '');
        return err(400, 'Colour must be a preset (' . join(', ', @COLOURS) . ') or a #rrggbb value') unless valid_colour($colour);

        $colour = lc $colour if $colour =~ m{\A#};

        my $show_title = exists $body->{show_title} ? ($body->{show_title} ? 1 : 0) : 1;
        my $show_time  = $body->{show_current_time} ? 1 : 0;

        my $text = clean_text($body->{text});
        return err(400, 'Text is required for a text slide') if $type eq 'text' && $text eq '';
        return err(400, 'Text must be 300 characters or fewer') if length($text) > 300;

        my ($inset, $inset_err) = check_inset($body->{inset_id}, undef);
        return err(400, $inset_err) if defined $inset_err;
        my $inset_pos = $body->{inset_position};
        $inset_pos = 'bottom-right' if !defined $inset_pos || (!ref $inset_pos && $inset_pos eq '');
        return err(400, 'Small timer position must be one of: ' . join(', ', @POSITIONS)) unless in_list($inset_pos, @POSITIONS);
        my $inset_size = $body->{inset_size};
        $inset_size = 'small' if !defined $inset_size || (!ref $inset_size && $inset_size eq '');
        return err(400, 'Small timer size must be one of: ' . join(', ', @INSET_SIZES)) unless in_list($inset_size, @INSET_SIZES);

        my ($highlight, $group) = (clean_text($body->{highlight}), clean_text($body->{group_name}));
        return err(400, 'Highlight must be one of: ' . join(', ', @HIGHLIGHTS)) if $highlight ne '' && !in_list($highlight, @HIGHLIGHTS);
        return err(400, 'Group name must be 30 characters or fewer') if length($group) > 30;

        my $stamp = now_stamp();
        my $t = { id => $next_id++, name => $name, title => $title, duration_seconds => $duration, type => $type,
                  position => $position, size => $size, colour => $colour, show_title => $show_title,
                  show_current_time => $show_time, count_over => ($body->{count_over} ? 1 : 0), text => $text, inset_id => $inset,
                  inset_position => $inset_pos, inset_size => $inset_size,
                  highlight => $highlight, group_name => $group,
                  created_at => $stamp, updated_at => $stamp };
        push @timers, $t;
        save();
        return json_reply(201, out($t));
    }

    if ($method eq 'PUT') {
        return err(404, 'Not found') unless $path =~ m{^/api/timers/([^/]*)$};
        my $id = parse_int($1);
        my $body = parse_body($rawbody) or return err(400, 'Invalid JSON');
        my $t = find_timer($id) or return err(404, 'Timer not found');

        my %set;
        if (exists $body->{name}) {
            my $name = $body->{name};
            return err(400, 'Timer name is required')
                if !defined $name || ref $name || $name =~ /^\s*$/;
            $name =~ s/^\s+|\s+$//g;
            $set{name} = $name;
        }
        $set{title} = clean_text($body->{title}) if exists $body->{title};
        if (exists $body->{type}) {
            my $type = $body->{type};
            return err(400, 'Type must be one of: ' . join(', ', @TYPES)) unless in_list($type, @TYPES);
            $set{type} = $type;
        }
        # Countup and blank slides have no length, so 0 is allowed for them; the other types need at least 1 second
        my $type = exists $set{type} ? $set{type} : $t->{type};
        if (exists $body->{duration_seconds}) {
            my $minimum = min_duration($type);
            my $d = parse_int($body->{duration_seconds});
            return err(400, "Duration must be at least $minimum second(s)") if !defined $d || $d < $minimum;
            $set{duration_seconds} = $d;
        }
        if (exists $body->{position}) {
            return err(400, 'Position must be one of: ' . join(', ', @POSITIONS))
                unless in_list($body->{position}, @POSITIONS);
            $set{position} = $body->{position};
        }
        if (exists $body->{size}) {
            return err(400, 'Size must be one of: ' . join(', ', @SIZES))
                unless in_list($body->{size}, @SIZES);
            $set{size} = $body->{size};
        }
        if (exists $body->{colour}) {
            return err(400, 'Colour must be a preset (' . join(', ', @COLOURS) . ') or a #rrggbb value')
                unless valid_colour($body->{colour});
            $set{colour} = ($body->{colour} =~ m{\A#} ? lc $body->{colour} : $body->{colour});
        }
        if (exists $body->{show_title}) {
            $set{show_title} = $body->{show_title} ? 1 : 0;
        }
        $set{count_over} = $body->{count_over} ? 1 : 0 if exists $body->{count_over};
        if (exists $body->{show_current_time}) {
            $set{show_current_time} = $body->{show_current_time} ? 1 : 0;
        }
        if (exists $body->{text}) { $set{text} = clean_text($body->{text}); }
        my $new_type = exists $set{type} ? $set{type} : $t->{type};
        my $new_text = exists $set{text} ? $set{text} : $t->{text};
        return err(400, 'Text is required for a text slide') if $new_type eq 'text' && $new_text eq '';
        return err(400, 'Text must be 300 characters or fewer') if length($new_text) > 300;
        if (exists $body->{inset_id}) {
            my ($inset, $inset_err) = check_inset($body->{inset_id}, $t->{id});
            return err(400, $inset_err) if defined $inset_err;
            $set{inset_id} = $inset;
        }
        if (exists $body->{inset_position}) {
            return err(400, 'Small timer position must be one of: ' . join(', ', @POSITIONS))
                unless in_list($body->{inset_position}, @POSITIONS);
            $set{inset_position} = $body->{inset_position};
        }
        if (exists $body->{inset_size}) {
            return err(400, 'Small timer size must be one of: ' . join(', ', @INSET_SIZES))
                unless in_list($body->{inset_size}, @INSET_SIZES);
            $set{inset_size} = $body->{inset_size};
        }
        if (exists $body->{highlight}) {
            my $v = clean_text($body->{highlight});
            return err(400, 'Highlight must be one of: ' . join(', ', @HIGHLIGHTS)) if $v ne '' && !in_list($v, @HIGHLIGHTS);
            $set{highlight} = $v;
        }
        if (exists $body->{group_name}) {
            my $v = clean_text($body->{group_name});
            return err(400, 'Group name must be 30 characters or fewer') if length($v) > 30;
            $set{group_name} = $v;
        }
        return err(400, 'No fields to update') unless %set;

        $t->{$_} = $set{$_} for keys %set;
        $t->{updated_at} = now_stamp();
        save();
        return json_reply(200, out($t));
    }

    if ($method eq 'DELETE') {
        return err(404, 'Not found') unless $path =~ m{^/api/timers/([^/]*)$};
        my $id = parse_int($1);
        my $t = find_timer($id) or return err(404, 'Timer not found');
        @timers = grep { $_ != $t } @timers;
        # A big timer whose small timer was deleted simply has none now
        $_->{inset_id} = undef for grep { defined $_->{inset_id} && $_->{inset_id} == $id } @timers;
        save();
        return json_reply(200, { success => JSON::PP::true, id => 0 + $id });
    }

    return err(404, 'Not found');
}

# ---------------------------------------------------------------- tiny HTTP server

my (%buf, %born);
my ($listen, $sel);

sub close_client {
    my ($fh) = @_;
    my $id = fileno($fh);
    $sel->remove($fh);
    if (defined $id) { delete $buf{$id}; delete $born{$id}; }
    close($fh);
}

sub write_all {
    my ($fh, $data) = @_;
    my $off = 0;
    my $deadline = mono() + 5;
    while ($off < length $data) {
        my $n = syswrite($fh, $data, 65536, $off);
        if (defined $n) { $off += $n; next; }
        if ($!{EAGAIN} || $!{EWOULDBLOCK} || $!{EINTR}) {
            last if mono() > $deadline;
            IO::Select->new($fh)->can_write(0.5);
            next;
        }
        last;
    }
}

sub respond {
    my ($fh, $status, $ctype, $body) = @_;
    my $head = "HTTP/1.1 $status " . ($REASON{$status} || 'OK') . "\r\n"
             . "Content-Type: $ctype\r\nContent-Length: " . length($body) . "\r\n"
             . "Cache-Control: no-store\r\nConnection: close\r\n\r\n";
    write_all($fh, $head . $body);
    close_client($fh);
}

sub is_local_client {
    my ($fh) = @_;
    my $peer = $fh->peerhost;
    return 0 unless defined $peer;
    return 1 if $peer =~ /^127\./ || $peer eq '::1';
    my $me = $fh->sockhost;
    return (defined $me && $peer eq $me) ? 1 : 0;   # this computer talking to its own network address
}

sub process {
    my ($fh) = @_;
    my $id = fileno($fh);
    my $b = $buf{$id};
    my $end = index($b, "\r\n\r\n");
    if ($end < 0) { close_client($fh) if length($b) > 65536; return; }

    my @lines = split /\r\n/, substr($b, 0, $end);
    my $reqline = shift @lines;
    my ($method, $target) = $reqline =~ m{^([A-Z]+)\s+(\S+)\s+HTTP/1\.[01]$};
    return respond($fh, 400, 'application/json', '{"error":"Bad request"}') unless defined $method;

    my $cl = 0;
    for my $l (@lines) { $cl = $1 if $l =~ /^content-length:\s*(\d+)/i; }
    return respond($fh, 400, 'application/json', '{"error":"Request too large"}') if $cl > 1_000_000;
    return if length($b) < $end + 4 + $cl;   # wait for the rest of the body

    my $body = substr($b, $end + 4, $cl);
    my ($path) = split /\?/, $target, 2;
    my @res = eval { route($method, $path, $body, is_local_client($fh)) };
    if ($@ || !@res) {
        print STDERR "Error handling $method $path: $@\n";
        @res = (500, 'application/json', '{"error":"Server error"}');
    }
    respond($fh, @res);
}

sub run {
    $SIG{PIPE} = 'IGNORE';
    $| = 1;
    load_link();
    load_timers();
    load_output() if -f $OUTPUT_DATA;
    $listen = IO::Socket::INET->new(LocalAddr => $HOST, LocalPort => $PORT, Proto => 'tcp',
                                    Listen => 128, ReuseAddr => 1)
        or die "Cannot listen on port $PORT: $!\n";
    $sel = IO::Select->new($listen);
    print "ProPre2.0 Timer Server running on http://localhost:$PORT\n";
    print 'Second screens can open http://' . local_hostname() . ":$PORT/output.html\n" if $HOST ne '127.0.0.1';

    while (1) {
        # Started by ProPre2.0.app: stop if the app is gone, even if it crashed
        exit 0 if $ENV{PROPRE_PARENT} && getppid() != $ENV{PROPRE_PARENT};
        for my $fh ($sel->can_read(1)) {
            if (fileno($fh) == fileno($listen)) {
                my $c = $listen->accept or next;
                $c->blocking(0);
                $sel->add($c);
                $buf{fileno $c} = '';
                $born{fileno $c} = mono();
                next;
            }
            my $n = sysread($fh, my $chunk, 65536);
            if (!defined $n) {
                next if $!{EAGAIN} || $!{EWOULDBLOCK} || $!{EINTR};
                close_client($fh);
                next;
            }
            if ($n == 0) { close_client($fh); next; }
            $buf{fileno $fh} .= $chunk;
            process($fh);
        }
        # drop connections that never finished sending a request
        for my $fh ($sel->handles) {
            next if fileno($fh) == fileno($listen);
            close_client($fh) if mono() - ($born{fileno $fh} || 0) > 10;
        }
    }
}

if (grep { $_ eq '--daemon' } @ARGV) {
    my $pid = fork();
    die "Cannot fork: $!\n" unless defined $pid;
    exit 0 if $pid;
    setsid();
    open(STDIN, '<', '/dev/null');
    open(STDOUT, '>>', "$ROOT/server.log");
    open(STDERR, '>&', \*STDOUT);
}
run();
