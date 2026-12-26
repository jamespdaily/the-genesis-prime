%% What the channels load tool (load/load_channels) needs of the runtime and no Gleam library
%% exposes: the clock in microseconds, the node's CPU time, the words a term holds, the memory
%% of a process and of an ETS table, and a logger handler that counts the lines holding a text.
-module(load_channels_ffi).
-export([monotonic_us/0, cpu_ms/0, words/1, process_bytes/1, table_bytes/1, count_lines/1,
         lines/1, log/2]).

monotonic_us() ->
    erlang:monotonic_time(microsecond).

%% The CPU time of the whole node so far, over every thread.
cpu_ms() ->
    {Total, _SinceLast} = erlang:statistics(runtime),
    Total.

%% The words a copy of the term takes on a heap: what a read of a table copies to its caller.
words(Term) ->
    erts_debug:flat_size(Term).

%% The bytes a process holds, 0 for one that is gone.
process_bytes(Pid) ->
    case erlang:process_info(Pid, memory) of
        {memory, Bytes} -> Bytes;
        undefined -> 0
    end.

table_bytes(Name) ->
    ets:info(Name, memory) * erlang:system_info(wordsize).

%% Starts counting the log lines that hold the text, and gives the counter.
count_lines(Text) ->
    Counter = counters:new(1, [atomics]),
    ok = logger:add_handler(load_channels_lines, ?MODULE,
                            #{config => #{counter => Counter, text => Text}}),
    Counter.

lines(Counter) ->
    counters:get(Counter, 1).

%% The logger handler's callback.
log(#{msg := Message}, #{config := #{counter := Counter, text := Text}}) ->
    Line = unicode:characters_to_binary(io_lib:format("~0tp", [Message])),
    case binary:match(Line, Text) of
        nomatch -> ok;
        _Found -> counters:add(Counter, 1, 1)
    end.
