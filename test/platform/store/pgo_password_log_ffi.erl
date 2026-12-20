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

%% The stand-in server of Postgres: it listens on a free local port, owned by the calling
%% process, so it closes when the test ends. Each connection to it gets the authentication
%% request `Method` (cleartext, md5 or scram_sha256) for `User`, the answer is checked against
%% `Password` as the PostgreSQL protocol defines the check (the protocol's authentication
%% messages; RFC 5802 and 7677 for scram), and the verdict is sent to the caller as
%% `{stand_in, Port, Verdict}`. The connection is then answered with an error and closed.
%% Returns the port.
-spec start_server(cleartext | md5 | scram_sha256, binary(), binary()) -> integer().
start_server(Method, User, Password) ->
    Test = self(),
    {ok, Listen} = gen_tcp:listen(0, [binary, {active, false}, {ip, {127, 0, 0, 1}}]),
    {ok, Port} = inet:port(Listen),
    _ = spawn(fun() -> accept(Listen, Port, Test, {Method, User, Password}) end),
    Port.

accept(Listen, Port, Test, Check) ->
    case gen_tcp:accept(Listen) of
        {ok, Socket} ->
            Handler = spawn(fun() ->
                                    receive {socket, Socket} -> ok end,
                                    serve(Socket, Port, Test, Check)
                            end),
            ok = gen_tcp:controlling_process(Socket, Handler),
            Handler ! {socket, Socket},
            accept(Listen, Port, Test, Check);
        {error, closed} ->
            ok
    end.

serve(Socket, Port, Test, {Method, User, Password}) ->
    case read_startup(Socket) of
        ok ->
            case authenticate(Method, User, Password, Socket) of
                closed -> ok;
                Verdict ->
                    Test ! {stand_in, Port, Verdict},
                    _ = gen_tcp:send(Socket, error_response()),
                    gen_tcp:close(Socket)
            end;
        closed ->
            ok
    end.

%% The startup message has a length and no type byte.
read_startup(Socket) ->
    case gen_tcp:recv(Socket, 4) of
        {ok, <<Length:32>>} ->
            case gen_tcp:recv(Socket, Length - 4) of
                {ok, _} -> ok;
                {error, _} -> closed
            end;
        {error, _} -> closed
    end.

%% A message of the client's: its type byte and its body, without the length.
read_message(Socket) ->
    case gen_tcp:recv(Socket, 5) of
        {ok, <<Type, Length:32>>} ->
            case gen_tcp:recv(Socket, Length - 4) of
                {ok, Body} -> {Type, Body};
                {error, _} -> closed
            end;
        {error, _} -> closed
    end.

%% AuthenticationCleartextPassword: the client answers a password message, the password and a
%% zero byte.
authenticate(cleartext, _User, Password, Socket) ->
    ok = gen_tcp:send(Socket, <<$R, 8:32, 3:32>>),
    case read_message(Socket) of
        {$p, Body} -> judged(Body, <<Password/binary, 0>>);
        closed -> closed
    end;
%% AuthenticationMD5Password with a salt of four bytes: the client answers "md5" and the
%% lower-case hex of md5(hex(md5(password + user)) + salt).
authenticate(md5, User, Password, Socket) ->
    Salt = crypto:strong_rand_bytes(4),
    ok = gen_tcp:send(Socket, <<$R, 12:32, 5:32, Salt/binary>>),
    Inner = hex(crypto:hash(md5, <<Password/binary, User/binary>>)),
    Expected = <<"md5", (hex(crypto:hash(md5, <<Inner/binary, Salt/binary>>)))/binary, 0>>,
    case read_message(Socket) of
        {$p, Body} -> judged(Body, Expected);
        closed -> closed
    end;
%% AuthenticationSASL offering SCRAM-SHA-256, then the exchange of RFC 5802 over the
%% SASLInitialResponse and SASLResponse messages, with 4096 iterations as Postgres uses.
authenticate(scram_sha256, _User, Password, Socket) ->
    Mechanisms = <<"SCRAM-SHA-256", 0, 0>>,
    ok = gen_tcp:send(Socket, <<$R, (8 + byte_size(Mechanisms)):32, 10:32, Mechanisms/binary>>),
    case read_message(Socket) of
        {$p, <<"SCRAM-SHA-256", 0, Size:32, ClientFirst:Size/binary>>} ->
            scram_exchange(Socket, Password, ClientFirst);
        {$p, Other} ->
            {wrong, Other};
        closed ->
            closed
    end.

scram_exchange(Socket, Password, <<"n,,", ClientFirstBare/binary>>) ->
    [_, <<"r=", ClientNonce/binary>>] = binary:split(ClientFirstBare, <<",">>),
    Salt = crypto:strong_rand_bytes(16),
    Iterations = 4096,
    ServerFirst = <<"r=", ClientNonce/binary, "ServerNonce,s=", (base64:encode(Salt))/binary,
                    ",i=", (integer_to_binary(Iterations))/binary>>,
    ok = gen_tcp:send(Socket, <<$R, (8 + byte_size(ServerFirst)):32, 11:32, ServerFirst/binary>>),
    case read_message(Socket) of
        {$p, ClientFinal} ->
            [WithoutProof, Proof] = binary:split(ClientFinal, <<",p=">>),
            SaltedPassword = crypto:pbkdf2_hmac(sha256, Password, Salt, Iterations, 32),
            ClientKey = crypto:mac(hmac, sha256, SaltedPassword, <<"Client Key">>),
            StoredKey = crypto:hash(sha256, ClientKey),
            AuthMessage = <<ClientFirstBare/binary, ",", ServerFirst/binary, ",",
                            WithoutProof/binary>>,
            ClientSignature = crypto:mac(hmac, sha256, StoredKey, AuthMessage),
            Expected = base64:encode(crypto:exor(ClientKey, ClientSignature)),
            case Proof =:= Expected of
                true -> verified;
                false -> {wrong, <<"the client's proof does not match the password's">>}
            end;
        closed ->
            closed
    end.

judged(Answer, Answer) -> verified;
judged(Answer, _Expected) -> {wrong, Answer}.

hex(Bytes) ->
    binary:encode_hex(Bytes, lowercase).

%% ErrorResponse, severity FATAL, code 28P01 (invalid password).
error_response() ->
    Fields = <<"SFATAL", 0, "C28P01", 0, "Mthe stand-in server ends the connection", 0, 0>>,
    <<$E, (4 + byte_size(Fields)):32, Fields/binary>>.

%% The verdict of the first handshake the server at `Port` finished; no verdict in 10 s ends
%% the test with the port it waited on.
-spec first_verdict(integer()) -> verified | {wrong, binary()}.
first_verdict(Port) ->
    receive {stand_in, Port, Verdict} -> Verdict
    after 10000 -> error({no_verdict_from_the_stand_in_server_in_10_s, Port})
    end.
