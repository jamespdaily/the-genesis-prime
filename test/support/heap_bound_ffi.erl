-module(heap_bound_ffi).
-export([within/2]).

%% Runs Body in a new process whose heap may not grow past Words (max_heap_size
%% counts the old heap, the new heap and the heap during a collection). Every
%% collection is a full one (fullsweep_after 0), so the heap follows what the body
%% holds and not the garbage a generational collection leaves in its old heap. {ok, Result}
%% if the body ended, {error, nil} if the process was killed for its heap.
within(Words, Body) ->
    Parent = self(),
    Ref = make_ref(),
    {Pid, Monitor} = spawn_opt(
        fun() -> Parent ! {Ref, Body()} end,
        [monitor, {fullsweep_after, 0}, {max_heap_size, #{size => Words, kill => true, error_logger => false}}]),
    receive
        {Ref, Result} ->
            erlang:demonitor(Monitor, [flush]),
            {ok, Result};
        {'DOWN', Monitor, process, Pid, _} ->
            receive {Ref, Result} -> {ok, Result} after 0 -> {error, nil} end
    end.
