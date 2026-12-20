-module(pgo_password_log_ffi).
-export([pool_processes/1, printed_status/1, leaked_forms/2, pid_text/1, crash/1,
         start_server/3, first_verdict/1]).

%% The Gleam side is test/platform/store/pgo_password_log_test.gleam.

%% The processes of a database pool, each with the name of its role: the pool (`pgo_pool`), its
%% supervisor `pgo_pool_sup` (the process linked to the pool that runs that module), the three
%% children of that supervisor under the ids pgo gives them (`connection_sup`,
%% `connection_starter`, `type_server`) and the connections of `connection_sup`. The pool is no
%% supervisor, so its own supervisor is found from its links. A connection that is not started
%% yet is not in the list.
-spec pool_processes(pid()) -> [{binary(), pid()}].
pool_processes(Pool) ->
    {links, Links} = process_info(Pool, links),
    [PoolSup] = [Linked || Linked <- Links, is_pid(Linked), runs_pgo_pool_sup(Linked)],
    Children = supervisor:which_children(PoolSup),
    {connection_sup, ConnectionSup, _, _} = lists:keyfind(connection_sup, 1, Children),
    Connections = [Connection || {_, Connection, _, _} <- supervisor:which_children(ConnectionSup),
                                 is_pid(Connection)],
    [{<<"pool">>, Pool}, {<<"pgo_pool_sup">>, PoolSup}]
        ++ [{atom_to_binary(Id), Child} || {Id, Child, _, _} <- Children, is_pid(Child)]
        ++ [{<<"connection">>, Connection} || Connection <- Connections].

runs_pgo_pool_sup(Pid) ->
    case proc_lib:initial_call(Pid) of
        {supervisor, pgo_pool_sup, _} -> true;
        _ -> false
    end.

%% What `sys:get_status` of the process prints, as the log prints a term. It waits for the
%% process to answer, which a pgo process busy with its first connection does when that ends.
-spec printed_status(pid()) -> binary().
printed_status(Pid) ->
    printed("~0p", sys:get_status(Pid, infinity)).

%% The forms of `Password` found in `Text`, each named: as the text itself, and as Erlang
%% prints it as a string, as a binary and as a list of numbers, of its characters and of its
%% UTF-8 bytes. Both sides have their white space taken out, so a value Erlang printed on a
%% line of its own or across lines is found.
-spec leaked_forms(binary(), binary()) -> [binary()].
leaked_forms(Text, Password) ->
    Characters = unicode:characters_to_list(Password),
    Bytes = binary_to_list(Password),
    Forms = [{<<"as text">>, Password},
             {<<"as a string">>, printed("~0p", Characters)},
             {<<"as a string of bytes">>, printed("~0p", Bytes)},
             {<<"as a binary">>, printed("~0p", Password)},
             {<<"as numbers">>, printed("~w", Characters)},
             {<<"as numbers of bytes">>, printed("~w", Bytes)},
             {<<"as a binary of numbers">>, printed("~w", Password)}],
    Squeezed = squeezed(Text),
    [Name || {Name, Form} <- Forms, binary:match(Squeezed, squeezed(Form)) =/= nomatch].

printed(Format, Term) ->
    unicode:characters_to_binary(io_lib:format(Format, [Term])).

squeezed(Text) ->
    re:replace(Text, "\\s", "", [global, unicode, {return, binary}]).

%% The process as Erlang prints it in a report, such as `<0.96.0>`.
-spec pid_text(pid()) -> binary().
pid_text(Pid) ->
    list_to_binary(pid_to_list(Pid)).

%% Sends the connection a message its callbacks have no clause for, so it ends with a
%% `function_clause` error, as the capture of the log does.
-spec crash(pid()) -> nil.
crash(Connection) ->
    Connection ! boom,
    nil.

%% The stand-in server of Postgres.
-spec start_server(atom(), binary(), binary()) -> integer().
start_server(_Method, _User, _Password) ->
    erlang:error(not_built).

-spec first_verdict(integer()) -> verified | {wrong, binary()}.
first_verdict(_Port) ->
    erlang:error(not_built).
