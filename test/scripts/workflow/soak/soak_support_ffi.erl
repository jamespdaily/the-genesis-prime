-module(soak_support_ffi).
-export([hours_ago_stamp/1]).

%% The time N hours before now as `touch -t` writes it (YYYYMMDDhhmm, local time), for a test that
%% ages a folder. The ages a test names are 12 hours or more from the limit they test, so an hour
%% of daylight saving never moves a folder across it.
-spec hours_ago_stamp(integer()) -> binary().
hours_ago_stamp(Hours) ->
    Seconds = erlang:system_time(second) - Hours * 3600,
    {{Y, Mo, D}, {H, Mi, _}} = calendar:system_time_to_local_time(Seconds, second),
    iolist_to_binary(io_lib:format("~4..0w~2..0w~2..0w~2..0w~2..0w", [Y, Mo, D, H, Mi])).
