-module(live_words_ffi).
-export([held/1, most/1]).

%% Runs Body in a new process whose every collection is a full one (fullsweep_after 0) and is
%% traced to the caller, in a trace session of its own. {Result, the most words live after one}.
most(Body) ->
    Parent = self(),
    Ref = make_ref(),
    {Pid, Monitor} = spawn_opt(
        fun() ->
            receive Ref -> ok end,
            Result = Body(),
            %% The last collection, so a body too small for one still has its live words.
            erlang:garbage_collect(),
            Parent ! {Ref, Result}
        end,
        [monitor, {fullsweep_after, 0}]),
    Session = trace:session_create(live_words, Parent, []),
    1 = trace:process(Session, Pid, true, [garbage_collection]),
    Pid ! Ref,
    Reason = receive {'DOWN', Monitor, process, Pid, Why} -> Why end,
    %% The mark comes after every trace message of the process, so the reading ends at it.
    Delivered = trace:delivered(Session, Pid),
    Most = most_live(Pid, Delivered, 0),
    trace:session_destroy(Session),
    case Reason of
        normal -> receive {Ref, Result} -> {Result, Most} end;
        _ -> erlang:error({body_crashed, Reason})
    end.

%% Value, after a collection that finds it live.
held(Value) ->
    erlang:garbage_collect(),
    Value.

most_live(Pid, Delivered, Most) ->
    receive
        {trace, Pid, End, Sizes} when End =:= gc_major_end; End =:= gc_minor_end ->
            {heap_size, Young} = lists:keyfind(heap_size, 1, Sizes),
            {old_heap_size, Old} = lists:keyfind(old_heap_size, 1, Sizes),
            most_live(Pid, Delivered, max(Most, Young + Old));
        {trace, Pid, _Start, _Sizes} ->
            most_live(Pid, Delivered, Most);
        {trace_delivered, Pid, Delivered} ->
            Most
    end.
