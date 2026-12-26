%% Starts an operating-system process of its own running the Erlang VM the tests
%% run on, with the code the tests loaded, started as `gleam run` starts a
%% program (`genesis_prime@@main:run(Module)`: the application first, then the
%% module's `main`). It is the only way to see how a node ends: its exit status,
%% what it printed, and what SIGTERM does to it. The port belongs to the process
%% that started the node, which reads the node's output and exit status from its
%% mailbox, so every call here is made by that process.
-module(serving_node_ffi).
-export([start/2, start/3, await_output/2, await_output_before/3, terminate/1, await_exit/1, output/1, root_ended/0]).

%% Whether the application's root has ended: the node sets its status to stopping
%% before it stops the application, so a node that is stopping may still have
%% its root, and a tree started then is stopped with it.
root_ended() ->
    whereis(genesis_prime_root) =:= undefined.

%% Starts the node running Module's main with the environment, a list of name
%% and value pairs added to the test VM's own. A guardian ends the node when the
%% process that started it ends, however it ends.
start(Module, Environment) ->
    start(Module, Environment, []).

%% As start/2, with Arguments after -extra, where the node's program reads them
%% (argv).
start(Module, Environment, Arguments) ->
    Erl = filename:join([code:root_dir(), "bin", "erl"]),
    Paths = fresh_node_ffi:project_paths(),
    Eval = "genesis_prime@@main:run(" ++ binary_to_list(Module) ++ ")",
    Port = open_port({spawn_executable, Erl},
                     [{args, ["-noshell", "-pa" | Paths] ++ ["-eval", Eval]
                           ++ extra(Arguments)},
                      {env, fixed_seed_ffi:node_environment()
                            ++ database_support_ffi:environment(Environment)},
                      exit_status, stderr_to_stdout, binary]),
    {os_pid, OsPid} = erlang:port_info(Port, os_pid),
    Owner = self(),
    spawn(fun() ->
        Watched = erlang:monitor(process, Owner),
        receive {'DOWN', Watched, process, Owner, _} ->
            os:cmd("kill -KILL " ++ integer_to_list(OsPid))
        end
    end),
    {node, Port, OsPid, erlang:monotonic_time(millisecond)}.

extra([]) -> [];
extra(Arguments) -> ["-extra" | [binary_to_list(Argument) || Argument <- Arguments]].

%% Whether the node printed Text before it ended. The wait has no limit of its
%% own: a node that neither prints it nor ends keeps the test waiting, and the
%% test's deadline only warns.
await_output(Node, Text) ->
    wait_for(Node, Text, 0).

wait_for({node, Port, _, _} = Node, Text, From) ->
    case found(Node, Text, From) of
        true -> true;
        Next ->
            case exit_status(Port) =:= none of
                true -> pump(Port), wait_for(Node, Text, Next);
                false -> false
            end
    end.

%% Whether Text is in the node's output at byte From or later: true, or the byte the next search
%% starts at. A wait searches only what is new, because a node prints thousands of lines and a
%% search of all of them for each new one holds the node on its full output pipe.
found(Node, Text, From) ->
    Output = output(Node),
    case binary:match(Output, Text, [{scope, {From, byte_size(Output) - From}}]) of
        nomatch -> max(From, byte_size(Output) - byte_size(Text) + 1);
        _ -> true
    end.

%% Whether the node printed Text before it was AgeMs old. A node that has neither printed it nor
%% ended by then is killed (SIGKILL: a hung node may hold SIGTERM) and its exit status is taken, so
%% the exit status and the output are there to read; the answer is false.
await_output_before(Node, Text, AgeMs) ->
    wait_before(Node, Text, AgeMs, 0).

wait_before({node, Port, OsPid, Started} = Node, Text, AgeMs, From) ->
    case found(Node, Text, From) of
        true -> true;
        Next ->
            case exit_status(Port) =:= none of
                false -> false;
                true ->
                    Left = Started + AgeMs - erlang:monotonic_time(millisecond),
                    case Left > 0 of
                        true -> pump(Port, Left), wait_before(Node, Text, AgeMs, Next);
                        false ->
                            os:cmd("kill -KILL " ++ integer_to_list(OsPid)),
                            exit_loop(Port),
                            false
                    end
            end
    end.

%% Sends the node SIGTERM, as the host does.
terminate({node, _Port, OsPid, _Started}) ->
    os:cmd("kill -TERM " ++ integer_to_list(OsPid)),
    nil.

%% The node's exit status, once it has ended. The wait has no limit of its own.
await_exit({node, Port, _, _}) ->
    exit_loop(Port).

exit_loop(Port) ->
    case exit_status(Port) of
        none -> pump(Port), exit_loop(Port);
        Status -> Status
    end.

%% Everything the node printed so far, as the process has read it.
output({node, Port, _, _}) ->
    case get({output, Port}) of
        undefined -> <<>>;
        Bytes -> Bytes
    end.

%% Takes the node's next output or its exit status from the mailbox, and waits
%% for one of them without a limit.
pump(Port) ->
    pump(Port, infinity).

%% As pump/1, but gives up after Milliseconds (or never, for infinity) with nothing taken.
pump(Port, Milliseconds) ->
    receive
        {Port, {data, Bytes}} ->
            put({output, Port}, <<(output({node, Port, 0, 0}))/binary, Bytes/binary>>);
        {Port, {exit_status, Status}} ->
            put({exit, Port}, Status)
    after Milliseconds -> ok
    end.

exit_status(Port) ->
    case get({exit, Port}) of
        undefined -> none;
        Status -> Status
    end.
