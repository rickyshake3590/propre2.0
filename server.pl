#!/usr/bin/perl
# ProPre2.0 timer server - Perl edition.
# Perl comes built into every Mac, so nothing needs to be installed.
# Does exactly what server.py does: same addresses, same rules, same timers.
#
#   perl server.pl            run in the foreground (Ctrl+C to stop)
#   perl server.pl --daemon   run in the background, logging to server.log
use strict;
use warnings;
use feature 'current_sub';   # __SUB__: a function that calls itself without holding on to itself, which would never be freed
use IO::Socket::INET;
use IO::Select;
use IO::Handle;
use JSON::PP;
use Time::HiRes ();
use Digest::MD5 qw(md5_hex);
use Digest::SHA qw(sha256_hex);
use FindBin qw($Bin);
use POSIX qw(setsid strftime);
use Sys::Hostname ();

my $ROOT = $Bin;

# Seconds since the Mac started. Used for every timer, because the time of day can jump when macOS corrects it.
sub mono { return Time::HiRes::clock_gettime(Time::HiRes::CLOCK_MONOTONIC()); }

my $PORT = $ENV{PROPRE_PORT} || 3000;
# Listens on the network so a second computer (e.g. E2) can mirror the output screen.
# Other computers are view-only: they can fetch the live state and output.html, nothing else.
# A phone that was paired with the QR code can also show slides, control timers, and add and change slides (see "Phone remote").
# Set PROPRE_HOST=127.0.0.1 to keep the server private to this computer.
my $HOST = $ENV{PROPRE_HOST} || '0.0.0.0';
my $DATA = $ENV{PROPRE_DATA} || "$ROOT/timers.json";
my $OUTPUT_DATA = $ENV{PROPRE_OUTPUT_DATA} || "$ROOT/output-settings.json";   # this computer's screen choice
my $LINK_DATA = $ENV{PROPRE_LINK_DATA} || "$ROOT/link.json";                    # this computer's Link code
(my $REMOTE_DATA = $DATA) =~ s{[^/]*\z}{remote.json};                         # the phones that may control this computer
(my $FADE_DATA = $DATA) =~ s{[^/]*\z}{fade.json};                             # how long slides take to change
my $LEGACY_DB = "$ROOT/timers.db";   # timers from the old Python version are imported once

my @TYPES     = qw(countdown countup altar-call blank text);
my @POSITIONS = qw(top-left top-center top-right middle-left middle-center middle-right
                   bottom-left bottom-center bottom-right);
my @SIZES     = qw(extra-small small medium large);
my @COLOURS   = qw(white yellow red);
my @HIGHLIGHTS = qw(blue teal purple pink orange olive);   # dashboard only, never on the output
my @TAB_COLOURS = qw(blue teal purple pink olive);   # for tabs and groups. No orange: that means live.
my @INSET_SIZES = qw(extra-small small medium);   # size of a small timer inside a big one
my %STATIC_TYPES = ('.png' => 'image/png', '.html' => 'text/html; charset=utf-8', '.ttf' => 'font/ttf', '.js' => 'application/javascript; charset=utf-8');
my %REASON = (200 => 'OK', 201 => 'Created', 400 => 'Bad Request', 403 => 'Forbidden',
              404 => 'Not Found', 500 => 'Internal Server Error');

my $JSON = JSON::PP->new->utf8->allow_nonref->canonical;

my @timers;
my $next_id = 1;
# The tabs above the slides, in order: { id, name, colour, groups }. "groups" holds the border colour of each group that
# has one, by its name. Every slide belongs to one. They are saved, shared and versioned
# together with the timers. There is always at least one (see tidy_services).
my @services;
my %live = (timer => undef, elapsed => 0, isRunning => 0, stamp => mono());

# Output window settings. "screen" is a screen's id (empty: automatic); "modes" is the resolution and frame rate
# wanted for each screen id. A change is only tried at first: unless it is kept in time, the old settings come back,
# so a picture that never appears cannot leave the operator stuck.
my $TRIAL_SECONDS = 15;
my $TEST_SECONDS  = 60;    # the test pattern goes away by itself, in case it is forgotten
my %output = (screen => '', modes => {});
my ($trial, $trial_ends, $test_ends, $identify) = (undef, 0, 0, 0);
my ($output_status, $output_seen) = (undef, 0);
my $closed;  # "Close big screen": the output window is out of sight, for another program. Not saved: ProPre2.0 opens with it open.
my $cover;   # Mirror: the timer also fills this Mac's own screen. Not saved, so ProPre2.0 never opens with the dashboard covered.

# Link: two Macs that run the same timers. Each has its own full copy, so both carry on if the cable comes out.
# ProPre2.0.app passes messages between the two servers (app/Link.swift); all the decisions are made here.
#
# The timer list has a version, "$tver", and "@tpast" holds the versions it was made from. A list NEVER replaces the
# other Mac's list by itself: somebody has to press Sync, and chooses all tabs or some of them (take_all, copy_services).
# Clicks ("%session") are shared, and the latest click wins. While the lists are different, a Mac only follows clicks
# on slides that it has as well (shared_part).
my ($tver, @tpast) = (undef);
my %session = (ver => undef, state => undef, changed_at => undef, adj => 0);
# "live": this Mac is LINKED: it shares its clicks with the other one. Off is standby, UNLINKED on the dashboard: it works on its own, so that it can be repaired
# while the other Mac runs the service. Nothing clicked here goes there, and nothing clicked there comes here.
# last: the Mac this one was paired with, kept after Unlink so that one click pairs them again.
# invite: a new id each time "Pair again" is pressed. The other Mac accepts each one once (invite_done).
my %link = (node => '', code => '', on => 0, live => 1, last => undef, host => '', invite => '', invite_done => '');
my %peer = (seen => 0, msg => undef, status => {}, app_seen => 0, near => 0, idle => 0);   # near: heard at all / idle: it is unlinked
my $attempt = 0;                         # goes up when somebody asks to search again
my ($push, $push_done, $push_error, $push_note) = (undef, '', '', '');   # the same for some of the tabs / the last one that came in, and what was wrong with it / how ours went
my $join = 0;                            # the slide on the big screen went away in a sync: show what the other Mac shows
my $version_top = 0;                     # the highest version number seen on either Mac

my @phones;                              # { id, name, hash }
my %phone_seen;                          # id => when it last asked for something

# ---------------------------------------------------------------- the log (Settings > Logs)

# One line for everything that happens, written where ProPre2.0.app collects it (app/DevLog.swift). Never a code or a key.
my $LOGGING = $ENV{PROPRE_LOG};
my ($log_last, $log_same, $log_at, $log_many, $log_from) = ('', 0, 0, 0, 0);
my %count = (since => mono(), n => 0, ms => 0, slowest => 0, slow_what => '', bad => 0);   # the answers of this minute
my %total = (since => mono(), n => 0, bad => 0, slow => 0, slowest => 0);

sub log_line {
    my ($level, $from, $text) = @_;
    my $now = Time::HiRes::time();
    my $line = sprintf "%s.%03d  %-5s  %-9s  %s\n", strftime('%Y-%m-%d %H:%M:%S', localtime($now)), 1000 * ($now - int $now), $level, $from, $text;
    utf8::encode($line) if utf8::is_utf8($line);
    print STDERR $line;
}

sub logit {
    my ($level, $text, $from) = @_;
    return if $level eq 'INFO' && !$LOGGING;
    $from ||= 'server';
    $text =~ s/\s+/ /g;
    $text =~ s/ \z//;
    $text = substr($text, 0, 600);
    my $now = mono();
    # The same thing over and over is counted, and a flood is cut off, so a stress test cannot fill the disk
    my $key = "$level $from $text";
    if ($key eq $log_last && $now - $log_at < 10) { $log_same++; return; }
    log_repeats();
    ($log_from, $log_many) = ($now, 0) if $now - $log_from > 10;
    if (++$log_many > 200) { log_line('WARN', 'server', 'Too many lines. The rest of these 10 seconds is left out.') if $log_many == 201; return; }
    ($log_last, $log_at) = ($key, $now);
    log_line($level, $from, $text);
}
sub log_repeats {
    log_line('INFO', 'server', "(the line above came $log_same more time" . ($log_same == 1 ? '' : 's') . ')') if $log_same;
    ($log_last, $log_same) = ('', 0);
}
$SIG{__WARN__} = sub { logit('WARN', $_[0]) };

# What a new session changes, in words. Call before it is taken.
sub log_clicks {
    my ($new, $live, $who) = @_;
    return unless $LOGGING;
    my $old = session_now() || { run => {}, off => 0 };
    my @did;
    my $on = ref($live->{timer}) eq 'HASH' ? $live->{timer} : undef;
    my $was = $live{timer} ? $live{timer}{id} : 0;
    push @did, 'big screen: ' . ($on ? "\"$on->{name}\"" : 'nothing') if ($on ? $on->{id} || 0 : 0) != $was;
    push @did, $new->{off} ? 'output off' : 'output on' if !!$new->{off} ne !!$old->{off};
    for my $t (@timers) {
        my ($x, $y) = map { $_->{run}{ $t->{id} } || { e => 0, r => 0, p => 0 } } $old, $new;
        my $e = int(abs($y->{e}));   # below 0 when a phone gave it more time than its length
        my $at = sprintf '%s%d:%02d', ($y->{e} < 0 ? '-' : ''), $e / 60, $e % 60;
        if ($y->{r} && !$x->{r}) { push @did, "started \"$t->{name}\" at $at"; }
        elsif (!$y->{r} && $x->{r}) { push @did, ($y->{p} ? 'paused' : $y->{e} > 0 ? 'ended' : 'reset') . " \"$t->{name}\" at $at"; }
        elsif (abs($y->{e} - $x->{e}) > 1) { push @did, "moved \"$t->{name}\" to $at"; }
    }
    logit('INFO', "$who: " . join('; ', @did)) if @did;
}

# A request that changed something, in words
sub log_request {
    my ($method, $path, $body, $was, $status, $reply) = @_;
    my $b = eval { $JSON->decode($body) };
    $b = {} unless ref($b) eq 'HASH';
    my $word = sub { my $v = $b->{ $_[0] }; return defined $v && !ref $v ? substr("$v", 0, 60) : ''; };
    my $what = $path eq '/api/timers' ? 'New slide "' . $word->('name') . '"'
        : $path eq '/api/timers/import' ? 'Import of ' . (ref($b->{timers}) eq 'ARRAY' ? scalar @{ $b->{timers} } : 0) . ' slides' . ($b->{replace} ? ', replacing all' : '')
        : $path =~ m{^/api/timers/(paste|move|delete|restore|undo)\z} ? { paste => 'Pasted', move => 'Moved to another tab:', delete => 'Deleted', restore => 'Undo: brought back', undo => 'Undo or redo:' }->{$1}
            . ' ' . scalar(@{ (eval { $JSON->decode($reply) } || {})->{ids} || [] }) . ' slide(s)'
        : $path =~ m{^/api/timers/} ? ($method eq 'DELETE' ? 'Deleted slide "' . $was . '"' : 'Changed slide "' . $was . '" (' . join(', ', sort keys %$b) . ')')
        : $path eq '/api/services' ? 'Tab: ' . $word->('action') . ' ' . ($word->('name') || $was)
        : $path =~ m{^/api/link/(\w+)} ? "Link: $1" . ($1 eq 'live' ? ($b->{on} ? ' on (this Mac is linked)' : ' off (this Mac is unlinked and works on its own)') : ref($b->{tabs}) eq 'ARRAY' ? ' ' . @{ $b->{tabs} } . ' tab(s)' : '')
        : $path eq '/api/remote/pair' ? 'Phone paired: ' . $word->('name')
        : $path eq '/api/remote/code' ? 'New phone code' : $path eq '/api/remote/remove' ? 'Phone removed'
        : $path eq '/api/fade' ? 'Crossfade: ' . $word->('seconds') . ' s'
        : $path =~ m{^/api/output/(\w+)} ? "Screen settings: $1" : "$method $path";
    if ($status < 400) { logit('INFO', $what); return; }
    my $why = eval { $JSON->decode($reply)->{error} } || '';
    logit('WARN', "Refused ($status): $what. $why");
}

