-module(live_words_ffi).
-export([held/1, most/1]).

%% Runs Body in a new process. Its collections are traced to the caller, in a trace session of
%% its own, only while `held` runs. {Result, the most words live after a collection `held` made}.
most(Body) ->
    Parent = self(),
    Ref = make_ref(),
    Session = trace:session_create(live_words, Parent, []),
    {Pid, Monitor} = spawn_monitor(fun() ->
        put(live_words_session, Session),
        Parent ! {Ref, Body()}
    end),
    Reason = receive {'DOWN', Monitor, process, Pid, Why} -> Why end,
    %% The mark comes after every trace message of the process, so the reading ends at it.
    Delivered = trace:delivered(Session, Pid),
    Most = most_live(Pid, Delivered, 0),
    trace:session_destroy(Session),
    case Reason of
        normal -> receive {Ref, Result} -> {Result, Most} end;
        _ -> erlang:error({body_crashed, Reason})
    end.

%% Value, after a full collection that finds it live.
held(Value) ->
    Session = get(live_words_session),
    1 = trace:process(Session, self(), true, [garbage_collection]),
    erlang:garbage_collect(),
    1 = trace:process(Session, self(), false, [garbage_collection]),
    Value.

most_live(Pid, Delivered, Most) ->
    receive
        {trace, Pid, gc_major_end, Sizes} ->
            {heap_size, Young} = lists:keyfind(heap_size, 1, Sizes),
            {old_heap_size, Old} = lists:keyfind(old_heap_size, 1, Sizes),
            most_live(Pid, Delivered, max(Most, Young + Old));
        {trace, Pid, _Other, _Sizes} ->
            most_live(Pid, Delivered, Most);
        {trace_delivered, Pid, Delivered} ->
            Most
    end.
