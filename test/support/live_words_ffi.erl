-module(live_words_ffi).
-export([most/1]).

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
    %% Every trace message of the process is in the mailbox once this one is.
    Delivered = trace:delivered(Session, Pid),
    receive {trace_delivered, Pid, Delivered} -> ok end,
    trace:session_destroy(Session),
    Most = most_live(Pid, 0),
    case Reason of
        normal -> receive {Ref, Result} -> {Result, Most} end;
        _ -> erlang:error({body_crashed, Reason})
    end.

most_live(Pid, Most) ->
    receive
        {trace, Pid, End, Sizes} when End =:= gc_major_end; End =:= gc_minor_end ->
            {heap_size, Young} = lists:keyfind(heap_size, 1, Sizes),
            {old_heap_size, Old} = lists:keyfind(old_heap_size, 1, Sizes),
            most_live(Pid, max(Most, Young + Old));
        {trace, Pid, _Start, _Sizes} ->
            most_live(Pid, Most)
    after 0 ->
        Most
    end.
