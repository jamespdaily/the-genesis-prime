%% The process dictionary holds, in a test's body process, for each slot (a
%% one-time build or a wait), the two functions that tell the test something is
%% open and has ended, and the waits the process is inside (innermost first,
%% each with a reference that tells one wait from another of the same name). A
%% process without them just runs it.
-module(open_wait_ffi).
-export([named/2, report_to/3, reported/3]).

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
        put(open_wait_inside, Outer)
    end.

waits() ->
    case get(open_wait_inside) of
        undefined -> [];
        Waits -> Waits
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
