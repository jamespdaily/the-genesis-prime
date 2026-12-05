%% What the health pair run reads from the server's node and no Gleam library exposes
%% (load/load_health_pair): the CPU time of the whole node, whether the schedulers' wall time is
%% on, and a process that burns CPU for a planted cost.
-module(load_health_pair_ffi).
-export([cpu_ms/0, wall_time_on/0, burn/1]).

%% The node's CPU time since it started, in milliseconds, summed over every thread of the
%% runtime (`erlang:statistics(runtime)`), so it counts the schedulers' own spinning too.
cpu_ms() ->
    {Total, _SinceLastCall} = erlang:statistics(runtime),
    Total.

%% Whether the schedulers' wall time is being counted: the statistic is `undefined` while the
%% flag is off.
wall_time_on() ->
    erlang:statistics(scheduler_wall_time) =/= undefined.

%% Starts one process that spins for `Ms` milliseconds of the monotonic clock, which on a machine
%% with a free core is that much CPU time.
burn(Ms) ->
    Until = erlang:monotonic_time(millisecond) + Ms,
    spawn(fun() -> spin(Until) end),
    nil.

spin(Until) ->
    case erlang:monotonic_time(millisecond) >= Until of
        true -> ok;
        false -> spin(Until)
    end.
