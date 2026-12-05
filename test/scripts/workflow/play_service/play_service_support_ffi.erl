-module(play_service_support_ffi).
-export([os_pid/0, epoch_seconds/0]).

%% The operating-system process id of this VM: a process a lock owner record
%% can name that is alive for the whole test.
-spec os_pid() -> integer().
os_pid() ->
    list_to_integer(os:getpid()).

%% The host's clock in whole seconds since 1970: the clock `date +%s` reads.
-spec epoch_seconds() -> integer().
epoch_seconds() ->
    os:system_time(second).
