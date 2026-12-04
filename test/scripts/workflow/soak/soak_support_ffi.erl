-module(soak_support_ffi).
-export([days_ago_stamp/1]).

%% The time N days before now as `touch -t` writes it (YYYYMMDDhhmm, local time), for a test that
%% ages a folder by whole days. The days a test names are a day or more from the limit they
%% test, so the hours between local time and UTC never move a folder across it.
-spec days_ago_stamp(integer()) -> binary().
days_ago_stamp(Days) ->
    Seconds = erlang:system_time(second) - Days * 86400,
    {{Y, Mo, D}, {H, Mi, _}} = calendar:system_time_to_local_time(Seconds, second),
    iolist_to_binary(io_lib:format("~4..0w~2..0w~2..0w~2..0w~2..0w", [Y, Mo, D, H, Mi])).
