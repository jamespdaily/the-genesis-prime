%% What `load_moves -- 200 meter` needs of the runtime and no Gleam library exposes
%% (load/load_work): the calls and the running time of chosen functions of the map's
%% module in the processes of the maps, and the reductions of the maps, units, creatures
%% and connection shells, read every EVERY_MS by a process of its own in the server's node.
%%
%% The functions are counted with `erlang:trace_pattern(Mfa, true, [call_time])` and the
%% maps' processes carry the call trace flag with a sink as their tracer. A call_time
%% pattern counts the calls and the time each function was running in them (not the time
%% the process was scheduled out, and not the time of a traced function it called), and
%% sends the tracer no message: the sink counts any message it is sent, and the run prints
%% the count, which is 0 when the pattern works as this reads it. A function that has
%% no counter after its pattern was set is an error, never zeros.
%%
%% Only a run given the word `meter` calls `start`: a run without it sets no pattern.
%% Patterns are the VM's, so `stop` turns each one off, and two meters in one node would
%% share them.
-module(load_work_ffi).
-export([start/2, stop/1, counting/1]).

-define(EVERY_MS, 500).
-define(ANSWER_MS, 30000).

%% What the meter holds between readings: the sink that is the maps' tracer, the pids it
%% traced, those of them found gone, and the readings so far, newest first.
-record(held, {mfas, find, sink, started_ms, traced = #{}, gone = #{}, readings = []}).

%% Sets the pattern of each target, starts the sink and the meter's process, and gives the
%% meter once its first reading is taken: the maps `Find` gives are then traced.
start(Targets, Find) ->
    Mfas = [mfa(Target) || Target <- Targets],
    lists:foreach(fun set_pattern/1, Mfas),
    Caller = self(),
    Sink = spawn(fun() -> sink(0) end),
    Started = erlang:monotonic_time(millisecond),
    Meter = spawn(fun() ->
        Held = read(#held{mfas = Mfas, find = Find, sink = Sink, started_ms = Started}),
        Caller ! {ready, self()},
        loop(Held)
    end),
    receive {ready, Meter} -> Meter
    after ?ANSWER_MS -> error(the_meter_did_not_start)
    end.

%% Takes the last reading, turns the patterns and the trace flags off and gives the
%% load_work.Metered: the readings oldest first, the trace messages the sink was sent and
%% the traced processes found gone. A meter that does not answer within thirty seconds (the
%% machine is saturated by the run it measures) is an error, never zeros.
stop(Meter) ->
    Meter ! {stop, self()},
    receive {metered, Meter, Result} -> Result
    after ?ANSWER_MS -> error(the_meter_did_not_answer)
    end.

%% Whether a pattern of call_time is set on the function now.
counting(Target) ->
    case erlang:trace_info(mfa(Target), call_time) of
        {call_time, false} -> false;
        {call_time, _Counted} -> true;
        _Other -> false
    end.

mfa({target, Module, Function, Arity}) ->
    {binary_to_atom(Module), binary_to_atom(Function), Arity}.

%% The pattern of one function, which must match exactly the one function.
set_pattern({Module, _Function, _Arity} = Mfa) ->
    {module, Module} = code:ensure_loaded(Module),
    case erlang:trace_pattern(Mfa, true, [call_time]) of
        1 -> ok;
        Matched -> error({a_pattern_must_match_one_function, Mfa, Matched})
    end.

loop(Held) ->
    receive
        {stop, From} ->
            Last = read(Held),
            From ! {metered, self(), finished(Last)}
    after ?EVERY_MS ->
        loop(read(Held))
    end.

finished(#held{mfas = Mfas, sink = Sink, traced = Traced, gone = Gone, readings = Readings}) ->
    maps:foreach(fun(Pid, _) -> untrace(Pid) end, Traced),
    lists:foreach(fun(Mfa) -> erlang:trace_pattern(Mfa, false, [call_time]) end, Mfas),
    Sink ! {count, self()},
    Messages = receive {counted_messages, Count} -> Count
               after ?ANSWER_MS -> error(the_sink_did_not_answer)
               end,
    {metered, lists:reverse(Readings), Messages, maps:size(Gone)}.

untrace(Pid) ->
    try erlang:trace(Pid, false, [call]) of
        _ -> ok
    catch
        error:badarg -> ok
    end.

%% The tracer of the maps: counts what it is sent, which should be nothing.
sink(Count) ->
    receive
        {count, From} -> From ! {counted_messages, Count};
        _Message -> sink(Count + 1)
    end.

%% One reading: the maps `Find` gives now are traced if they were not, then the counters of
%% each function, the reductions of each class and the sends of each shell are read.
read(#held{find = Find, started_ms = Started, readings = Readings} = Held) ->
    {pids, Maps, Units, Creatures, Shells} = Find(),
    Traced = trace_new(Held, Maps),
    Seen = Held#held{traced = Traced},
    Gone = found_gone(Seen),
    Now = Seen#held{gone = Gone},
    Reading = {reading,
               erlang:monotonic_time(millisecond) - Started,
               [counted(Mfa, Traced) || Mfa <- Held#held.mfas],
               reductions(Maps), reductions(Units), reductions(Creatures), reductions(Shells),
               sends(Shells)},
    Now#held{readings = [Reading | Readings]}.

%% The pids traced so far with the maps not yet traced, each traced once.
trace_new(#held{sink = Sink, traced = Traced}, Maps) ->
    lists:foldl(
        fun(Pid, Kept) ->
            case maps:is_key(Pid, Kept) of
                true -> Kept;
                false ->
                    try erlang:trace(Pid, true, [call, {tracer, Sink}]) of
                        1 -> Kept#{Pid => true}
                    catch
                        error:badarg -> Kept
                    end
            end
        end,
        Traced,
        Maps).

%% The traced pids no longer alive, each counted once.
found_gone(#held{traced = Traced, gone = Gone}) ->
    maps:fold(
        fun(Pid, _, Kept) ->
            case erlang:is_process_alive(Pid) of
                true -> Kept;
                false -> Kept#{Pid => true}
            end
        end,
        Gone,
        Traced).

%% The calls and the time in microseconds of a function in the processes traced, summed.
counted({_Module, Function, Arity} = Mfa, Traced) ->
    case erlang:trace_info(Mfa, call_time) of
        {call_time, false} -> error({no_counter_after_the_pattern_was_set, Mfa});
        {call_time, Entries} ->
            Mine = [Entry || {Pid, _, _, _} = Entry <- Entries, maps:is_key(Pid, Traced)],
            {counted, atom_to_binary(Function), Arity,
             lists:sum([Calls || {_, Calls, _, _} <- Mine]),
             lists:sum([Seconds * 1000000 + Micro || {_, _, Seconds, Micro} <- Mine])};
        Other -> error({no_counter_after_the_pattern_was_set, Mfa, Other})
    end.

%% The reductions of each process, by the text of its pid: a process gone is left out.
reductions(Pids) ->
    maps:from_list([{name(Pid), Count}
                    || Pid <- Pids, {reductions, Count} <- [erlang:process_info(Pid, reductions)]]).

%% The packets each shell has sent on its sockets, by the text of its pid.
sends(Shells) ->
    maps:from_list([{name(Pid), sent(Pid)} || Pid <- Shells]).

sent(Pid) ->
    case erlang:process_info(Pid, links) of
        {links, Links} ->
            lists:sum([Count || Port <- Links, is_port(Port), Count <- [sent_on(Port)]]);
        undefined -> 0
    end.

sent_on(Port) ->
    case inet:getstat(Port, [send_cnt]) of
        {ok, [{send_cnt, Count}]} -> Count;
        _Other -> 0
    end.

name(Pid) ->
    list_to_binary(pid_to_list(Pid)).
