%% A one-slot feed of scheduler readings: the test puts the reading the sampler's next tick will
%% take, and the sampler's `sample` closure takes it. A process other than the table's owner may
%% write and read it, so the table is public. No clock is named.
-module(reading_feed_ffi).
-export([new/0, put/2, take/1]).

new() -> ets:new(reading_feed, [public, set]).

put(Feed, Reading) ->
    true = ets:insert(Feed, {slot, Reading}),
    nil.

%% Takes the reading out, so a tick that finds none is a mistake of the test and crashes loudly.
take(Feed) ->
    case ets:take(Feed, slot) of
        [{slot, Reading}] -> Reading;
        [] -> error(no_reading_was_put_for_this_tick)
    end.
