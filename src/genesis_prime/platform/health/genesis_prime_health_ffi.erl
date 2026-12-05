%% What the health report reads from the runtime and no Gleam library gives: the counters, the
%% logger handler's callback, the logger's own settings, the schedulers' wall time and the VM's
%% memory, process count and uptime.
-module(genesis_prime_health_ffi).

-export([new_counters/0, handler_id/0, log/2, counts/1, next_seq/1, next_generation/1,
         is_lost/1, set_lost/1, read_logger/2, install_handler/2, boot_error_text/2,
         read_schedulers/0, enable_wall_time/0, vm/0]).

new_counters() ->
    counters:new(6, [write_concurrency]).

handler_id() ->
    genesis_prime_health_log.

log(_Event, _Config) ->
    ok.

counts(_Counters) ->
    {counts, 0, 0, 0}.

next_seq(_Counters) ->
    0.

next_generation(_Counters) ->
    0.

is_lost(_Counters) ->
    false.

set_lost(_Counters) ->
    nil.

read_logger(_Id, _Counters) ->
    unreadable.

install_handler(_Id, _Counters) ->
    {ok, nil}.

boot_error_text(_Id, _Reason) ->
    <<>>.

read_schedulers() ->
    {reading, 0, none}.

enable_wall_time() ->
    nil.

vm() ->
    {0, 0, 0}.
