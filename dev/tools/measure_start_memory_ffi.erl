%% The sampler of `tools/measure_start_memory`: once a second it prints the VM's own memory and
%% the process's footprint as macOS `footprint` gives it (`0` where that tool is absent), and keeps
%% the highest of each, which `summary/0` returns.
-module(measure_start_memory_ffi).
-export([start/0, summary/0]).

start() ->
    Started = erlang:monotonic_time(second),
    Pid = spawn(fun() -> loop(Started, 0, 0, 0) end),
    register(measure_start_memory_sampler, Pid),
    nil.

%% The highest footprint and the highest VM memory seen, each in MiB, and the second the footprint peaked at.
summary() ->
    measure_start_memory_sampler ! {summary, self()},
    receive {summary, Footprint, Total, At} -> {Footprint, Total, At} after 30000 -> {0, 0, 0} end.

loop(Started, Footprint, Total, At) ->
    Second = erlang:monotonic_time(second) - Started,
    Now = footprint(),
    Kinds = erlang:memory(),
    Memory = (kind(processes, Kinds) + kind(system, Kinds)) div 1048576,
    io:format("sample ~bs footprint ~b MiB vm ~b MiB~s~n", [Second, Now, Memory, parts(Kinds)]),
    {Footprint1, At1} = case Now > Footprint of
        true -> {Now, Second};
        false -> {Footprint, At}
    end,
    Total1 = max(Total, Memory),
    receive
        {summary, From} -> From ! {summary, Footprint1, Total1, At1}
    after 1000 -> ok
    end,
    loop(Started, Footprint1, Total1, At1).

%% Where the VM's memory is: the processes, the system (the persistent terms are most of it), the
%% persistent terms' own words, and the largest process's memory.
parts(Kinds) ->
    Mib = fun(Bytes) -> Bytes div 1048576 end,
    Words = maps:get(memory, persistent_term:info()),
    Largest = lists:max([case erlang:process_info(Pid, memory) of
                             {memory, Size} -> Size;
                             undefined -> 0
                         end || Pid <- erlang:processes()]),
    io_lib:format(" processes ~b MiB system ~b MiB persistent ~b MiB largest process ~b MiB",
                  [Mib(kind(processes, Kinds)), Mib(kind(system, Kinds)), Mib(Words), Mib(Largest)]).

kind(Kind, Kinds) -> proplists:get_value(Kind, Kinds).

footprint() ->
    Out = os:cmd("footprint -f bytes -p " ++ os:getpid() ++ " 2>/dev/null"),
    case re:run(Out, "Footprint: ([0-9]+) B", [{capture, [1], list}]) of
        {match, [Bytes]} -> list_to_integer(Bytes) div 1048576;
        nomatch -> 0
    end.
