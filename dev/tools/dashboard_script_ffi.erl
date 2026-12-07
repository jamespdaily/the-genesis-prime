%% Runs a script as an operating-system process through a port and returns what
%% `tools/dashboard/script` describes: `{ok, {finished, Output, Status}}`
%% or `{error, Failure}`. The port merges the script's standard error into its
%% output. `run`'s deadline is absolute, counted once from the start, for the
%% collection and for the cleanup together: the clock is read before every
%% message, so output that keeps coming gives no extra time and is dropped once
%% the deadline has passed. A script still running then gets SIGTERM, and SIGKILL
%% if it has not ended `?end_wait_ms` after the deadline; this returns once it has
%% ended, or `?end_wait_ms` after the KILL, even when a program the script
%% started still holds the output open (that program is the script's to end).
%% `run_to_end` has no deadline and sends no signal.
-module(dashboard_script_ffi).
-export([run/4, run_to_end/3, find_on_path/1]).

-define(end_wait_ms, 2000).

-spec run(binary(), [binary()], [{binary(), binary()}], integer()) ->
    {ok, {finished, binary(), integer()}}
    | {error, {not_found, binary()}}
    | {error, {not_executable, binary()}}
    | {error, {not_started, binary(), binary()}}
    | {error, {deadline_reached, integer()}}.
run(Path, Arguments, Environment, DeadlineMs) ->
    case open(Path, Arguments, Environment) of
        {ok, Port} ->
            Deadline = erlang:monotonic_time(millisecond) + DeadlineMs,
            collect(Port, Deadline, DeadlineMs, []);
        {error, _} = Error ->
            Error
    end.

%% Runs the script to its end: no deadline and no signal, however long it runs.
-spec run_to_end(binary(), [binary()], [{binary(), binary()}]) ->
    {ok, {finished, binary(), integer()}}
    | {error, {not_found, binary()}}
    | {error, {not_executable, binary()}}
    | {error, {not_started, binary(), binary()}}.
run_to_end(Path, Arguments, Environment) ->
    case open(Path, Arguments, Environment) of
        {ok, Port} ->
            collect_to_end(Port, []);
        {error, _} = Error ->
            Error
    end.

%% Starts the script as the file it is, with the environment added to this VM's
%% and the arguments handed over whole.
open(Path, Arguments, Environment) ->
    Executable = unicode:characters_to_list(Path),
    Env = [
        {unicode:characters_to_list(Name), unicode:characters_to_list(Value)}
     || {Name, Value} <- Environment
    ],
    Args = [unicode:characters_to_list(Argument) || Argument <- Arguments],
    Options = [
        binary, exit_status, stderr_to_stdout, use_stdio, hide, {env, Env}, {args, Args}
    ],
    try open_port({spawn_executable, Executable}, Options) of
        Port ->
            {ok, Port}
    catch
        error:enoent ->
            {error, {not_found, Path}};
        error:eacces ->
            {error, {not_executable, Path}};
        error:Reason ->
            {error, {not_started, Path, iolist_to_binary(io_lib:format("~p", [Reason]))}}
    end.

collect_to_end(Port, Output) ->
    receive
        {Port, {data, Data}} ->
            collect_to_end(Port, [Output, Data]);
        {Port, {exit_status, Status}} ->
            {ok, {finished, iolist_to_binary(Output), Status}}
    end.

collect(Port, Deadline, DeadlineMs, Output) ->
    case Deadline - erlang:monotonic_time(millisecond) of
        Remaining when Remaining > 0 ->
            receive
                {Port, {data, Data}} ->
                    collect(Port, Deadline, DeadlineMs, [Output, Data]);
                {Port, {exit_status, Status}} ->
                    {ok, {finished, iolist_to_binary(Output), Status}}
            after Remaining ->
                end_script(Port, Deadline),
                {error, {deadline_reached, DeadlineMs}}
            end;
        _ ->
            end_script(Port, Deadline),
            {error, {deadline_reached, DeadlineMs}}
    end.

%% Ends the script's own process after the deadline: SIGTERM, then SIGKILL if the
%% port has not reported its end by `Deadline + ?end_wait_ms`, then one more wait
%% that ends at `Deadline + 2 * ?end_wait_ms`. The output printed meanwhile is
%% dropped, the clock is read before every message, and the messages of the port
%% are gone from this process's mailbox when this returns.
end_script(Port, Deadline) ->
    case erlang:port_info(Port, os_pid) of
        {os_pid, OsPid} ->
            signal("TERM", OsPid),
            TermBy = Deadline + ?end_wait_ms,
            case wait_for_end(Port, TermBy) of
                ended ->
                    ok;
                still_running ->
                    signal("KILL", OsPid),
                    wait_for_end(Port, TermBy + ?end_wait_ms)
            end;
        undefined ->
            ok
    end,
    close(Port),
    flush(Port).

signal(Name, OsPid) ->
    os:cmd("kill -" ++ Name ++ " " ++ integer_to_list(OsPid) ++ " 2>/dev/null"),
    ok.

%% Waits until the port reports that the script has ended, or until `Until` (a
%% monotonic time in milliseconds); the data that comes is dropped.
wait_for_end(Port, Until) ->
    case Until - erlang:monotonic_time(millisecond) of
        Remaining when Remaining > 0 ->
            receive
                {Port, {data, _}} -> wait_for_end(Port, Until);
                {Port, {exit_status, _}} -> ended
            after Remaining ->
                still_running
            end;
        _ ->
            still_running
    end.

close(Port) ->
    try
        port_close(Port)
    catch
        error:badarg -> ok
    end.

flush(Port) ->
    receive
        {Port, _} -> flush(Port)
    after 0 ->
        ok
    end.

%% The path of the executable `Name` on this VM's search path, as the shell would
%% find it.
-spec find_on_path(binary()) -> {ok, binary()} | {error, nil}.
find_on_path(Name) ->
    case os:find_executable(unicode:characters_to_list(Name)) of
        false -> {error, nil};
        Path -> {ok, unicode:characters_to_binary(Path)}
    end.
