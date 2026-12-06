-module(dashboard_support_ffi).
-export([free_port/0, bound_addresses/1, accepts/1, open/2, close/1, suspend/1,
         resume/1, kill/1, queued_calls/1, is_running/1, send_text/2,
         read_text_frame/1, owner_of_os_pid/1, os_process_alive/1]).

%% A loopback port the system chose: listens on port 0 and closes the socket
%% again, so nothing listens on the port that is returned. The dashboard's
%% server package does not report the port it bound, so a test names the port.
-spec free_port() -> inet:port_number().
free_port() ->
    {ok, Listen} = gen_tcp:listen(0, [{ip, {127, 0, 0, 1}}]),
    {ok, Port} = inet:port(Listen),
    ok = gen_tcp:close(Listen),
    Port.

%% The local addresses, as text, of this VM's TCP sockets whose local port is
%% `Port`: the listening socket and the connections it accepted. A socket
%% bound to every address would show `0.0.0.0`.
-spec bound_addresses(inet:port_number()) -> [binary()].
bound_addresses(Port) ->
    lists:usort([
        list_to_binary(inet:ntoa(Address))
     || Socket <- erlang:ports(),
        erlang:port_info(Socket, name) =:= {name, "tcp_inet"},
        {ok, {Address, LocalPort}} <- [inet:sockname(Socket)],
        LocalPort =:= Port
    ]).

%% Whether a connection to the loopback address and port is accepted. A local
%% connection to an address nothing listens on is refused at once.
-spec accepts(inet:port_number()) -> boolean().
accepts(Port) ->
    case gen_tcp:connect({127, 0, 0, 1}, Port, [binary, {active, false}], infinity) of
        {ok, Socket} ->
            ok = gen_tcp:close(Socket),
            true;
        {error, _} ->
            false
    end.

%% Connects to the loopback port, sends the request bytes and reads the answer's
%% head and as much body as its content-length says. The socket stays open for
%% a websocket that was upgraded, and the bytes the server wrote after the head
%% (its first frame, when it wrote the frame before this read ran) stay on the
%% socket for `read_text_frame`. A read waits for the server to write: it ends
%% with the bytes, not with a time.
-spec open(inet:port_number(), binary()) ->
    {port(), integer(), [{binary(), binary()}], binary()}.
open(Port, Request) ->
    read_reply(connect_and_send(Port, Request)).

%% Connects to the loopback port and sends the request bytes, without reading.
-spec connect_and_send(inet:port_number(), binary()) -> port().
connect_and_send(Port, Request) ->
    {ok, Socket} = gen_tcp:connect({127, 0, 0, 1}, Port, [binary, {active, false}], infinity),
    ok = gen_tcp:send(Socket, Request),
    Socket.

%% Reads the answer to a request already sent: its head, and its body as `open`
%% reads it.
-spec read_reply(port()) -> {port(), integer(), [{binary(), binary()}], binary()}.
read_reply(Socket) ->
    {Head, Rest} = read_head(Socket, <<>>),
    [StatusLine | HeaderLines] = binary:split(Head, <<"\r\n">>, [global]),
    [_Version, Status | _] = binary:split(StatusLine, <<" ">>, [global]),
    Headers = [header(Line) || Line <- HeaderLines],
    Length =
        case lists:keyfind(<<"content-length">>, 1, Headers) of
            {_, Value} -> binary_to_integer(Value);
            false -> 0
        end,
    Body =
        case binary_to_integer(Status) of
            101 ->
                ok = gen_tcp:unrecv(Socket, Rest),
                <<>>;
            _ -> read_body(Socket, Rest, Length)
        end,
    {Socket, binary_to_integer(Status), Headers, Body}.

%% Holds a factory supervisor so that a call to it stays in its mailbox, and
%% lets it go again. The factory's value is Gleam's `{supervisor, Handle}`, the
%% handle being its registered name or its pid. Gives the process held, so the
%% release reaches it and never a process that took its name later.
-spec suspend({supervisor, atom() | pid()}) -> pid().
suspend(Factory) ->
    Pid = factory_pid(Factory),
    ok = sys:suspend(Pid),
    Pid.

%% Lets a held process go. One that has ended is left as it is.
-spec resume(pid()) -> nil.
resume(Pid) ->
    try sys:resume(Pid) of
        ok -> nil
    catch
        exit:{noproc, _} -> nil
    end.

%% Ends the process that is the factory now, as a crash does.
-spec kill({supervisor, atom() | pid()}) -> nil.
kill(Factory) ->
    exit(factory_pid(Factory), kill),
    nil.