# Once a second: says when something came or went, and once a minute how the server is doing
my %seen_now = (at => 0);
sub watch {
    my $now = mono();
    return if !$LOGGING || $now - $seen_now{at} < 1;
    $seen_now{at} = $now;
    log_repeats() if $log_same && $now - $log_at >= 10;
    my $l = link_status();
    my $st = ref($output_status) eq 'HASH' ? $output_status : {};
    my $answers = $output_seen && $now - $output_seen < 4;
    my %is = (
        link => !$l->{on} ? 'Link: off' : $l->{connected} ? "Link: connected to $l->{name}" . ($l->{differ} ? ', slides differ' : ', same slides') : 'Link: not connected' . ($l->{wired} ? '' : ', no network cable'),
        output => !$output_seen ? 'Output window: not started yet' : !$answers ? 'Output window: does not answer' : screen_name() ne '' ? 'Big screen: ' . screen_name() : 'Big screen: none connected',
        phones => 'Phones connected: ' . (join(', ', map { $_->{name} } grep { $now - ($phone_seen{ $_->{id} } || -100) < 5 } @phones) || 'none'),
        error => length($st->{error} || '') && !ref $st->{error} ? "Screen settings: $st->{error}" : '',
    );
    for my $k (qw(output link phones error)) {
        next if ($seen_now{$k} // '') eq $is{$k};
        my $bad = $k eq 'error' || ($k eq 'output' && $output_seen && !$answers) || ($k eq 'link' && $l->{on} && !$l->{connected} && ($seen_now{link} // '') =~ /connected to/);
        logit($bad ? 'WARN' : 'INFO', $is{$k}) if length $is{$k};
        $seen_now{$k} = $is{$k};
    }
    # Fewer than 24 frames a second on a connected big screen for 5 seconds
    if ($answers && !$closed && screen_name() ne '' && defined $st->{fps} && !ref $st->{fps} && $st->{fps} =~ /\A\d+\z/ && $st->{fps} < 24) {
        logit('WARN', "The big screen draws only $st->{fps} frames a second") if ++$seen_now{low} == 5;
    } else { $seen_now{low} = 0; }
    if ($now - $count{since} >= 60) {
        logit('INFO', sprintf 'Last minute: %d answers, %.1f ms on average, slowest %.0f ms%s, %d refused or failed', $count{n}, $count{n} ? $count{ms} / $count{n} : 0,
              $count{slowest}, $count{slowest} >= 20 ? " ($count{slow_what})" : '', $count{bad});
        %count = (since => $now, n => 0, ms => 0, slowest => 0, slow_what => '', bad => 0);
    }
}

sub stats {
    my $now = mono();
    my $t = $now - $count{since};
    return { up => $now - $total{since}, answers => 0 + $total{n}, bad => 0 + $total{bad}, slow => 0 + $total{slow}, slowest => 0 + sprintf('%.1f', $total{slowest}),
             rate => 0 + sprintf('%.1f', $count{n} / ($t > 1 ? $t : 1)), average => 0 + sprintf('%.2f', $count{n} ? $count{ms} / $count{n} : 0),
             phones => scalar(grep { $now - ($phone_seen{ $_->{id} } || -100) < 5 } @phones), slides => scalar @timers, tabs => scalar @services,
             fps => (ref($output_status) eq 'HASH' && $now - $output_seen < 4 && !ref $output_status->{fps} ? 0 + ($output_status->{fps} || 0) : undef),
             screen => screen_name(), link => (link_status()->{on} ? (link_status()->{connected} ? 'Connected' : 'Not connected') : 'Off') };
}

# ---------------------------------------------------------------- storage

sub now_stamp { return strftime('%Y-%m-%d %H:%M:%S', gmtime()); }

# Unless somebody chose something else: these start with a click, and a countdown waits for Start
sub click_default { my ($type) = @_; return defined $type && ($type eq 'countup' || $type eq 'altar-call') ? 1 : 0; }

sub norm {
    my ($r) = @_;
    return undef unless ref($r) eq 'HASH' && defined $r->{id} && defined $r->{name};
    return {
        id                => int($r->{id}),
        uid               => clean_uid($r),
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
        click_start       => (defined $r->{click_start} ? ($r->{click_start} ? 1 : 0) : click_default($r->{type})),   # a click on the slide also starts it
        text              => (defined $r->{text} && !ref $r->{text} ? "$r->{text}" : ''),
        inset_id          => (defined $r->{inset_id} && !ref $r->{inset_id} && $r->{inset_id} =~ /^\d+$/ ? 0 + $r->{inset_id} : undef),
        then_id           => (defined $r->{then_id} && !ref $r->{then_id} && $r->{then_id} =~ /\A\d{1,9}\z/ ? 0 + $r->{then_id} : undef),   # the slide that comes at 0:00
        inset_position    => (defined $r->{inset_position} ? "$r->{inset_position}" : 'bottom-right'),
        inset_size        => (defined $r->{inset_size} ? "$r->{inset_size}" : 'small'),
        highlight         => (in_list($r->{highlight}, @HIGHLIGHTS) ? "$r->{highlight}" : ''),
        group_name        => substr(clean_text($r->{group_name}), 0, 30),
        hot_key           => clean_key($r->{hot_key}),   # the key on the keyboard that shows this slide
        service_id        => clean_id($r->{service_id}),
        created_at        => (defined $r->{created_at} ? "$r->{created_at}" : now_stamp()),
        updated_at        => (defined $r->{updated_at} ? "$r->{updated_at}" : now_stamp()),
    };
}

# Fresh values every time, so numbers are written as numbers and text as text.
sub out {
    my ($t) = @_;
    return {
        id                => 0 + $t->{id},
        uid               => "$t->{uid}",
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
        click_start       => ($t->{click_start} ? 1 : 0),
        text              => "$t->{text}",
        inset_id          => (defined $t->{inset_id} ? 0 + $t->{inset_id} : undef),
        then_id           => (defined $t->{then_id} ? 0 + $t->{then_id} : undef),
        inset_position    => "$t->{inset_position}",
        inset_size        => "$t->{inset_size}",
        highlight         => "$t->{highlight}",
        group_name        => "$t->{group_name}",
        hot_key           => $t->{hot_key} // '',
        service_id        => (defined $t->{service_id} ? 0 + $t->{service_id} : undef),
        created_at        => "$t->{created_at}",
        updated_at        => "$t->{updated_at}",
    };
}

# ---- services (the tabs above the slides)

# A slide keeps its uid when it is copied to the other Mac or into a file, so both Macs know it is the same slide, also
# when its id had to change. Slides from before there were uids get one that is the same on both Macs.
sub clean_uid {
    my ($r) = @_;
    return "$r->{uid}" if defined $r->{uid} && !ref $r->{uid} && $r->{uid} =~ /\A[0-9A-Za-z-]{1,40}\z/;
    (my $made = defined $r->{created_at} && !ref $r->{created_at} ? "$r->{created_at}" : '') =~ s/\D//g;
    return int($r->{id}) . '-' . substr($made, 0, 20);
}
sub new_uid { return substr(md5_hex(random_bytes()), 0, 16); }
# Gives these new slides a uid of their own where another slide here already has it
sub fresh_uids {
    my %seen = map { $_->{uid} => 1 } @timers;
    for my $t (@_) { $t->{uid} = new_uid() if $seen{ $t->{uid} }; $seen{ $t->{uid} } = 1; }
}

# A key as the dashboard names it (js/keys.js): a letter, a number, a sign or F1 to F12. '' for none.
sub clean_key { my ($v) = @_; return defined $v && !ref $v && $v =~ /\A(?:[!-`{-~]|F[1-9]|F1[0-2])\z/ ? "$v" : ''; }
# The slide of this tab that already has a key, or undef
sub has_key {
    my ($key, $service, $not) = @_;
    return undef if $key eq '';
    return (grep { ($_->{hot_key} // '') eq $key && $_->{service_id} == $service && !($not && $not == $_) } @timers)[0];
}

sub clean_id { my ($v) = @_; return defined $v && !ref $v && $v =~ /\A\d{1,9}\z/ ? 0 + $v : undef; }

# A list from a file or the other Mac, or undef when there is none
sub clean_services {
    my ($list) = @_;
    return undef unless ref($list) eq 'ARRAY';
    my (@ok, %seen);
    for my $r (@$list) {
        next unless ref($r) eq 'HASH';
        my ($id, $name) = (clean_id($r->{id}), substr(clean_text($r->{name}), 0, 30));
        push @ok, { id => $id, name => $name, colour => clean_colour($r->{colour}), groups => clean_groups($r->{groups}) } if defined $id && $name ne '' && !$seen{$id}++;
    }
    return @ok ? \@ok : undef;
}

sub clean_colour { my ($v) = @_; return in_list($v, @TAB_COLOURS) ? "$v" : ''; }
sub clean_groups {
    my ($g) = @_;
    my %ok;
    for my $name (ref($g) eq 'HASH' ? keys %$g : ()) {
        my ($n, $c) = (substr(clean_text($name), 0, 30), clean_colour($g->{$name}));
        $ok{$n} = $c if $n ne '' && $c ne '';
    }
    return \%ok;
}

sub out_services { return [ map { { id => 0 + $_->{id}, name => "$_->{name}", colour => $_->{colour} || '', groups => { %{ $_->{groups} || {} } } } } @services ]; }

sub new_service { my $n = @services + 1; $n++ while service_named("Service $n"); return { id => new_service_id(), name => "Service $n" }; }
sub find_service { my ($id) = @_; return (grep { defined $id && $_->{id} == $id } @services)[0]; }
sub service_named { my ($name) = @_; return (grep { lc $_->{name} eq lc $name } @services)[0]; }
sub new_service_id { my $top = 0; for (@services) { $top = $_->{id} if $_->{id} > $top; } return $top + 1; }

# Slides from before there were services go in the first one, and a small timer is always where its big timer is
sub tidy_services {
    @services = ({ id => 1, name => 'Service 1' }) unless @services;
    my %known = map { $_->{id} => 1 } @services;
    my %host;
    for my $t (@timers) {
        $t->{service_id} = $services[0]{id} unless defined $t->{service_id} && $known{ $t->{service_id} };
        $host{ $t->{inset_id} } = $t if defined $t->{inset_id} && !is_static($t);
    }
    for my $t (@timers) {
        my $top = $t;
        for (1 .. 50) { $top = $host{ $top->{id} } || last; }
        $t->{service_id} = $top->{service_id};
    }
    # Within one tab a key shows one slide
    my %taken;
    for my $t (@timers) { $t->{hot_key} = '' if ($t->{hot_key} // '') ne '' && $taken{"$t->{service_id} $t->{hot_key}"}++; }
}

# In the order the dashboard shows them
sub ordered_timers {
    my $order = $session{state} ? $session{state}{order} : [];
    my %place;
    $place{ $order->[$_] } = $_ for 0 .. $#$order;
    return sort { ($place{ $a->{id} } // 1e9) <=> ($place{ $b->{id} } // 1e9) } @timers;
}

sub service_action {
    my ($body) = @_;
    my $do = defined $body->{action} && !ref $body->{action} ? $body->{action} : '';
    my $name = clean_text($body->{name});
    return err(400, 'The name must be 30 characters or fewer') if length($name) > 30;
    my $s = find_service(clean_id($body->{id}));
    return err(404, 'That service was not found') unless $s || $do eq 'add';
    my $same = $name ne '' ? service_named($name) : undef;
    return err(400, "There is already a service called \"$same->{name}\"") if $same && ($do ne 'rename' || $same != $s);
    return err(400, 'There can be at most 30 services') if @services >= 30 && ($do eq 'add' || $do eq 'duplicate');

    if ($do eq 'add') {
        if ($name eq '') { my $n = @services + 1; $n++ while service_named("Service $n"); $name = "Service $n"; }
        push @services, $s = { id => new_service_id(), name => $name };
    }
    elsif ($do eq 'rename') {
        return err(400, 'Give the service a name') if $name eq '';
        $s->{name} = $name;
    }
    elsif ($do eq 'colour') { $s->{colour} = clean_colour($body->{colour}); }
    elsif ($do eq 'group') {   # the border of a group; "was" is its name before it was changed
        my $group = substr(clean_text($body->{group}), 0, 30);
        my $was = clean_text($body->{was});
        delete $s->{groups}{$was} if $was ne '';
        delete $s->{groups}{$group};
        $s->{groups}{$group} = clean_colour($body->{colour}) if $group ne '' && clean_colour($body->{colour}) ne '';
    }
    elsif ($do eq 'left' || $do eq 'right') {
        my ($i) = grep { $services[$_] == $s } 0 .. $#services;
        my $j = $i + ($do eq 'left' ? -1 : 1);
        @services[$i, $j] = @services[$j, $i] if $j >= 0 && $j <= $#services;
    }
    elsif ($do eq 'duplicate') {
        my $base = substr($s->{name}, 0, 22);
        my ($copy, $n) = ("$base copy", 2);
        $copy = "$base copy " . $n++ while service_named($copy);
        my $to = { id => new_service_id(), name => $copy, colour => $s->{colour}, groups => { %{ $s->{groups} || {} } } };
        my (%new_id, @new);
        for my $t (grep { $_->{service_id} == $s->{id} } ordered_timers()) {
            $new_id{ $t->{id} } = $next_id;
            push @new, { %$t, id => $next_id++, uid => new_uid(), service_id => $to->{id}, created_at => now_stamp(), updated_at => now_stamp() };
        }
        for my $t (@new) {
            $t->{inset_id} = $new_id{ $t->{inset_id} } if defined $t->{inset_id};
            $t->{then_id} = $new_id{ $t->{then_id} } // $t->{then_id} if defined $t->{then_id};
        }
        push @timers, @new;
        my ($i) = grep { $services[$_] == $s } 0 .. $#services;
        splice @services, $i + 1, 0, $to;
        $s = $to;
    }
    elsif ($do eq 'delete') {
        return err(400, 'This is the only service, so it stays. You can rename it.') if @services < 2;
        my $on = $live{timer} ? find_timer($live{timer}{id}) : undef;
        return err(400, "\"$on->{name}\" is on the big screen. Show a slide from another service first.") if $on && $on->{service_id} == $s->{id};
        my %gone = map { $_->{id} => 1 } grep { $_->{service_id} == $s->{id} } @timers;
        return err(500, 'Your timers could not be backed up, so nothing was deleted.') if %gone && !backup_timers('delete');
        @timers = grep { !$gone{ $_->{id} } } @timers;
        for my $t (@timers) { $t->{then_id} = undef if defined $t->{then_id} && $gone{ $t->{then_id} }; }
        @services = grep { $_ != $s } @services;
    }
    else { return err(404, 'Not found'); }
    save();
    return json_reply(200, { id => 0 + $s->{id}, services => out_services(), timers => [ map { out($_) } @timers ] });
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
    tidy_services();
    push @tpast, $tver if defined $tver;
    $tver = new_version();
    write_timers();
}

my $write_error = '';

# Writes a file completely before it takes the place of the old one, so a full disk or a power cut never leaves half a
# file. The old one stays when this returns 0. A private file can only be read by this user.
sub safe_write {
    my ($path, $bytes, $private) = @_;
    my $tmp = "$path.tmp";
    my $old = umask($private ? 077 : umask);
    my $ok = open(my $fh, '>:raw', $tmp);
    my $why = $ok ? '' : $!;   # only after a failure: this Perl loses 3 KB of memory every time the words of $! are read
    umask $old;
    if ($ok) {
        $ok = print($fh $bytes) && $fh->flush && $fh->sync;
        $why = $! unless $ok;
        unless (close $fh) { $why = $! if $ok; $ok = 0; }
        if ($ok && -s $tmp != length $bytes) { ($ok, $why) = (0, 'the file is not complete'); }
        if ($ok && !rename $tmp, $path) { ($ok, $why) = (0, $!); }
        unlink $tmp unless $ok;
    }
    $! = 0;
    $write_error = $ok ? '' : "$why";
    return $ok ? 1 : 0;
}

# The slides as they were one change ago, for when timers.json cannot be read
sub last_good { my $f = $DATA; $f =~ s/(\.json)?\z/.last-good.json/; return $f; }

my $unsaved = 0;   # when saving the slides last failed; tried again in run()
sub write_timers {
    splice @tpast, 0, @tpast - 300 if @tpast > 300;
    my $text = JSON::PP->new->utf8->pretty->canonical->encode(
        { next_id => 0 + $next_id, version => $tver, past => \@tpast, services => out_services(), timers => [ map { out($_) } @timers ] });
    my $spare = last_good() . '.tmp';
    unlink $spare;
    rename $spare, last_good() if -s $DATA && link $DATA, $spare;   # takes no room on the disk
    if (safe_write($DATA, $text)) { keep_day(); logit('INFO', 'The slides are saved again.') if $unsaved; $unsaved = 0; return; }
    warn "Could not save the slides: $write_error. Trying again every 5 seconds.\n" unless $unsaved;
    $unsaved = mono();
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

# Crossfade: the seconds a slide takes to change into the next one. Linked Macs share it, and the last change wins.
my %fade = (seconds => 0.5, ver => undef);

sub clean_seconds { my ($v) = @_; return defined $v && !ref $v && $v =~ /\A\d(?:\.\d{1,3})?\z/ && $v <= 5 ? 0 + sprintf('%.1f', $v) : undef; }

sub load_fade {
    my $d = eval { open(my $fh, '<:raw', $FADE_DATA) or die; local $/; $JSON->decode(<$fh>) };
    return unless ref($d) eq 'HASH' && defined clean_seconds($d->{seconds});
    %fade = (seconds => clean_seconds($d->{seconds}), ver => (is_version($d->{ver}) ? $d->{ver} : undef));
    saw_version($fade{ver});
}

sub set_fade {
    my ($seconds, $ver) = @_;
    my %before = %fade;
    %fade = (seconds => $seconds, ver => $ver);
    return 1 if safe_write($FADE_DATA, $JSON->encode(\%fade));
    warn "Could not save the crossfade: $write_error\n";
    %fade = %before;
    return 0;
}

sub standby { return $link{on} && !$link{live}; }

sub save_link {
    # The code is a password, so only this user can read the file
    safe_write($LINK_DATA, JSON::PP->new->utf8->pretty->canonical->encode(\%link), 1) or warn "Could not save the Link code: $write_error\n";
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
    safe_write($OUTPUT_DATA, JSON::PP->new->utf8->pretty->canonical->encode(\%output)) or warn "Could not save output settings: $write_error\n";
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
    my $repaired = 0;
    if (-f $DATA) {
        my $read = sub {
            open(my $fh, '<:raw', $_[0]) or return undef;
            my $d = eval { local $/; JSON::PP->new->utf8->decode(<$fh>) };
            return ref($d) eq 'HASH' && ref($d->{timers}) eq 'ARRAY' ? $d : undef;
        };
        my $d = $read->($DATA);
        unless ($d) {
            # Never written over: it is put aside, and the copy from one change earlier is used
            (my $aside = $DATA) =~ s/(\.json)?\z/strftime('.damaged-%Y%m%d-%H%M%S.json', localtime())/e;
            rename $DATA, $aside or die "Cannot read $DATA, and it cannot be put aside: $!\n";
            $d = $read->(last_good());
            logit('ERROR', "$DATA could not be read. It is kept as $aside. " . ($d ? 'The slides from one change earlier are used.' : 'There is no earlier copy, so there are no slides.'));
            $repaired = 1 if $d;
        }
        if ($d) {
            for my $r (@{ $d->{timers} || [] }) {
                my $t = norm($r) or next;
                push @timers, $t;
                $next_id = $t->{id} + 1 if $t->{id} >= $next_id;
            }
            $next_id = $d->{next_id} if defined $d->{next_id} && $d->{next_id} > $next_id;
            @services = @{ clean_services($d->{services}) || [] };
            if (is_version($d->{version})) {
                $tver = $d->{version};
                @tpast = grep { is_version($_) } @{ ref($d->{past}) eq 'ARRAY' ? $d->{past} : [] };
                saw_version($_) for $tver, @tpast;
            }
        }
    } else {
        my $n = migrate_legacy();
        if ($n) { print "Imported $n timer(s) from timers.db\n"; save(); }
    }
    tidy_services();
    $tver = new_version() unless defined $tver;
    write_timers() if $repaired;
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
# Takes over what is running and showing after a click. A timer that the click did not touch keeps its own time to the
# thousandth, so many clicks never add up to a delay.
sub go_on {
    my ($new, $show) = @_;
    my $now = mono();
    my $before = $session{state} ? $session{state}{run} : {};
    my $add = $now - $live{stamp};
    for my $id (keys %{ $new->{run} }) {
        my ($x, $y) = ($before->{$id}, $new->{run}{$id});
        next unless $x && $x->{r} && $y->{r};
        my $mine = $x->{e} + $add;
        $y->{e} = $mine if abs($mine - $y->{e}) < 0.06;
    }
    set_live($show);
    $live{stamp} = $now;
    for (my $n = \%live; $n && $n->{timer}; $n = $n->{inset}) {
        my $y = $new->{run}{ $n->{timer}{id} // 0 };
        $n->{elapsed} = $y->{e} if $n->{isRunning} && $y && $y->{r};
    }
}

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
        status   => $output_status,
        cover    => ($cover ? JSON::PP::true : JSON::PP::false),
        closed   => ($closed ? JSON::PP::true : JSON::PP::false),
        unsaved  => ($unsaved ? JSON::PP::true : JSON::PP::false) });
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

# After a crash, a forced quit or sleep, the app opens again as if it had never stopped. What is on the big screen and
# running is written here every 5 seconds and after each click. A normal quit removes the file (app/main.swift).
my $CARRY = $ENV{PROPRE_CARRY};                       # 1: carry on from the file. 0: only write it (the server alone was started again).
(my $CARRY_DATA = $DATA) =~ s{[^/]*\z}{carry-on.json};
my $CARRY_LIMIT = 2 * 3600;                           # later than this, the service is over
my %carry = (ver => '', at => 0, said => 1);
sub keep_state {
    return if !defined $CARRY || !defined $session{ver};
    my $now = mono();
    return if $carry{ver} eq $session{ver} && $now - $carry{at} < 5;
    @carry{qw(ver at)} = ($session{ver}, $now);
    my $text = $JSON->encode({ at => Time::HiRes::time(), shown => ($live{timer} ? $live{timer}{id} : undef), state => session_now() });
    # Not forced onto the disk: that could hold up the timers, and a crash of the app does not lose it
    my $tmp = "$CARRY_DATA.tmp";
    if (open(my $fh, '>:raw', $tmp)) { my $ok = print($fh $text); $ok = close($fh) && $ok; $ok ? rename $tmp, $CARRY_DATA : unlink $tmp; }
}
sub carry_on {
    return unless $CARRY && open(my $fh, '<:raw', $CARRY_DATA);
    my $d = eval { local $/; $JSON->decode(<$fh>) };
    my $gap = ref($d) eq 'HASH' && defined $d->{at} && !ref $d->{at} && $d->{at} =~ /\A[\d.]+\z/ ? Time::HiRes::time() - $d->{at} : -1e9;
    $gap = 0 if $gap < 0 && $gap > -60;
    if ($gap < 0 || $gap > $CARRY_LIMIT) { logit('INFO', 'The app was closed for more than 2 hours, so nothing is carried on.') if $gap > 0; return; }
    my $s = clean_session($d->{state}) or return;
    for my $id (keys %{ $s->{run} }) {
        if (!find_timer($id)) { delete $s->{run}{$id}; next; }
        $s->{run}{$id}{e} += $gap if $s->{run}{$id}{r};
    }
    $s->{selected} = undef unless defined $s->{selected} && find_timer($s->{selected});
    my $shown = clean_id($d->{shown});
    my $top = defined $shown ? find_timer($shown) : undef;
    # Slides that would have followed each other in the meantime
    for (1 .. 50) {
        my $r = $top ? $s->{run}{ $top->{id} } : undef;
        my $next = $r && $r->{r} ? then_of($top) : undef;
        last if !$next || $r->{e} < $top->{duration_seconds};
        my $past = $r->{e} - $top->{duration_seconds};
        delete $s->{run}{ $top->{id} };
        delete $s->{run}{ $next->{id} };
        $s->{run}{ $next->{id} } = { e => $past, r => 1, p => 0, c => undef } unless is_static($next);
        $top = $next;
        $s->{selected} = 0 + $top->{id};
    }
    return unless $top || %{ $s->{run} } || $s->{off};
    set_live(live_of($s, $top));
    @session{qw(ver state changed_at)} = (new_version(), $s, undef);
    $carry{said} = 0;
    logit('INFO', sprintf 'Carried on after %d s: big screen: %s; %d running', $gap, ($top ? "\"$top->{name}\"" : 'nothing'), scalar grep { $_->{r} } values %{ $s->{run} });
}

sub live_now {
    my $now = mono();
    return { timer => $live{timer}, elapsed => 0 + ($live{elapsed} + ($live{isRunning} ? $now - $live{stamp} : 0)),
             isRunning => ($live{isRunning} ? JSON::PP::true : JSON::PP::false), inset => out_node($live{inset}, $now),
             fade => $fade{seconds}, off => ($live{off} ? JSON::PP::true : JSON::PP::false) };   # off: the output window shows black, and stays open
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
    my %reply = (fade => $fade{seconds}, session_key => session_key(), timers_version => $tver, link => link_status());
    if (!$carry{said}) { $carry{said} = 1; $reply{carried} = JSON::PP::true; }   # said once, on the dashboard
    $reply{session} = session_now() if defined $session{ver} && ($body->{session_key} || '') ne $reply{session_key};
    @reply{qw(timers services)} = ([ map { out($_) } @timers ], out_services()) if ($body->{timers_version} || '') ne $tver;
    return json_reply(200, \%reply);
}

# ---------------------------------------------------------------- Link

# An older version on the other Mac knows no services, so then only the timers count
sub same_timers {
    my ($msg, $list) = @_;
    my $theirs = clean_services($msg->{services});
    return 0 if $theirs && $JSON->encode($theirs) ne $JSON->encode(out_services());
    my ($x, $y) = (\@timers, $list);
    my @skip = (qw(created_at updated_at uid), $theirs ? () : 'service_id');
    my $flat = sub { $JSON->encode([ map { my %t = %{ out($_) }; delete @t{@skip}; \%t } sort { $a->{id} <=> $b->{id} } @{ $_[0] } ]) };
    return $flat->($x) eq $flat->($y);
}

# The slides as they were at the last change of each day, for "Go back" in the settings (js/days.js). The last 14 days on which
# something changed. A real copy, and not a link to the same file, so damage to one never reaches the other.
my $KEEP_DAYS = 14;
sub backup_folder { my $f = $DATA; $f =~ s{[^/]*\z}{Backups}; return $f; }
sub slides_text { return JSON::PP->new->utf8->pretty->canonical->encode({ next_id => 0 + $next_id, services => out_services(), order => [ map { 0 + $_->{id} } ordered_timers() ], timers => [ map { out($_) } @timers ] }); }
sub keep_day {
    return unless @timers;   # an empty list never takes the place of a day's slides
    my $folder = backup_folder();
    -d $folder or mkdir $folder or return;
    my $why = $write_error;
    safe_write("$folder/slides-" . strftime('%Y-%m-%d', localtime()) . '.json', slides_text());
    $write_error = $why;     # the slides themselves are saved; a copy that failed is tried again at the next change
    my @days = glob_days($folder);
    @days = sort @days;
    unlink "$folder/" . shift @days while @days > $KEEP_DAYS;
}
sub glob_days { my ($folder) = @_; opendir(my $dh, $folder) or return; return grep { /\Aslides-\d{4}-\d\d-\d\d\.json\z/ } readdir $dh; }

# id => file, newest first: every day, and the 10 newest copies from before a big change
sub backup_files {
    my $folder = backup_folder();
    (my $base = $DATA) =~ s{.*/}{};
    $base =~ s/\.json\z//;
    my %file = map { $_ => "$folder/$_" } glob_days($folder);
    (my $here = $DATA) =~ s{[^/]*\z}{};
    if (opendir(my $dh, length $here ? $here : '.')) {
        my @big = sort { substr($b, -20) cmp substr($a, -20) } grep { /\A\Q$base\E-before-(?:delete|import|link|restore)-\d{8}-\d{6}\.json\z/ } readdir $dh;
        $file{$_} = $here . $_ for @big > 10 ? @big[0 .. 9] : @big;
    }
    return \%file;
}
sub read_backup {
    my ($file) = @_;
    my $d = eval { open(my $fh, '<:raw', $file) or die; local $/; $JSON->decode(<$fh>) };
    return ref($d) eq 'HASH' && ref($d->{timers}) eq 'ARRAY' ? $d : undef;
}
sub same_slides {
    my ($d) = @_;
    my $flat = sub { my ($s, $t) = @_; return $JSON->encode([ $s, map { my %x = %{ out($_) }; delete @x{qw(created_at updated_at uid)}; \%x } sort { $a->{id} <=> $b->{id} } @$t ]); };
    return $flat->(clean_services($d->{services}) || [], [ grep { $_ } map { norm($_) } @{ $d->{timers} } ]) eq $flat->(clean_services(out_services()) || [], \@timers);
}
sub list_backups {
    my $files = backup_files();
    my @list;
    for my $id (keys %$files) {
        my $d = read_backup($files->{$id}) or next;
        my ($why) = $id =~ /-before-([a-z]+)-/;
        push @list, { id => $id, why => $why // '', when => strftime('%Y-%m-%d %H:%M:%S', localtime((stat $files->{$id})[9] || 0)),
                      slides => 0 + @{ $d->{timers} }, services => ref($d->{services}) eq 'ARRAY' && @{ $d->{services} } ? 0 + @{ $d->{services} } : 1, same => (same_slides($d) ? JSON::PP::true : JSON::PP::false) };
    }
    return json_reply(200, [ sort { $b->{when} cmp $a->{when} } @list ]);
}

# Keeps a dated copy of the timers next to the timers file. False if that failed, and then nothing may be replaced.
sub backup_timers {
    my ($why) = @_;
    return 1 unless @timers;
    my $file = $DATA;
    $file =~ s/(\.json)?\z/strftime("-before-$why-%Y%m%d-%H%M%S.json", localtime())/e;
    my $fh;
    if (open($fh, '>:raw', $file)
        && print($fh JSON::PP->new->utf8->pretty->canonical->encode({ next_id => 0 + $next_id, services => out_services(), timers => [ map { out($_) } @timers ] }))
        && close($fh)) { return 1; }
    warn "Could not back up the timers: $!\n";
    return 0;
}

# Timers from a bundle file. They get new ids, so they never mix with timers that are already here or running.
# The whole file is checked before anything changes. Returns an error text, or undef when done.
# Slides from a file or the clipboard, checked and with new numbers. Returns (problem, the slides, old number => new number, next number).
sub read_slides {
    my ($list) = @_;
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
    return (undef, \@new, \%new_id, $id);
}

# into: nothing (the tabs named in the file), the number of a tab here, or 'new' for a new tab
sub import_timers {
    my ($list, $replace, $services, $open, $into) = @_;
    my ($problem, $slides, $ids, $id) = read_slides($list);
    return $problem if defined $problem;
    my @new = @$slides;
    my %new_id = %$ids;
    my $chosen;
    if (defined $into && !$replace) {
        $chosen = !ref $into && $into eq 'new' ? undef : find_service(clean_id($into));
        return 'That tab is not there any more.' unless $chosen || (!ref $into && $into eq 'new');
        return 'There can be at most 30 tabs.' if !$chosen && @services >= 30;
    }
    $_->{then_id} = defined $_->{then_id} ? $new_id{$_->{then_id}} : undef for @new;
    return 'Your timers could not be backed up, so nothing was changed.' if $replace && !backup_timers('import');
    # Services in the file: one with a name that is already here is joined, and the others become new tabs.
    # A file from before there were services goes in the tab that is open.
    $services = clean_services($services);
    @services = () if $replace || (!defined $into && !@timers && @services == 1 && $services);
    push @services, $chosen = new_service() if defined $into && !$replace && !$chosen;
    my %to;
    for my $s (@{ $services || [] }) {
        my $here = $chosen || service_named($s->{name});
        push @services, $here = { %$s, id => new_service_id() } unless $here;
        $here->{groups} = { %{ $s->{groups} }, %{ $here->{groups} || {} } };
        $to{ $s->{id} } = $here->{id};
    }
    my $first = $chosen ? $chosen->{id} : $services ? $to{ $services->[0]{id} } : clean_id($open);
    $_->{service_id} = defined $_->{service_id} && defined $to{ $_->{service_id} } ? $to{ $_->{service_id} } : $first for @new;
    @timers = () if $replace;
    fresh_uids(@new);
    for my $t (@new) { $t->{hot_key} = '' if has_key($t->{hot_key}, $t->{service_id} // $services[0]{id}); }
    push @timers, @new;
    $next_id = $id;
    save();
    return (undef, $new[0]{service_id});
}

# A slide that comes into another tab brings the colour of its group, unless that tab has one for it
sub bring_group {
    my ($group, $from, $to) = @_;
    my $colour = ($from && $from->{groups} || {})->{$group} or return;
    $to->{groups} ||= {};
    $to->{groups}{$group} = $colour unless $to->{groups}{$group};
}

# Copy, cut, paste and delete, for one slide or many (js/clip.js). Answers with every slide, and "ids": the ones it was about.
my %deleted = (token => '');   # what was deleted last, for Undo
sub slide_action {
    my ($do, $body) = @_;
    my $answer = sub { return json_reply(200, { @_, services => out_services(), timers => [ map { out($_) } @timers ] }); };
    if ($do eq 'restore') {
        return err(404, 'This can no longer be undone.') unless $deleted{token} ne '' && ($body->{token} // '') eq $deleted{token};
        my @back = grep { !find_timer($_->{id}) } @{ $deleted{timers} };
        push @timers, @back;
        for (@{ $deleted{links} }) {   # the slides that pointed to them
            my ($id, $what, $to) = @$_;
            my $t = find_timer($id) or next;
            $t->{$what} = $to if !defined $t->{$what} && ($what eq 'then_id' || !grep { defined $_->{inset_id} && $_->{inset_id} == $to } @timers);
        }
        my %small;
        for my $t (@timers) { $t->{inset_id} = undef if defined $t->{inset_id} && (!find_timer($t->{inset_id}) || $small{ $t->{inset_id} }++); }
        for my $t (@back) { $t->{then_id} = undef if defined $t->{then_id} && !find_timer($t->{then_id}); }
        %deleted = (token => '');
        save();
        return $answer->(ids => [ map { 0 + $_->{id} } @back ]);
    }
    if ($do eq 'undo') {   # the slides and tabs as they were before or after a change (js/undo.js)
        my $tabs = clean_services($body->{services});
        return err(400, 'That cannot be undone.') unless $tabs && ref($body->{timers}) eq 'ARRAY' && @{ $body->{timers} } <= 2000;
        my %seen;
        my @list = grep { $_ && $_->{id} > 0 && !$seen{ $_->{id} }++ } map { norm($_) } @{ $body->{timers} };
        return err(400, 'That cannot be undone.') if @list != @{ $body->{timers} };
        return err(500, 'Your slides could not be backed up, so nothing was changed.') if $body->{keep} && !backup_timers('restore');
        @timers = @list;
        @services = @$tabs;
        for (@timers) { $next_id = $_->{id} + 1 if $_->{id} >= $next_id; }
        %deleted = (token => '');
        save();
        return $answer->();
    }
    if ($do eq 'paste') {
        my $to = find_service(clean_id($body->{service_id})) or return err(400, 'That tab is not there any more.');
        my ($problem, $new, $new_id, $id) = read_slides($body->{timers});
        return err(400, $problem) if defined $problem;
        my %inside = map { $_->{inset_id} => 1 } grep { defined $_->{inset_id} } @$new;
        for my $t (@$new) {
            bring_group($t->{group_name}, find_service($t->{service_id}), $to);
            $t->{uid} = new_uid();
            $t->{service_id} = $to->{id};
            # "At 0:00 go to": the copy of that slide when it was copied too, or else that slide itself
            $t->{then_id} = $new_id->{ $t->{then_id} } // (find_timer($t->{then_id}) ? $t->{then_id} : undef) if defined $t->{then_id};
            $t->{hot_key} = '' if has_key($t->{hot_key}, $to->{id});
            $t->{name} = substr($t->{name}, 0, 32) . ' (copy)' if !$inside{ $t->{id} } && grep { $_->{service_id} == $to->{id} && $_->{name} eq $t->{name} } @timers;
            @$t{qw(created_at updated_at)} = (now_stamp(), now_stamp());
        }
        push @timers, @$new;
        $next_id = $id;
        save();
        return $answer->(ids => [ map { 0 + $_->{id} } grep { !$inside{ $_->{id} } } @$new ]);
    }

    my @these = grep { defined } map { find_timer(clean_id($_) // 0) } @{ ref($body->{ids}) eq 'ARRAY' ? $body->{ids} : [] };
    return err(404, 'Those slides are not there any more.') unless @these;
    if ($do eq 'move') {
        my $to = find_service(clean_id($body->{service_id})) or return err(400, 'That tab is not there any more.');
        for my $t (@these) {
            next if $t->{service_id} == $to->{id};
            bring_group($t->{group_name}, find_service($t->{service_id}), $to);
            $t->{hot_key} = '' if has_key($t->{hot_key} // '', $to->{id}, $t);
            $t->{service_id} = $to->{id};
            $t->{updated_at} = now_stamp();
        }
        save();   # the small timers go with their slide
        return $answer->(ids => [ map { 0 + $_->{id} } @these ]);
    }
    if ($do eq 'delete') {
        my %gone = map { $_->{id} => 1 } @these;
        my @links;
        for my $t (@timers) {
            next if $gone{ $t->{id} };
            for my $what (qw(inset_id then_id)) {
                next unless defined $t->{$what} && $gone{ $t->{$what} };
                push @links, [ $t->{id}, $what, $t->{$what} ];
                $t->{$what} = undef;
            }
        }
        %deleted = (token => new_uid(), timers => [ @these ], links => \@links);
        @timers = grep { !$gone{ $_->{id} } } @timers;
        save();
        return $answer->(ids => [ map { 0 + $_ } keys %gone ], token => $deleted{token});
    }
    return err(404, 'Not found');
}

sub take_timers {
    my ($msg, $list, $backup) = @_;
    return 0 if $backup && !backup_timers('link');
    my %seen;
    @tpast = grep { !$seen{$_}++ } @tpast, $tver, grep { is_version($_) } @{ $msg->{past} };
    my $services = clean_services($msg->{services});
    if ($services) { @services = @$services; }
    else { my %was = map { $_->{id} => $_->{service_id} } @timers; $_->{service_id} = $was{ $_->{id} } for @$list; }
    @timers = @$list;
    tidy_services();
    $tver = $msg->{tver};
    @tpast = grep { $_ ne $tver } @tpast;
    for ($msg->{next_id}, map { $_->{id} + 1 } @timers) { $next_id = $_ if defined $_ && !ref $_ && /\A\d{1,9}\z/ && $_ > $next_id; }
    write_timers();
    return 1;
}

# After a sync the slides can have other numbers. What is running and showing here goes on, whatever the other Mac does.
# $was: number => uid before the sync. Answers with 1 when the slide on the big screen is gone.
sub uids_now { return { map { $_->{id} => $_->{uid} } @timers }; }
sub keep_session {
    my ($was, $order) = @_;
    my $s = session_now() or return 0;
    my %now = map { $_->{uid} => 0 + $_->{id} } @timers;
    my $to = sub { my $uid = defined $_[0] ? $was->{ $_[0] } : undef; return defined $uid ? $now{$uid} : undef; };
    my %run;
    for my $id (keys %{ $s->{run} }) { my $new = $to->($id); $run{$new} = $s->{run}{$id} if defined $new; }
    $s->{run} = \%run;
    $s->{order} = $order || [ grep { defined } map { $to->($_) } @{ $s->{order} } ];
    $s->{selected} = $to->($s->{selected});
    my $top = $live{timer} ? find_timer($to->($live{timer}{id})) : undef;
    return 1 if $live{timer} && !$top;
    set_live(live_of($s, $top));
    $session{state} = $s;
    $session{adj}++;
    return 0;
}

# What to say when a sync would take away the slide on the big screen, or undef. $kept: the uids that will be here.
# Somebody at this Mac may do it on standby: then the big screen goes on with what the other Mac shows.
sub shown_would_go {
    my ($kept, $by_hand) = @_;
    my $on = $live{timer} ? find_timer($live{timer}{id}) : undef;
    return undef if !$on || $kept->{ $on->{uid} } || ($by_hand && standby());
    return "\"$on->{name}\" is on the big screen of " . local_hostname() . ', and it would be removed. Show another slide there first.';
}
sub show_theirs {
    set_live({});
    @session{qw(ver state changed_at)} = (undef, undef, undef);
    $join = 1;
}

# Copies every slide and tab from the other Mac. Returns an error text, or undef when done.
sub take_all {
    my ($msg, $list, $by_hand) = @_;
    my $problem = shown_would_go({ map { $_->{uid} => 1 } @$list }, $by_hand);
    return $problem if defined $problem;
    my $was = uids_now();
    take_timers($msg, $list, 1) or return 'The timers could not be backed up, so nothing was changed.';
    my $theirs = clean_session($msg->{session});
    show_theirs() if keep_session($was, $theirs ? $theirs->{order} : undef);
    return undef;
}

# Copies some tabs from the other Mac. A tab with the same name is replaced, a new one is added, and the rest of this
# Mac is left alone. Returns an error text, or undef when done.
sub copy_services {
    my ($msg, $list, $ids, $by_hand) = @_;
    my %want = map { $_ => 1 } grep { defined } map { clean_id($_) } @{ ref($ids) eq 'ARRAY' ? $ids : [] };
    my @from = grep { $want{ $_->{id} } } @{ clean_services($msg->{services}) || [] };
    return 'Choose at least one tab.' unless @from;
    my %here = map { my $s = service_named($_->{name}); ($_->{id} => $s) } @from;
    my %old = map { $_->{id} => 1 } grep { $_ } values %here;
    my %incoming = map { $_->{id} => 1 } @from;
    my %gone = map { $_->{id} => 1 } grep { $old{ $_->{service_id} } } @timers;
    my $problem = shown_would_go({ map { $_->{uid} => 1 } (grep { !$gone{ $_->{id} } } @timers), (grep { defined $_->{service_id} && $incoming{ $_->{service_id} } } @$list) }, $by_hand);
    return $problem if defined $problem;
    return 'The timers could not be backed up, so nothing was changed.' if %gone && !backup_timers('link');

    my $was = uids_now();
    @timers = grep { !$gone{ $_->{id} } } @timers;
    for my $s (@from) {
        if (my $old = $here{ $s->{id} }) { @$old{qw(colour groups)} = @$s{qw(colour groups)}; next; }
        push @services, $here{ $s->{id} } = { %$s, id => (find_service($s->{id}) ? new_service_id() : $s->{id}), name => $s->{name} };
    }
    # They keep their numbers where those are free, so both Macs know them as the same slides
    for (@timers, @$list) { $next_id = $_->{id} + 1 if $_->{id} >= $next_id; }
    my $order = clean_session($msg->{session});
    my %place;
    if ($order) { $place{ $order->{order}[$_] } = $_ for 0 .. $#{ $order->{order} }; }
    my @new = map { { %$_ } } sort { ($place{ $a->{id} } // 1e9) <=> ($place{ $b->{id} } // 1e9) }
              grep { defined $_->{service_id} && $here{ $_->{service_id} } } @$list;
    my %new_id = map { $_->{id} => (find_timer($_->{id}) ? $next_id++ : $_->{id}) } @new;
    for my $t (@new) {
        $t->{id} = $new_id{ $t->{id} };
        $t->{service_id} = $here{ $t->{service_id} }{id};
        for my $k (qw(inset_id then_id)) { $t->{$k} = $new_id{ $t->{$k} } if defined $t->{$k}; }
    }
    fresh_uids(@new);
    push @timers, @new;
    for my $t (@timers) { $t->{then_id} = undef if defined $t->{then_id} && !find_timer($t->{then_id}); }
    show_theirs() if keep_session($was);
    save();
    return undef;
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
    return { fade => $fade{seconds}, fade_ver => $fade{ver}, node => $link{node}, tver => $tver, past => \@tpast, next_id => 0 + $next_id, services => out_services(), timers => [ map { out($_) } @timers ],
             sver => $session{ver}, session => session_now(), live => live_now(), invite => $link{invite}, screen => screen_name(), may_change => $link{live}, push => $push, push_done => $push_done, push_error => $push_error,
             age => (defined $session{changed_at} ? 0 + (mono() - $session{changed_at}) : undef) };
}

# Goes up when there is news for the other Mac
sub link_key { return join '|', $link{live}, $tver, (defined $session{ver} ? $session{ver} : ''), $link{invite}, $link{on}, screen_name(), $fade{ver} || '', ($push ? $push->{id} : ''), $push_done; }

my $NO_CLICK = 1e9;                      # seconds: as old as nothing else
# Are the slides the same on both Macs? If not, who changed something since the last sync: they did, we did, or both.
sub compare_slides {
    my ($msg, $list) = @_;
    $peer{instep} = $msg->{tver} eq $tver ? 1 : 0;
    $peer{differ} = !$peer{instep} && !same_timers($msg, $list) ? 1 : 0;
    $peer{news} = !$peer{differ} ? '' : (grep { defined $_ && $_ eq $tver } @{ $msg->{past} }) ? 'theirs' : (grep { $_ eq $msg->{tver} } @tpast) ? 'mine' : 'both';
    $peer{looked} = $tver;
}

sub take_message {
    my ($msg, $by_hand) = @_;   # by hand: looks again at the last message, because something was pressed here
    my $late = $by_hand && $peer{seen} ? mono() - $peer{seen} : 0;
    return unless ref($msg) eq 'HASH' && is_version($msg->{tver}) && ref($msg->{timers}) eq 'ARRAY';
    return if !defined $msg->{node} || ref $msg->{node} || $msg->{node} !~ /\A[0-9a-f]{12}\z/ || $msg->{node} eq $link{node};
    $msg->{past} = [] unless ref($msg->{past}) eq 'ARRAY';
    my @list = grep { defined } map { peer_timer($_) } @{ $msg->{timers} };
    saw_version($_) for $msg->{tver}, (is_version($msg->{sver}) ? $msg->{sver} : ());

    my $apart = standby() || !$msg->{may_change};   # one of the two is being repaired
    if (!$apart && is_version($msg->{fade_ver}) && defined clean_seconds($msg->{fade})) {
        saw_version($msg->{fade_ver});
        set_fade(clean_seconds($msg->{fade}), $msg->{fade_ver}) if !defined $fade{ver} || version_cmp($msg->{fade_ver}, $fade{ver}) > 0;
    }

    # Some tabs that somebody sent from the other Mac. The answer goes back with our next message.
    my $in = ref($msg->{push}) eq 'HASH' ? $msg->{push} : {};
    if (!$by_hand && is_version($in->{id}) && $in->{id} ne $push_done) {
        $push_done = $in->{id};
        $push_error = ($in->{all} ? take_all($msg, \@list) : copy_services($msg, \@list, $in->{tabs})) // '';
    }
    if ($push && ($msg->{push_done} || '') eq $push->{id}) {
        $push_note = defined $msg->{push_error} && !ref $msg->{push_error} && length $msg->{push_error} ? substr($msg->{push_error}, 0, 200) : 'done';
        $push = undef;
    }

    # The same timers under two versions: both Macs settle on the higher one
    take_timers($msg, \@list, 0) if $msg->{tver} ne $tver && same_timers($msg, \@list) && version_cmp($msg->{tver}, $tver) > 0;
    compare_slides($msg, \@list);
    return if $apart && !$join;
    return unless is_version($msg->{sver});
    my $theirs = clean_session($msg->{session}) or return;
    my $their_live = ref($msg->{live}) eq 'HASH' ? $msg->{live} : {};
    if (!$peer{instep}) { ($theirs, $their_live) = shared_part($theirs, $their_live, \@list) or return; }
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
        # Nobody clicked since it was opened: any click wins. It just went live again: the other Mac wins (see "live" in link_action).
        my ($a, $b) = map { $_ // $NO_CLICK } $age, $my_age;
        if (abs($a - $b) > 0.25) { $take = $a < $b; }
        else { $take = version_cmp($msg->{sver}, $session{ver}) > 0; }   # clicked at the same moment
    }
    return unless $take;
    log_clicks($theirs, $their_live, 'Other Mac') unless defined $session{ver} && $session{ver} eq $msg->{sver};
    set_live($their_live);
    $live{stamp} -= $late if $late;   # it goes on counting from when the message came
    @session{qw(ver state changed_at)} = ($msg->{sver}, $theirs, defined $age ? mono() - $age - $late : undef);
    $join = 0;
}

# What makes two copies of a slide play the same
sub looks_of {
    my ($t, $list) = @_;
    my %uid = map { $_->{id} => $_->{uid} } @$list;
    my %l = %{ out($t) };
    delete @l{qw(id service_id group_name highlight hot_key click_start name created_at updated_at)};
    for my $k (qw(inset_id then_id)) { $l{$k} = $uid{ $l{$k} } if defined $l{$k}; }
    return $JSON->encode(\%l);
}

# The Macs have different slides, and somebody clicked on the other one. If its slide on the big screen is here too, this
# Mac follows, and slides that are only here keep their times. If it is not, nothing happens here (an empty list).
# It only follows with slides that are the same on both, or an old length could stop its timer early.
sub shared_part {
    my ($theirs, $live, $list) = @_;
    my %mine = map { $_->{uid} => $_ } @timers;
    my %to;
    for my $x (@$list) {
        my $t = $mine{ $x->{uid} } or next;
        $to{ $x->{id} } = $t->{id} if $join || looks_of($t, \@timers) eq looks_of($x, $list);
    }
    my $shown = ref($live->{timer}) eq 'HASH' ? clean_id($live->{timer}{id}) : undef;
    return () unless defined $shown && defined $to{$shown};
    my $now = session_now() || { order => [], open => [], run => {} };
    my %run = %{ $now->{run} };
    for my $id (keys %to) {
        delete $run{ $to{$id} };
        $run{ $to{$id} } = $theirs->{run}{$id} if $theirs->{run}{$id};
    }
    my $renumber = sub {
        my ($n, $depth) = @_;
        return undef if ref($n) ne 'HASH' || ref($n->{timer}) ne 'HASH' || $depth > 8;
        my $id = clean_id($n->{timer}{id}) // 0;
        return { %$n, timer => { %{ $n->{timer} }, id => $to{$id} // $id }, inset => __SUB__->($n->{inset}, $depth + 1) };
    };
    my $sel = $theirs->{selected};
    return ({ %$theirs, order => $now->{order}, run => \%run, selected => (defined $sel && defined $to{$sel} ? $to{$sel} : $to{$shown}) },
            { %{ $renumber->($live, 0) }, off => $live->{off} });
}

# The slides of this Mac that the other one does not have: showing one asks first
sub only_here {
    my %has = map { my $t = norm($_); $t ? ($t->{uid} => 1) : () } @{ $peer{msg}{timers} };
    return [ map { 0 + $_->{id} } grep { !$has{ $_->{uid} } } @timers ];
}

sub link_status {
    my $now = mono();
    my $st = $peer{status};
    my $up = $link{on} && $st->{connected} && $now - $peer{app_seen} < 3 && $peer{msg} && $now - $peer{seen} < 4;
    # Something was changed here since the last message came: known at once, or LIVE could be pressed without the question
    compare_slides($peer{msg}, [ grep { defined } map { peer_timer($_) } @{ $peer{msg}{timers} } ]) if $up && ($peer{looked} // '') ne $tver;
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
             differ => ($up && $peer{differ} ? JSON::PP::true : JSON::PP::false), news => ($up ? $peer{news} || '' : ''),
             tabs => ($up && $peer{differ} ? peer_tabs() : undef), only_here => ($up && $peer{differ} ? only_here() : []), push => ($push ? 'sending' : $push_note),
             mine => scalar(@timers), theirs => ($up ? scalar @{ $peer{msg}{timers} } : 0) };
}

# The tabs of the other Mac with their number of slides, or undef when it has an older version without tabs
sub peer_tabs {
    my $list = clean_services($peer{msg}{services}) or return undef;
    my @all = grep { ref($_) eq 'HASH' } @{ $peer{msg}{timers} };
    my %small = map { $_->{inset_id} => 1 } grep { defined $_->{inset_id} } @all;
    my %n;
    $n{ $_->{service_id} // '' }++ for grep { !$small{ $_->{id} // '' } } @all;
    return [ map { { %$_, n => $n{ $_->{id} } || 0 } } @$list ];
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
        my $back = $body->{on} && !$link{live};
        $link{live} = $body->{on} ? 1 : 0;
        save_link();
        # Back in the service: this Mac shows what the other live Mac shows. What was clicked here on standby never goes there.
        # Only a click after this moment counts again. With no other live Mac, everything here stays as it is.
        if ($back && defined $session{ver}) {
            my $other = link_status()->{other_live} ? $peer{msg} : undef;
            my $age = $other && defined $other->{age} && !ref $other->{age} && $other->{age} =~ /\A[\d.eE+]+\z/ ? $other->{age} : 0;
            $session{changed_at} = mono() - ($age > $NO_CLICK ? $age : $NO_CLICK) - ($other ? $NO_CLICK : 0);
            take_message($other, 1) if $other;
        }
        $join = 0 unless $link{live};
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
        $push_note = '';
        if (ref($body->{tabs}) eq 'ARRAY') {   # only these tabs
            return err(400, 'The other Mac has an older version of ProPre2.0. Update it to choose tabs.') unless peer_tabs();
            if ($what eq 'send') {
                my @tabs = map { $_->{id} } grep { defined } map { find_service(clean_id($_)) } @{ $body->{tabs} };
                return err(400, 'Choose at least one tab.') unless @tabs;
                $push = { id => new_version(), tabs => \@tabs };
            } else {
                my $problem = copy_services($peer{msg}, [ grep { defined } map { peer_timer($_) } @{ $peer{msg}{timers} } ], $body->{tabs}, 1);
                return err(400, $problem) if defined $problem;
                take_message($peer{msg}, 1);   # finds out at once whether both are the same now
            }
        }
        elsif ($what eq 'send') { $push = { id => new_version(), all => 1 }; }
        else {
            my $problem = take_all($peer{msg}, [ grep { defined } map { peer_timer($_) } @{ $peer{msg}{timers} } ], 1);
            return err(400, $problem) if defined $problem;
            take_message($peer{msg}, 1);
        }
        return json_reply(200, link_status());
    }
    else { return err(404, 'Not found'); }
    @peer{qw(seen msg differ instep news)} = (0, undef, 0, 0, '');
    ($push, $push_note, $join) = (undef, '', 0);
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

# ---------------------------------------------------------------- Phone remote

# A phone can show slides, start, pause, restart and move timers, and add and change slides. It cannot delete anything. It gets its own key by scanning
# the QR code in the settings. Only a hash of the key is kept, and removing the phone here makes its key useless.
my $phone_host = '';   # this Mac's own name for phones, such as propre-3f9a.local (app/PhoneName.swift). Never changes.
our $reached = '';     # the number the phone used, for when the name does not work
my ($pair_code, $pair_ends) = ('', 0);   # works once, for ten minutes
my $PAIR_SECONDS = 600;

sub load_remote {
    my $d = eval { open(my $fh, '<:raw', $REMOTE_DATA) or die; local $/; $JSON->decode(<$fh>) };
    return unless ref($d) eq 'HASH' && ref($d->{phones}) eq 'ARRAY';
    $phone_host = $d->{host} if ($d->{host} // '') =~ /\Apropre-[0-9a-f]{4}\.local\z/;
    @phones = grep { ref($_) eq 'HASH' && ($_->{id} || '') =~ /\A[0-9a-f]{12}\z/ && ($_->{hash} || '') =~ /\A[0-9a-f]{64}\z/ } @{ $d->{phones} };
}

sub save_remote {
    return safe_write($REMOTE_DATA, $JSON->encode({ phones => \@phones, host => $phone_host }), 1);
}

# The addresses a phone could use, Wi-Fi first
sub remote_addresses {
    my %kind;
    my $ports = `/usr/sbin/networksetup -listallhardwareports 2>/dev/null` || '';
    while ($ports =~ /Hardware Port: (.*)\nDevice: (\S+)/g) { $kind{$2} = $1 eq 'Wi-Fi' ? 'Wi-Fi' : 'Cable'; }
    my ($dev, @found) = ('');
    for my $line (split /\n/, `/sbin/ifconfig 2>/dev/null` || '') {
        $dev = $1 if $line =~ /\A(\w+): /;
        next unless $line =~ /\A\s+inet (\d+\.\d+\.\d+\.\d+)/;
        my $ip = $1;
        push @found, { ip => $ip, kind => $kind{$dev} || 'Other' } unless $ip =~ /\A(?:127|169\.254)\./;
    }
    my %rank = ('Wi-Fi' => 0, Cable => 1, Other => 2);
    return [ sort { $rank{$a->{kind}} <=> $rank{$b->{kind}} } @found ];
}

# From the settings on this computer
sub remote_admin {
    my ($what, $body) = @_;
    my %more;
    if ($what eq 'code') {
        ($pair_code, $pair_ends) = (substr(unpack('H*', random_bytes()), 0, 20), mono() + $PAIR_SECONDS);
        %more = (code => $pair_code, addresses => remote_addresses(), port => 0 + $PORT);
    }
    if ($what eq 'remove') {
        my $id = defined $body->{id} && !ref $body->{id} ? $body->{id} : '';
        my @before = @phones;
        @phones = grep { $_->{id} ne $id } @phones;
        unless (save_remote()) { @phones = @before; return err(500, 'The phone could not be removed. Try again.'); }
    }
    $phone_host = 'propre-' . substr(unpack('H*', random_bytes()), 0, 4) . '.local' if $phone_host eq '' && ($what eq 'code' || @phones);
    my $now = mono();
    return json_reply(200, { %more, host => $phone_host, waiting => ($pair_code ne '' && $now < $pair_ends ? JSON::PP::true : JSON::PP::false),
        phones => [ map { { id => $_->{id}, name => $_->{name}, here => ($now - ($phone_seen{$_->{id}} || -99) < 4 ? JSON::PP::true : JSON::PP::false) } } @phones ] });
}

# From a phone
our $click_from = 'At 0:00';   # or the name of a phone, for the log

sub remote_request {
    my ($what, $rawbody) = @_;
    my $body = parse_body($rawbody);
    return err(400, 'Invalid JSON') unless ref($body) eq 'HASH';
    my $text = sub { my $v = $body->{$_[0]}; return defined $v && !ref $v ? "$v" : ''; };

    if ($what eq 'pair') {
        return err(401, 'This code has been used or is too old. Make a new one on the Mac.')
            unless $pair_code ne '' && mono() < $pair_ends && $text->('code') eq $pair_code;
        return err(400, 'Too many phones. Remove one on the Mac first.') if @phones >= 20;
        my $key = substr(unpack('H*', random_bytes()), 0, 32);
        my $id = substr(unpack('H*', random_bytes()), 0, 12);
        push @phones, { id => $id, name => clean_name(clean_text($text->('name'))) || 'Phone', hash => sha256_hex($key) };
        unless (save_remote()) { pop @phones; return err(500, 'The phone could not be saved. Try again.'); }
        $pair_code = '';
        return json_reply(200, { key => $key });
    }

    my $key = $text->('key');
    my ($phone) = $key =~ /\A[0-9a-f]{32}\z/ ? grep { $_->{hash} eq sha256_hex($key) } @phones : ();
    return err(401, 'This phone is not paired with this Mac.') unless $phone;
    $phone_seen{$phone->{id}} = mono();
    if ($what eq 'do') {
        local $click_from = "Phone \"$phone->{name}\"";
        my ($action, $id) = ($text->('action'), $text->('id'));
        my $was = $action =~ /\A(?:time|restart)\z/ && find_timer(clean_id($id)) ? run_of($id) : undef;
        my $problem = $action eq 'undo' ? undo_step($phone->{id}, $text->('step')) : remote_do($action, $id, $body);
        return err(400, $problem) if defined $problem;
        keep_time_step($phone->{id}, $action, $id, $was, $body) if $was;
    }
    if ($what eq 'save') {
        local $click_from = "Phone \"$phone->{name}\"";
        my $problem = remote_save($body, $phone->{id});
        return err(400, $problem) if defined $problem;
    }
    if ($what eq 'sync') {
        my $problem = remote_sync($text->('way'), $text->('news'), $phone->{name});
        return err(400, $problem) if defined $problem;
    }
    return remote_state($phone->{id});
}

# Sync from a phone: all slides one way, with the same rules and backup as Sync on the dashboard. "news" is what the phone
# said about it when it was pressed: if that changed meanwhile, the person has to look again.
sub remote_sync {
    my ($way, $news, $name) = @_;
    my $link = link_status();
    return 'The other Mac is not connected.' unless $link->{connected};
    return 'Both Macs have the same slides already.' unless $link->{differ};
    return 'The slides are being sent already.' if $push;
    return 'Choose which slides to keep.' unless in_list($way, qw(mine theirs));
    return 'The slides were changed meanwhile. Press Unsynced again.' if $news ne $link->{news};
    logit('INFO', "Phone \"$name\": sync, " . ($way eq 'mine' ? 'sends the slides of this Mac' : 'gets the slides of the other Mac')) if $LOGGING;
    my ($status, undef, $reply) = link_action($way eq 'mine' ? 'send' : 'fetch', {});
    return $status >= 400 ? $JSON->decode($reply)->{error} || 'That did not work.' : undef;
}

# For the phone: how the slides differ, and the services that a sync would take away. Undef when they are the same.
sub sync_state {
    my ($link) = @_;
    return undef unless $link->{connected} && $link->{differ};
    my %used = map { $_->{service_id} => 1 } @timers;
    my $theirs = $link->{tabs} || [];
    my $missing = sub { my ($list, $in) = @_; my %in = map { lc $_->{name} => 1 } @$in; return [ map { $_->{name} } grep { !$in{ lc $_->{name} } } @$list ]; };
    return { news => $link->{news}, linked => ($link->{live} && $link->{other_live} ? 1 : 0),
             lost_there => $missing->([ grep { $_->{n} } @$theirs ], \@services),
             lost_here => ($link->{tabs} ? $missing->([ grep { $used{ $_->{id} } } @services ], $theirs) : []) };
}

sub is_static { my ($t) = @_; return $t->{type} eq 'blank' || $t->{type} eq 'text'; }

sub host_of {
    my ($t) = @_;
    for my $x (@timers) { return $x if !is_static($x) && defined $x->{inset_id} && $x->{inset_id} == $t->{id}; }
    return undef;
}

sub small_of { my ($t) = @_; return is_static($t) || !defined $t->{inset_id} ? undef : find_timer($t->{inset_id}); }

# The same rules as a click on the dashboard (selectTimer, startTimer and pauseTimer in index.html)
# Adds a slide, or changes the name, title, length or message of one. It goes through the same checks as on the dashboard.
# Undo on a phone: takes back what that same phone did last. Only for two minutes, so that a tap by accident later cannot
# take time off a timer that everybody is looking at.
my (%steps, $step_count);
my $UNDO_SECONDS = 120;
sub last_step {
    my ($phone) = @_;
    my $list = $steps{$phone} ||= [];
    @$list = grep { mono() - $_->{at} < $UNDO_SECONDS } @$list;
    return $list->[-1];
}
sub add_step { my ($phone, %step) = @_; push @{ $steps{$phone} }, { %step, at => mono(), n => ++$step_count }; }
sub run_of { my ($id) = @_; my $s = session_now(); return { e => 0, r => 0, p => 0, c => undef, %{ ($s && $s->{run}{ 0 + $id }) || {} } }; }
sub set_run {   # what is on the big screen stays there
    my ($t, $r) = @_;
    my $s = session_now() or return;
    $r->{p} = $r->{r} || $r->{e} == 0 || ($t->{type} ne 'countup' && $r->{e} >= $t->{duration_seconds}) ? 0 : 1;
    if ($r->{r} || $r->{e} != 0) { $s->{run}{ $t->{id} } = $r; } else { delete $s->{run}{ $t->{id} }; }
    put_live($s, $live{timer} ? find_timer($live{timer}{id}) : undef);
}
sub keep_time_step {
    my ($phone, $action, $id, $was, $body) = @_;
    my $t = find_timer($id) or return;
    my $now = run_of($id);
    return if abs($now->{e} - $was->{e}) < 0.05 && $now->{r} == $was->{r};
    my $by = $body->{by};
    my $what = $action eq 'restart' ? 'Restart of "' . $t->{name} . '"' : defined $by ? sprintf('"%s" %s%d min', $t->{name}, $by < 0 ? "\x{2212}" : '+', abs($by) / 60)
        : sprintf('"%s" set to %d:%02d', $t->{name}, $body->{to} / 60, $body->{to} % 60);
    add_step($phone, what => $action, id => $t->{id}, was => $was, now => $now, text => $what);
}
# The time a timer would have if it had not been put back to its start. Undef when somebody moved it since.
sub time_again {
    my ($step) = @_;
    my ($was, $cur, $past) = ($step->{was}, run_of($step->{id}), mono() - $step->{at});
    return undef if $cur->{e} > $past + 1 || $cur->{e} < 0 || ($cur->{r} && $cur->{e} < $past - 1.5);
    return { %$was, e => $was->{e} + $past } if $was->{r} && !$step->{now}{r} && !$cur->{r};   # Restart had stopped it
    return { %$cur, e => $was->{e} + $cur->{e}, c => $was->{c} };
}
sub undo_step {
    my ($phone, $n) = @_;
    my $step = last_step($phone) or return 'There is nothing to undo any more.';
    return undef if $n ne $step->{n};   # the same tap sent again
    my $t = find_timer($step->{id});
    my $drop = sub { pop @{ $steps{$phone} }; return $_[0]; };
    return $drop->('That slide is not on the Mac any more.') unless $t;
    if ($step->{what} eq 'time') {
        my ($r, $by) = (run_of($t->{id}), $step->{now}{e} - $step->{was}{e});
        return $drop->('That timer was moved or restarted since.') if $r->{e} < $step->{now}{e} - 0.5;
        $r->{e} -= $by;
        my $length = $t->{duration_seconds};
        return $drop->('There is less time left than that.') if $t->{type} ne 'countup' && $by < 0 && $r->{e} >= $length && $step->{was}{e} < $length;
        set_run($t, $r);
    }
    elsif ($step->{what} eq 'restart') {
        my $r = time_again($step) or return $drop->('That timer was moved since.');
        set_run($t, $r);
    }
    elsif ($step->{what} eq 'add') {
        for (my $x = \%live; $x && $x->{timer}; $x = $x->{inset}) { return 'That slide is on the big screen. Show another one first.' if $x->{timer}{id} == $t->{id}; }
        return 'That timer is running. Restart it first.' if run_of($t->{id})->{r};
        return $drop->('That slide was changed since.') if $JSON->encode(out($t)) ne $step->{as};
        slide_action('delete', { ids => [ $t->{id} ] });
    }
    else {
        return $drop->('That slide was changed since.') if grep { ($t->{$_} // '') ne ($step->{set}{$_} // '') } keys %{ $step->{set} };
        my $r = $step->{was} ? time_again($step) : undef;
        my ($status) = route('PUT', "/api/timers/$t->{id}", $JSON->encode($step->{old}), 1);
        return 'That could not be undone.' if $status >= 400;
        if ($r) { set_run($t, $r); } elsif (my $s = session_now()) { put_live($s, $live{timer} ? find_timer($live{timer}{id}) : undef); }
    }
    logit('INFO', "$click_from: undid $step->{text}") if $LOGGING;
    return $drop->(undef);
}

my @saved_from_phone;   # a phone that got no answer sends the same new slide again, which must not make a second one
sub remote_save {
    my ($body, $phone) = @_;
    my $id = clean_id($body->{id});
    my $old = defined $id ? find_timer($id) : undef;
    return 'That slide is not on the Mac any more.' if defined $body->{id} && !$old;
    my %f = map { $_ => $body->{$_} } grep { defined $body->{$_} && !ref $body->{$_} } qw(name title text duration_seconds);
    return 'The name is too long.' if length($f{name} // '') > 60 || length($f{title} // '') > 60;
    # The two switches. Messages and small timers do not have them, as in the right-click menu on the Mac.
    my $switches = $old ? !is_static($old) && !host_of($old) : ($body->{type} // '') ne 'text';
    for my $k ($switches ? qw(click_start show_current_time) : ()) { $f{$k} = $body->{$k} ? 1 : 0 if defined $body->{$k} && !ref $body->{$k}; }
    # "At 0:00": nothing is stay, "over" is count up in red, and a number is the slide to go to. The same choices as on the Mac
    # (js/at-zero.js): only for countdowns, only slides of the same service, and a small timer goes to no slide.
    my $counts = ($old ? $old->{type} : in_list($body->{type}, qw(countup text)) ? 'countup' : 'countdown') =~ /\A(?:countdown|altar-call)\z/;
    if ($counts && defined $body->{zero} && !ref $body->{zero}) {
        my $zero = $body->{zero};
        return 'Choose what happens at 0:00.' unless $zero =~ /\A(?:over|\d{1,9}|)\z/;
        my $next = $zero =~ /\A\d/ ? find_timer($zero) : undef;
        if ($zero =~ /\A\d/) {
            return 'The slide to go to is not on the Mac any more.' if !$next || host_of($next);
            return 'A small timer cannot go to a slide.' if $old && host_of($old);
            my $home = $old ? $old->{service_id} : (find_service(clean_id($body->{service})) || $services[0])->{id};
            return 'That slide is in another service.' if $next->{service_id} != $home && !($old && defined $old->{then_id} && $old->{then_id} == $next->{id});
        }
        ($f{count_over}, $f{then_id}) = ($zero eq 'over' ? 1 : 0, $next ? 0 + $next->{id} : undef);
    }
    $f{duration_seconds} = clean_id($f{duration_seconds}) // 0 if exists $f{duration_seconds};
    return 'The most is 24 hours.' if ($f{duration_seconds} // 0) > 86400;
    $f{show_title} = clean_text($f{title}) ne '' ? 1 : 0 if exists $f{title};
    my $token = defined $body->{once} && !ref $body->{once} && $body->{once} =~ /\A[0-9a-z]{6,40}\z/ ? $body->{once} : '';
    if (!$old) {
        return undef if $token ne '' && grep { $_ eq $token } @saved_from_phone;
        my $type = in_list($body->{type}, qw(countdown countup altar-call text)) ? $body->{type} : 'countdown';
        my $service = find_service(clean_id($body->{service})) || $services[0];
        %f = (show_current_time => ($type eq 'text' ? 0 : 1), %f, type => $type, position => 'middle-center', size => 'large', service_id => $service->{id},
              title => $f{title} // '', show_title => $f{show_title} || 0,
              colour => { countup => 'red', 'altar-call' => 'yellow' }->{$type} || 'white');   # as in Create on the dashboard
        my ($status, undef, $reply) = route('POST', '/api/timers', $JSON->encode(\%f), 1);
        return $JSON->decode($reply)->{error} || 'That could not be saved.' if $status >= 400;
        push @saved_from_phone, $token if $token ne '';
        shift @saved_from_phone while @saved_from_phone > 100;
        my $made = $JSON->decode($reply);
        add_step($phone, what => 'add', id => $made->{id}, as => $JSON->encode(out(find_timer($made->{id}))), text => "Adding \"$made->{name}\"");
        logit('INFO', "$click_from: added \"$f{name}\"") if $LOGGING;
        return undef;
    }
    delete $f{duration_seconds} if $old->{type} eq 'countup' || is_static($old);
    delete $f{text} unless $old->{type} eq 'text';
    return 'There is nothing to change.' unless %f;
    my $was = $old->{duration_seconds};
    my %before = map { $_ => $old->{$_} } keys %f;
    my $ran = run_of($old->{id});
    my ($status, undef, $reply) = route('PUT', "/api/timers/$old->{id}", $JSON->encode(\%f), 1);
    return $JSON->decode($reply)->{error} || 'That could not be saved.' if $status >= 400;
    logit('INFO', "$click_from: changed \"$old->{name}\"") if $LOGGING;
    # "keep": the time that has passed stays. It has to fit in the new length, unless it counts up in red after 0:00.
    my $keep = $body->{keep} && ($old->{count_over} || $ran->{e} < $old->{duration_seconds});
    my $moved = !$keep && $old->{duration_seconds} != $was && ($ran->{r} || $ran->{e} != 0);
    add_step($phone, what => 'edit', id => $old->{id}, old => \%before, set => { map { $_ => $old->{$_} } keys %f }, was => ($moved ? $ran : undef), now => { r => $ran->{r} },
             text => "Change to \"$old->{name}\"");
    my $s = session_now() or return undef;
    # Otherwise a countdown that is on starts again from its new length
    if (!$keep && $old->{duration_seconds} != $was && $s->{run}{ $old->{id} }) {
        my $r = $s->{run}{ $old->{id} };
        $r->{e} = 0;
        delete $s->{run}{ $old->{id} } unless $r->{r} || $r->{p};
    }
    put_live($s, $live{timer} ? find_timer($live{timer}{id}) : undef);
    return undef;
}

# Moves a timer to another time. "by": seconds to add to what it shows, or to take off. "to": the time it has to show.
# The length of the slide stays the same, so Restart goes back to it, also when there is more time now than its length.
sub move_time {
    my ($t, $r, $body) = @_;
    my $down = $t->{type} ne 'countup';
    my $length = $t->{duration_seconds};
    my ($by, $to) = map { defined $_ && !ref $_ && /\A-?\d{1,6}\z/ ? 0 + $_ : undef } @$body{qw(by to)};
    return 'Type a time, like 2:30.' unless defined $by || (defined $to && $to >= ($down ? 1 : 0));
    # At 0:00 a countdown stands still, so time is added from there. One that counts up in red goes back by what is added.
    my $e = $down && !$t->{count_over} && $r->{e} > $length ? $length : $r->{e};
    my $new = defined $to ? ($down ? $length - $to : $to) : $down ? $e - $by : $e + $by;
    return 'There is less time left than that.' if $down && defined $by && $by < 0 && $new >= $length;
    $new = 0 if !$down && $new < 0;
    return 'The most is 24 hours.' if ($down ? $length - $new : $new) > 86400;
    $r->{e} = $new;
    $r->{p} = $r->{r} || $new == 0 || ($down && $new >= $length) ? 0 : 1;
    return undef;
}

# Will showing this slide also start its timer? The phone draws its mark from this too. The same as clickStarts in index.html.
sub tap_starts {
    my ($t, $r) = @_;
    return 0 if !$t->{click_start} || $r->{r} || is_static($t) || host_of($t);
    return $t->{type} ne 'countup' || (!$r->{p} && ($r->{e} || 0) == 0) ? 1 : 0;
}

sub remote_do {
    my ($action, $id, $body) = @_;
    my $t = $id =~ /\A\d{1,9}\z/ ? find_timer($id) : undef;
    return 'That slide is not on the Mac any more.' unless $t;
    my $s = session_now() || { order => [], open => [], selected => undef, cleared => 0, off => 0, run => {} };
    my $r = $s->{run}{ $t->{id} } || { e => 0, r => 0, p => 0, c => undef };
    my $clock = strftime('%I:%M %p', localtime());
    $clock =~ s/\A0//;
    my $start = sub {
        return if $r->{r};
        $r->{e} = 0 if !$r->{p} && $t->{type} ne 'countup' && $r->{e} >= $t->{duration_seconds};
        $r->{c} = $clock if !$r->{p} || !$r->{c};
        ($r->{r}, $r->{p}) = (1, 0);
        $s->{selected} = 0 + $t->{id} if host_of($t);
    };

    if ($action eq 'show') {
        $s->{selected} = 0 + $t->{id};
        $s->{cleared} = 0;
        if (tap_starts($t, $r)) {
            $r->{e} = 0 unless $r->{p};   # a paused one goes on, anything else starts from the beginning
            $start->();
        }
    }
    elsif (is_static($t)) { return 'This slide has no timer.'; }
    elsif ($action eq 'start') { $s->{cleared} = 0; $start->(); }
    elsif ($action eq 'pause') { ($r->{r}, $r->{p}) = (0, 1) if $r->{r}; }
    elsif ($action eq 'time') { my $problem = move_time($t, $r, $body); return $problem if defined $problem; }
    elsif ($action eq 'restart') {
        # On the big screen a running timer keeps running. One that is not showing goes back to its start and waits.
        my $showing = 0;
        for (my $n = \%live; $n && $n->{timer}; $n = $n->{inset}) { $showing = 1 if $n->{timer}{id} == $t->{id}; }
        $r->{r} = 0 unless $showing;
        ($r->{e}, $r->{p}, $r->{c}) = (0, 0, $r->{r} ? $clock : undef);
    }
    else { return 'Unknown button'; }

    if ($r->{r} || $r->{p} || $r->{e} != 0) { $s->{run}{ $t->{id} } = $r; } else { delete $s->{run}{ $t->{id} }; }
    # What is on the big screen stays there, unless nothing was
    my $top = defined $s->{selected} ? find_timer($s->{selected}) : undef;
    $top = $live{timer} ? find_timer($live{timer}{id}) : undef unless $top || $s->{cleared};
    $top = $t if !$top && $action eq 'start';
    $s->{selected} = 0 + $top->{id} if $top;
    put_live($s, $top);
    return undef;
}

# Puts a timer on the big screen, with the times in $s. Dashboards, phones and the other Mac follow.
sub put_live {
    my ($s, $top) = @_;
    my $show = live_of($s, $top);
    log_clicks($s, $show, $click_from);
    go_on($s, $show);
    @session{qw(ver state changed_at)} = (new_version(), $s, mono());
}

# What the big screen shows when this timer is on it
sub live_of {
    my ($s, $top) = @_;
    for (1 .. 20) { my $h = $top && host_of($top) or last; $top = $h; }
    my $node = sub {
        my ($x, $depth) = @_;
        return undef if !$x || $depth > 7;
        my $run = $s->{run}{ $x->{id} } || {};
        return { timer => out($x), elapsed => $run->{e} || 0, isRunning => $run->{r}, inset => __SUB__->(small_of($x), $depth + 1) };
    };
    return { %{ $node->($top, 0) || {} }, off => $s->{off} };
}

# The slide that a countdown goes to at 0:00, or undef
sub then_of {
    my ($t) = @_;
    return undef if !defined $t->{then_id} || $t->{type} !~ /\A(?:countdown|altar-call)\z/;
    my $next = find_timer($t->{then_id}) or return undef;
    return $next->{id} == $t->{id} || host_of($next) ? undef : $next;
}

sub check_then {
    my ($value, $id) = @_;
    return (undef, undef) if !defined $value;
    my $next = !ref $value && $value =~ /\A\d{1,9}\z/ ? find_timer($value) : undef;
    return (undef, 'The slide to go to was not found') unless $next;
    return (undef, 'A timer cannot go to itself') if defined $id && $next->{id} == $id;
    return (0 + $next->{id}, undef);
}

# Called all the time. When the countdown on the big screen reaches 0:00 and has a slide to go to, that slide is shown
# and starts from its beginning, and the one that ended is ready for the next time. A countdown that is not on the
# big screen never changes it: it stops at 0:00. Returns the seconds until this has to look again.
sub move_on {
    my $wait = 1;
    return $wait if !defined $session{ver};
    my $s;
    for my $t (@timers) {
        next unless defined $t->{then_id} && ($session{state}{run}{ $t->{id} } || {})->{r};
        my $next = then_of($t) or next;
        $s ||= session_now();
        my $r = $s->{run}{ $t->{id} };
        my $left = $t->{duration_seconds} - $r->{e};
        if ($left > 0) { $wait = $left if $left < $wait; next; }
        my $on_screen = $live{timer} ? find_timer($live{timer}{id}) : undef;
        if ($on_screen && $on_screen->{id} == $t->{id}) {
            delete $s->{run}{ $t->{id} };
            delete $s->{run}{ $next->{id} };
            my $clock = strftime('%I:%M %p', localtime());
            $clock =~ s/\A0//;
            # It began when the last one ended, which is a moment ago
            $s->{run}{ $next->{id} } = { e => ($left > -1 ? 0 - $left : 0), r => 1, p => 0, c => $clock } unless is_static($next);
            $s->{selected} = 0 + $next->{id};
            $s->{cleared} = 0;
            $on_screen = $next;
        } else {
            $s->{run}{ $t->{id} } = { %$r, e => 0 + $t->{duration_seconds}, r => 0, p => 0 };
        }
        put_live($s, $on_screen);
        return 0.05;
    }
    return $wait;
}

# Everything the phone shows: the slides in the dashboard's order, and what is running
sub remote_state {
    my ($phone) = @_;
    my $step = last_step($phone);
    my $s = session_now() || { order => [], run => {} };
    my @list = grep { !host_of($_) } ordered_timers();
    my @slides;
    for my $service (@services) {   # each service has its own groups. A group stands where its first slide is, like on the dashboard
        my (@blocks, %in);
        for my $t (grep { $_->{service_id} == $service->{id} } @list) {
            my $g = $t->{group_name} || '';
            if ($g ne '' && $in{$g}) { push @{ $in{$g} }, $t; next; }
            push @blocks, [$t];
            $in{$g} = $blocks[-1] if $g ne '';
        }
        push @slides, map { @$_ } @blocks;
    }
    my $link = link_status();
    my %only = map { $_ => 1 } $link->{live} && $link->{other_live} ? @{ $link->{only_here} } : ();   # not on the other Mac: the phone asks first
    my $brief = sub {
        my ($t, $depth) = @_;
        my $small = $depth < 8 ? small_of($t) : undef;
        my $run = $s->{run}{ $t->{id} } || {};
        my $then = then_of($t);
        return { (map { $_ => $t->{$_} } qw(id name type colour text)), title => ($t->{show_title} ? $t->{title} : ''), then => ($then ? $then->{name} : ''), then_highlight => ($then ? $then->{highlight} || '' : ''), length => 0 + ($t->{duration_seconds} || 0), over => ($t->{count_over} ? 1 : 0), click => ($t->{click_start} ? 1 : 0), clock => ($t->{show_current_time} ? 1 : 0), starts => tap_starts($t, $run), zero => ($then ? "$then->{id}" : $t->{count_over} ? 'over' : ''), group => $t->{group_name} || '', service => 0 + $t->{service_id}, highlight => $t->{highlight} || '',
                 only => ($only{ $t->{id} } ? 1 : 0),
                 e => 0 + ($run->{e} || 0), r => ($run->{r} ? 1 : 0), p => ($run->{p} ? 1 : 0), small => ($small ? __SUB__->($small, $depth + 1) : undef) };
    };
    return json_reply(200, { mac => local_hostname(), other => $link->{name}, sync => sync_state($link), push => $link->{push}, standby => (standby() ? JSON::PP::true : JSON::PP::false), off => ($live{off} ? JSON::PP::true : JSON::PP::false), closed => ($closed ? JSON::PP::true : JSON::PP::false), host => $phone_host, at => $reached,
        shown => ($live{timer} ? $live{timer}{id} : undef), undo => ($step ? { n => 0 + $step->{n}, text => $step->{text} } : undef), services => out_services(), slides => [ map { $brief->($_, 0) } @slides ] });
}

# ---------------------------------------------------------------- routing

sub serve_static {
    my ($path, $local) = @_;
    my $rel = $path eq '/' ? 'index.html' : $path;
    $rel =~ s/%([0-9a-fA-F]{2})/chr(hex($1))/eg;
    $rel =~ s{^/+}{};
    # output.html needs these scripts, also on another computer
    return forbid() if !$local && !($rel =~ m{\A(?:output\.html|remote\.html|js/store\.js|js/message\.js|js/fade\.js|js/steady\.js|js/errors\.js|phone-icon\.png)\z} || $rel =~ m{^fonts/});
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
        if ($path eq '/api/backups') { return $local ? list_backups() : forbid(); }
        if ($path eq '/api/stats') {
            return forbid() unless $local;
            return json_reply(200, stats());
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

    # A phone proves itself with its own key, so these are open to the network
    return remote_request($1, $rawbody) if $method eq 'POST' && $path =~ m{\A/api/remote/(pair|state|do|save|sync)\z};

    return forbid() unless $local;

    if ($method eq 'POST') {
        my $body = parse_body($rawbody) or return err(400, 'Invalid JSON');

        if ($path eq '/api/live') {
            if (exists $body->{session}) {
                # From a dashboard. If something newer is here already, the dashboard gets that instead.
                my $clean = clean_session($body->{session}) or return err(400, 'Invalid session');
                my $have = $session{ver};
                return session_reply($body) if defined $have && ($body->{session_key} || '') !~ m{\A\Q$have\E/};
                if ($body->{changed} || !defined $have) {
                    log_clicks($clean, $body, $body->{changed} ? 'Mac' : 'Mac opened') if $body->{changed};
                    go_on($clean, $body);
                    # A dashboard that has just opened did not click anything, so it must not win over the other Mac
                    @session{qw(ver state changed_at)} = (new_version(), $clean, $body->{changed} ? mono() : undef);
                }
                return json_reply(200, { session_key => session_key(), taken => JSON::PP::true });
            }
            set_live($body);
            return json_reply(200, { success => JSON::PP::true });
        }
        return session_reply($body) if $path eq '/api/session';
        if ($path eq '/api/log') {   # an error in the dashboard or the output page (js/errors.js)
            my $text = clean_text($body->{text});
            my $from = in_list($body->{from}, qw(dashboard output)) ? $body->{from} : 'page';
            logit(in_list($body->{level}, qw(INFO WARN ERROR)) ? $body->{level} : 'ERROR', $text, $from) if $text ne '';
            return json_reply(200, { ok => JSON::PP::true });
        }
        if ($path eq '/api/fade') {
            my $seconds = clean_seconds($body->{seconds});
            return err(400, 'Choose 0 to 5 seconds.') unless defined $seconds;
            set_fade($seconds, new_version()) or return err(500, 'That could not be saved. Try again.');
            return json_reply(200, { fade => $fade{seconds} });
        }
        return link_action($1, $body) if $path =~ m{^/api/link/([a-z]+)$};
        return remote_admin($1, $body) if $path =~ m{\A/api/remote/(phones|code|remove)\z};
        if ($path eq '/api/output/status') {   # from the output window, twice a second
            ($output_status, $output_seen) = ($body, mono());
            $cover //= $body->{cover} ? 1 : 0;   # only the server was started again: the output window knows
            $closed //= $body->{closed} ? 1 : 0;
            my $use = output_now();
            return json_reply(200, { %$use, closed => ($closed ? JSON::PP::true : JSON::PP::false), cover => ($cover ? JSON::PP::true : JSON::PP::false), identify => 0 + $identify,
                                     test => ($test_ends > $output_seen ? JSON::PP::true : JSON::PP::false) });
        }
        if ($path eq '/api/output/try') {
            my $clean = clean_output($body->{screen}, $body->{modes}) or return err(400, 'Invalid output settings');
            ($trial, $trial_ends) = ($clean, mono() + $TRIAL_SECONDS);
            $closed = 0;   # it has to be seen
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
        if ($path eq '/api/output/cover') { $cover = $body->{on} ? 1 : 0; return output_reply(); }
        if ($path eq '/api/output/screen') { $closed = $body->{closed} ? 1 : 0; logit('INFO', $closed ? 'Mac: big screen closed' : 'Mac: big screen opened') if $LOGGING; return output_reply(); }
        if ($path eq '/api/output/undo')     { $trial = undef; return output_reply(); }
        if ($path eq '/api/output/identify') { $identify++; return output_reply(); }
        if ($path eq '/api/output/test') {
            $test_ends = $body->{on} ? mono() + $TEST_SECONDS : 0;
            $closed = 0 if $body->{on};
            return output_reply();
        }
        return service_action($body) if $path eq '/api/services';
        if ($path eq '/api/backups') {   # what is in one of them; "undo" below puts it back
            my $file = defined $body->{id} && !ref $body->{id} ? backup_files()->{ $body->{id} } : undef;
            my $d = $file && read_backup($file) or return err(404, 'That copy is not there any more.');
            my $tabs = clean_services($d->{services}) || out_services();
            my $first = $tabs->[0]{id};
            my %tab = map { $_->{id} => 1 } @$tabs;
            my @list = grep { $_ } map { norm($_) } @{ $d->{timers} };
            for (@list) { $_->{service_id} = $first unless defined $_->{service_id} && $tab{ $_->{service_id} }; }
            return json_reply(200, { services => $tabs, order => (ref($d->{order}) eq 'ARRAY' ? $d->{order} : []), timers => [ map { out($_) } @list ] });
        }
        if ($path eq '/api/timers/import') {
            my ($problem, $service) = import_timers($body->{timers}, $body->{replace}, $body->{services}, $body->{service_id}, $body->{into});
            return err(400, $problem) if defined $problem;
            return json_reply(200, { service_id => $service, services => out_services(), timers => [ map { out($_) } @timers ] });
        }
        return slide_action($1, $body) if $path =~ m{\A/api/timers/(paste|move|delete|restore|undo)\z};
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
        my ($then, $then_err) = check_then($body->{then_id}, undef);
        return err(400, $then_err) if defined $then_err;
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
        my $t = { id => $next_id++, uid => new_uid(), name => $name, title => $title, duration_seconds => $duration, type => $type,
                  position => $position, size => $size, colour => $colour, show_title => $show_title,
                  show_current_time => $show_time, count_over => ($body->{count_over} ? 1 : 0), text => $text,
                  click_start => (defined $body->{click_start} ? ($body->{click_start} ? 1 : 0) : click_default($type)), inset_id => $inset, then_id => $then,
                  inset_position => $inset_pos, inset_size => $inset_size,
                  highlight => $highlight, group_name => $group, service_id => clean_id($body->{service_id}),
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
        if (exists $body->{click_start}) { $set{click_start} = $body->{click_start} ? 1 : 0; }
        elsif (exists $set{type} && $set{type} ne $t->{type}) { $set{click_start} = click_default($set{type}); }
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
        if (exists $body->{then_id}) {
            my ($then, $then_err) = check_then($body->{then_id}, $t->{id});
            return err(400, $then_err) if defined $then_err;
            $set{then_id} = $then;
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
        if (exists $body->{service_id}) {
            my $service = find_service(clean_id($body->{service_id})) or return err(400, 'That service was not found');
            $set{service_id} = $service->{id};
        }
        if (exists $body->{hot_key}) {
            my $key = clean_key($body->{hot_key});
            return err(400, 'Use a letter, a number or F1 to F12') if $key eq '' && ($body->{hot_key} // '') ne '';
            my $other = has_key($key, $set{service_id} // $t->{service_id}, $t);
            return err(400, "$key is already used by \"$other->{name}\"") if $other;
            $set{hot_key} = $key;
        }
        elsif (exists $set{service_id} && has_key($t->{hot_key} // '', $set{service_id}, $t)) { $set{hot_key} = ''; }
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
        $_->{then_id} = undef for grep { defined $_->{then_id} && $_->{then_id} == $id } @timers;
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
    my ($fh, $status, $ctype, $body, $origin) = @_;
    my $head = "HTTP/1.1 $status " . ($REASON{$status} || 'OK') . "\r\n"
             . "Content-Type: $ctype\r\nContent-Length: " . length($body) . "\r\n"
             . (length($origin // '') ? "Access-Control-Allow-Origin: $origin\r\n" : '')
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

# The phone page that was opened with the name of this Mac may also ask at its number, and the other way round. It still needs its key.
sub phone_page {
    my ($lines) = @_;
    for my $l (@$lines) { return $1 if $l =~ m{\Aorigin:\s*(http://(?:\d{1,3}(?:\.\d{1,3}){3}|propre-[0-9a-f]{4}\.local):$PORT)\s*\z}i; }
    return '';
}

# A website that is open in a browser on this Mac also sends from this Mac. It must not be able to change anything, so it only
# gets what another computer gets. A browser always says which page asks (Origin) and which name it asked for (Host).
sub own_page {
    my ($lines) = @_;
    my %h;
    for my $l (@$lines) { $h{lc $1} = lc $2 if $l =~ /^(host|origin):\s*(.*?)\s*\z/i; }
    return 1 unless defined $h{host} || defined $h{origin};   # not a browser
    my $host = defined $h{host} ? $h{host} : '';
    # A web address that was pointed at this Mac has dots and an ending, such as example.com
    return 0 unless $host =~ /\A(?:[a-z0-9-]+(?:\.local)?|\d{1,3}(?:\.\d{1,3}){3}|\[[0-9a-f:.]+\])(?::\d+)?\z/;
    return !defined $h{origin} || $h{origin} eq "http://$host" ? 1 : 0;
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
    my $local = is_local_client($fh) && own_page(\@lines);
    my $from_ip = $fh->peerhost || '?';
    my $was = '';   # the name before it is changed or deleted
    if ($method ne 'GET' && $path =~ m{^/api/timers/(\d{1,9})\z}) { my $t = find_timer($1); $was = $t->{name} if $t; }
    elsif ($path eq '/api/services' && $body =~ /"id":(\d{1,9})/) { my $t = find_service($1); $was = $t->{name} if $t; }
    my $start = mono();
    local $reached = $fh->sockhost || '';
    my @res = eval { route($method, $path, $body, $local) };
    my $failed = $@;
    if ($failed || !@res) {
        logit('ERROR', "Error handling $method $path: $failed");
        @res = (500, 'application/json', '{"error":"Server error"}');
    }
    my $ms = 1000 * (mono() - $start);
    respond($fh, @res, $path =~ m{\A/api/remote/(?:state|do|save|sync)\z} ? phone_page(\@lines) : '');
    $_->{n}++ for \%count, \%total;
    $count{ms} += $ms;
    @count{qw(slowest slow_what)} = ($ms, "$method $path") if $ms > $count{slowest};
    $total{slowest} = $ms if $ms > $total{slowest};
    if ($ms > 100) { $total{slow}++; logit('WARN', sprintf 'Slow answer: %s %s took %.0f ms', $method, $path, $ms); }
    if ($res[0] >= 400) { $_->{bad}++ for \%count, \%total; }
    return if $failed || !$LOGGING;
    if ($method eq 'GET') { logit('WARN', "Refused ($res[0]): GET " . substr($path, 0, 100) . ($local ? '' : ' for ' . $from_ip)) if $res[0] >= 400 && $path !~ /favicon|apple-touch/; return; }
    return if $res[0] < 400 && $path =~ m{\A/api/(?:live|session|log|output/(?:status|identify)|link/exchange|remote/(?:state|do|save|phones))\z};
    log_request($method, $path, $body, $was, $res[0], $res[2]);
}

sub run {
    $SIG{PIPE} = 'IGNORE';
    $| = 1;
    load_link();
    load_remote();
    load_fade();
    load_timers();
    carry_on();
    load_output() if -f $OUTPUT_DATA;
    keep_day() if @timers && !glob_days(backup_folder());   # the first time, so there is something to go back to
    $listen = IO::Socket::INET->new(LocalAddr => $HOST, LocalPort => $PORT, Proto => 'tcp',
                                    Listen => 128, ReuseAddr => 1)
        or die "Cannot listen on port $PORT: $!\n";
    $sel = IO::Select->new($listen);
    if ($LOGGING) { logit('INFO', "Timer server started on port $PORT with " . @timers . ' slides in ' . @services . ' tab(s)'); }
    else { print "ProPre2.0 Timer Server running on http://localhost:$PORT\n"; }
    print 'Second screens can open http://' . local_hostname() . ":$PORT/output.html\n" if $HOST ne '127.0.0.1' && !$LOGGING;

    while (1) {
        watch();
        write_timers() if $unsaved && mono() - $unsaved > 5;
        keep_state();
        # Started by ProPre2.0.app: stop if the app is gone, even if it crashed
        exit 0 if $ENV{PROPRE_PARENT} && getppid() != $ENV{PROPRE_PARENT};
        for my $fh ($sel->can_read(move_on())) {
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
