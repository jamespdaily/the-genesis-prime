-module(database_support_ffi).
-export([once/2, built/1, lock_waiters/1, run_identifier/0, run_command/3, open_watcher/3, environment/1]).

%% A build shorter than this prints nothing: the print is for the builds a reader of a slow run
%% looks for, and some tests build a table each. The number is a cutoff for noise, not a measure.
-define(SLOW_BUILD_MS, 1000).

%% Whether once/2 has stored a value for Key.
built(Key) ->
    persistent_term:get({?MODULE, Key}, none) =/= none.

%% Runs Create once in this VM, whichever test asks first, and gives every
%% later caller the same value. The value lives in a persistent term, written
%% once per key, and every caller, the first too, gets the stored value itself:
%% a term in the literal area is not copied to a process that reads or sends it,
%% so the creator holds no copy of a large value on its heap. A lock on the key
%% makes a second caller wait for the first and wakes it when the first ends
%% (local_lock_ffi). The atom made from each key is bounded by the repository's
%% files and literals: the keys are literals, and some are made per source file
%% or per label count. A call that has to build or wait is open to the test that
%% owns the calling process (open_wait_ffi:reported/3), so its deadline
%% does not count that time. A Create that crashes leaves no value, so the
%% next caller builds again; the crash is kept in a persistent term of its own
%% and that caller logs the key and the crash it follows (kept as bounded text), because a
%% second build of the same key in one run is time and work the log has to account for.
once(Key, Create) ->
    Slot = {?MODULE, Key},
    case persistent_term:get(Slot, none) of
        {value, Value} ->
            Value;
        none ->
            open_wait_ffi:reported(
                build,
                Key,
                fun() ->
                    local_lock_ffi:with_lock(
                        lock_name(Key),
                        fun() ->
                            case persistent_term:get(Slot, none) of
                                {value, Value} ->
                                    Value;
                                none ->
                                    say_it_builds_again(Key),
                                    persistent_term:put(Slot, {value, create(Key, Create)}),
                                    {value, Stored} = persistent_term:get(Slot),
                                    Stored
                            end
                        end
                    )
                end
            )
    end.

%% Runs Create. A build over the print's cutoff says its key and time when it ends, whichever
%% test asked first, since the test that waits for it can be any of them and the waiter's own
%% clock reads 0 ms once another test built it. A crash is kept as bounded text for the next
%% build of Key, and then raised as it was.
create(Key, Create) ->
    Started = erlang:monotonic_time(millisecond),
    try Create() of
        Value ->
            Took = erlang:monotonic_time(millisecond) - Started,
            case Took >= ?SLOW_BUILD_MS of
                true -> logger:notice("the build of ~ts took ~w ms", [Key, Took]);
                false -> ok
            end,
            Value
    catch
        Class:Reason:Stacktrace ->
            Text = unicode:characters_to_binary(io_lib:format("~0tP", [{Class, Reason}, 20])),
            persistent_term:put({?MODULE, {failed, Key}}, Text),
            erlang:raise(Class, Reason, Stacktrace)
    end.

%% Logs, when an earlier build of Key crashed, that this one runs again, with the crash.
say_it_builds_again(Key) ->
    case persistent_term:get({?MODULE, {failed, Key}}, none) of
        none ->
            ok;
        Crash ->
            logger:warning(
                "the build of ~ts runs again: the build before it crashed with ~ts",
                [Key, Crash]
            )
    end.

%% The name of the lock on a key.
lock_name(Key) ->
    binary_to_atom(<<"database_support_once ", Key/binary>>).

%% The processes waiting for the lock on Key: those monitoring the gate that
%% holds its name. None when the lock is free.
lock_waiters(Key) ->
    case whereis(lock_name(Key)) of
        undefined ->
            [];
        Gate ->
            case process_info(Gate, monitored_by) of
                {monitored_by, Waiters} -> Waiters;
                undefined -> []
            end
    end.

%% The operating system process id and start time of this VM, as one word that
%% is safe in a database name.
run_identifier() ->
    iolist_to_binary([
        os:getpid(), "_", integer_to_list(erlang:system_time(millisecond))
    ]).

%% Runs a program to its end with the given arguments and environment,
%% returning its combined output; an error holds the output of a program that
%% failed or was not found.
run_command(Program, Arguments, Environment) ->
    case os:find_executable(binary_to_list(Program)) of
        false ->
            {error, {command_failed, <<"program not found: ", Program/binary>>}};
        Executable ->
            Port = open_port(
                {spawn_executable, Executable},
                [
                    {args, [binary_to_list(Argument) || Argument <- Arguments]},
                    {env, environment(Environment)},
                    exit_status,
                    stderr_to_stdout,
                    binary
                ]
            ),
            collect(Port, <<>>)
    end.

collect(Port, Output) ->
    receive
        {Port, {data, Data}} -> collect(Port, <<Output/binary, Data/binary>>);
        {Port, {exit_status, 0}} -> {ok, Output};
        {Port, {exit_status, _}} -> {error, {command_failed, Output}}
    end.

%% Starts a shell that waits for its input to close, which happens when this
%% VM ends however it ends, and then runs the script. The calling process must
%% live as long as the VM, because the input closes when it ends too.
open_watcher(Script, Arguments, Environment) ->
    open_port(
        {spawn_executable, "/bin/sh"},
        [
            {args, ["-c", binary_to_list(Script), "watcher"] ++
                [binary_to_list(Argument) || Argument <- Arguments]},
            {env, environment(Environment)},
            use_stdio,
            binary
        ]
    ),
    nil.

%% A program's environment as Erlang's port option wants it: name and value
%% pairs of strings.
environment(Environment) ->
    [{binary_to_list(Name), binary_to_list(Value)} || {Name, Value} <- Environment].
