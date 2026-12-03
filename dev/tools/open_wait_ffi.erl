%% The process dictionary holds, in a test's body process, for each slot (a
%% one-time build, a wait, or a wait that can no longer end), the two functions
%% that tell the test something is open and has ended, the waits the process is
%% inside (innermost first, each with a reference that tells one wait from
%% another of the same name), the count of inputs the server has taken, and for
%% each wait the count its last empty look saw. A process without them just runs it.
-module(open_wait_ffi).
-export([named/2, report_to/3, reported/3, judge_with/2, looked_without_finding/0, judgement_ended/0]).

report_to(Slot, Opened, Closed) ->
    put({open_wait_report, Slot}, {Opened, Closed}),
    nil.

named(What, Wait) ->
    Entry = {What, make_ref()},
    Outer = waits(),
    put(open_wait_inside, [Entry | Outer]),
    try
        reported(wait, What, Wait)
    after
        erase({open_wait_warned, element(2, Entry)}),
        erase({open_wait_looked, element(2, Entry)}),
        forget_quiet(element(2, Entry)),
        put(open_wait_inside, Outer)
    end.

waits() ->
    case get(open_wait_inside) of
        undefined -> [];
        Waits -> Waits
    end.

%% A wait for quiet still running when its wait ends is left to end by itself: it
%% holds participants suspended, and ending it would leave them so.
forget_quiet(Wait) ->
    case erase({open_wait_quiet, Wait}) of
        undefined -> ok;
        {_Pid, Ref, _Before} -> demonitor(Ref, [flush])
    end.

judge_with(TakenInputs, UntilQuiet) ->
    put(open_wait_judge, {TakenInputs, UntilQuiet}),
    nil.

%% A look at a socket found nothing. Inputs is the count of inputs the server has
%% taken. The innermost wait keeps the count its last empty look saw. When this
%% look sees the same count, and it is not 0, the work in progress may still
%% take an input, so UntilQuiet runs in a process of its own: the wait goes on
%% reading its socket meanwhile, since a participant inside a send to that
%% socket answers the barrier only when the socket is read. The first look
%% after UntilQuiet has ended takes the verdict: the wait is hopeless, and told
%% to the test's owner (slot hopeless) once, when the count has not moved
%% since the look that started UntilQuiet; a look while it still runs says
%% nothing. The first look of a wait has none to compare with, and a wait's
%% marks end with it.
looked_without_finding() ->
    case {get(open_wait_judge), waits()} of
        {undefined, _} ->
            nil;
        {_, []} ->
            nil;
        {{TakenInputs, UntilQuiet}, [{What, Wait} | _]} ->
            case get({open_wait_warned, Wait}) of
                true ->
                    nil;
                undefined ->
                    case get({open_wait_quiet, Wait}) of
                        undefined ->
                            looked(Wait, TakenInputs, UntilQuiet);
                        {Pid, Ref, Before} ->
                            receive
                                {'DOWN', Ref, process, Pid, _} ->
                                    erase({open_wait_quiet, Wait}),
                                    judged(What, Wait, Before, TakenInputs())
                            after 0 ->
                                nil
                            end
                    end
            end
    end.

%% Waits until the work in progress that a look started to wait for has ended,
%% and takes the verdict of that look, for a caller that has no socket to read
%% meanwhile. Nothing when no look started one.
judgement_ended() ->
    case {get(open_wait_judge), waits()} of
        {{TakenInputs, _}, [{What, Wait} | _]} ->
            case get({open_wait_quiet, Wait}) of
                undefined ->
                    nil;
                {Pid, Ref, Before} ->
                    receive
                        {'DOWN', Ref, process, Pid, _} -> ok
                    end,
                    erase({open_wait_quiet, Wait}),
                    judged(What, Wait, Before, TakenInputs())
            end;
        _ ->
            nil
    end.

looked(Wait, TakenInputs, UntilQuiet) ->
    Inputs = TakenInputs(),
    Before = get({open_wait_looked, Wait}),
    case Before =:= Inputs andalso Inputs =/= 0 of
        false ->
            put({open_wait_looked, Wait}, Inputs),
            nil;
        true ->
            {Pid, Ref} = spawn_monitor(fun() -> UntilQuiet() end),
            put({open_wait_quiet, Wait}, {Pid, Ref, Inputs}),
            nil
    end.

%% The count the look that started the wait for quiet saw is Before; Now is
%% the count after it.
judged(What, Wait, Before, Now) ->
    put({open_wait_looked, Wait}, Now),
    case Before =:= Now of
        false ->
            nil;
        true ->
            put({open_wait_warned, Wait}, true),
            told_hopeless(What)
    end.

told_hopeless(What) ->
    case get({open_wait_report, hopeless}) of
        undefined ->
            nil;
        {Opened, _Closed} ->
            Opened(What),
            nil
    end.

%% Runs Run, and tells the test that owns this process, when this process is its
%% body, that What is open in Slot until Run ends, by its return or by a crash.
reported(Slot, What, Run) ->
    case get({open_wait_report, Slot}) of
        undefined ->
            Run();
        {Opened, Closed} ->
            Opened(What),
            try
                Run()
            after
                Closed()
            end
    end.
