%% What the soak server reads from its node and no Gleam library gives: the memory line.
-module(soak_server_ffi).
-export([sample/0]).

%% One memory line: seconds since the epoch, erlang:memory's parts in MiB, and the counts of
%% processes, ports, ETS tables and atoms. `total` and `processes` are what the soak alarm reads.
sample() ->
    Memory = erlang:memory(),
    Mib = fun(Key) -> proplists:get_value(Key, Memory) div 1048576 end,
    unicode:characters_to_binary(io_lib:format(
        "mem t=~b total=~b processes=~b ets=~b binary=~b atom=~b code=~b procs=~b ports=~b ets_tables=~b atoms=~b",
        [erlang:system_time(second), Mib(total), Mib(processes), Mib(ets), Mib(binary),
         Mib(atom), Mib(code), erlang:system_info(process_count),
         erlang:system_info(port_count), length(ets:all()),
         erlang:system_info(atom_count)])).
