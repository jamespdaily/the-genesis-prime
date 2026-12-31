-module(reductions_ffi).
-export([spent/1]).

%% Runs Work in a new process: {Result, the reductions Work took}. The process collects first,
%% which copies what Work holds into a heap with room, so that copy is not in the count.
spent(Work) ->
    Parent = self(),
    Ref = make_ref(),
    {_, Monitor} = spawn_monitor(fun() ->
        erlang:garbage_collect(),
        {reductions, Before} = erlang:process_info(self(), reductions),
        Result = Work(),
        {reductions, After} = erlang:process_info(self(), reductions),
        Parent ! {Ref, {Result, After - Before}}
    end),
    receive
        {'DOWN', Monitor, process, _, normal} -> receive {Ref, Spent} -> Spent end;
        {'DOWN', Monitor, process, _, Why} -> erlang:error({work_crashed, Why})
    end.