%% Whether a live process holds the factory's name now. While the tree rebuilds
%% the factory its name is unregistered and `whereis` gives `undefined`.
-spec is_running({supervisor, atom() | pid()}) -> boolean().
is_running(Factory) ->
    case factory_pid(Factory) of
        undefined -> false;
        Pid -> is_process_alive(Pid)
    end.

%% How many messages wait in the mailbox of a factory supervisor.
-spec queued_calls({supervisor, atom() | pid()}) -> integer().
queued_calls(Factory) ->
    {message_queue_len, Length} = process_info(factory_pid(Factory), message_queue_len),
    Length.

factory_pid({supervisor, Handle}) when is_pid(Handle) -> Handle;
factory_pid({supervisor, Handle}) -> whereis(Handle).

read_head(Socket, Seen) ->
    case binary:split(Seen, <<"\r\n\r\n">>) of
        [Head, Rest] ->
            {Head, Rest};
        [_] ->
            {ok, More} = gen_tcp:recv(Socket, 0, infinity),
            read_head(Socket, <<Seen/binary, More/binary>>)
    end.

read_body(_Socket, Have, Length) when byte_size(Have) >= Length ->
    binary:part(Have, 0, Length);
read_body(Socket, Have, Length) ->
    {ok, More} = gen_tcp:recv(Socket, 0, infinity),
    read_body(Socket, <<Have/binary, More/binary>>, Length).

header(Line) ->
    [Name, Value] = binary:split(Line, <<":">>),
    {string:lowercase(Name), string:trim(Value)}.

-spec close(port()) -> nil.
close(Socket) ->
    _ = gen_tcp:close(Socket),
    nil.
%% Sends one text frame as a browser does: masked, with the length in the form
%% its size needs (RFC 6455, section 5.2).
-spec send_text(port(), binary()) -> nil.
send_text(Socket, Text) ->
    Length = byte_size(Text),
    Mask = crypto:strong_rand_bytes(4),
    Header =
        if
            Length < 126 -> <<16#81, 1:1, Length:7>>;
            Length < 65536 -> <<16#81, 1:1, 126:7, Length:16>>;
            true -> <<16#81, 1:1, 127:7, Length:64>>
        end,
    ok = gen_tcp:send(Socket, [Header, Mask, masked(Text, Mask)]),
    nil.

masked(Payload, Mask) ->
    Size = byte_size(Payload),
    Key = binary:copy(Mask, (Size div 4) + 1),
    crypto:exor(Payload, binary:part(Key, 0, Size)).

%% Reads frames until a text frame is whole, or the server closed the
%% connection (a close frame or the socket's end). Ping, pong and continuation
%% frames are passed over: the dashboard sends none of them. A read waits for the
%% server to write: it ends with the bytes, not with a time.
-spec read_text_frame(port()) -> {text, binary()} | closed.
read_text_frame(Socket) ->
    try
        next_frame(Socket)
    catch
        throw:closed -> closed
    end.

next_frame(Socket) ->
    <<_Fin:1, _Reserved:3, Opcode:4, _Masked:1, Short:7>> = bytes(Socket, 2),
    Length =
        case Short of
            126 -> <<Medium:16>> = bytes(Socket, 2), Medium;
            127 -> <<Long:64>> = bytes(Socket, 8), Long;
            _ -> Short
        end,
    Payload =
        case Length of
            0 -> <<>>;
            _ -> bytes(Socket, Length)
        end,
    case Opcode of
        1 -> {text, Payload};
        8 -> closed;
        _ -> next_frame(Socket)
    end.

bytes(Socket, Count) ->
    case gen_tcp:recv(Socket, Count, infinity) of
        {ok, Bytes} -> Bytes;
        {error, _} -> throw(closed)
    end.

%% The process that owns the port that runs the operating-system process
%% `OsPid`: the process that called `open_port` for it.
-spec owner_of_os_pid(integer()) -> {ok, pid()} | {error, nil}.
owner_of_os_pid(OsPid) ->
    Owners = [
        Owner
     || Port <- erlang:ports(),
        erlang:port_info(Port, os_pid) =:= {os_pid, OsPid},
        {connected, Owner} <- [erlang:port_info(Port, connected)]
    ],
    case Owners of
        [Owner | _] -> {ok, Owner};
        [] -> {error, nil}
    end.

%% Whether the operating-system process is alive: `kill -0` sends no signal.
-spec os_process_alive(integer()) -> boolean().
os_process_alive(OsPid) ->
    os:cmd("kill -0 " ++ integer_to_list(OsPid) ++ " 2>/dev/null && echo alive") =:= "alive\n".
