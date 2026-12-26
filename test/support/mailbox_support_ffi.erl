-module(mailbox_support_ffi).
-export([taken_or_ended/1, queued/1, kept_off_heap/1, call_waiting_from/2, in_a_receive/1, monitored/1, monitored_by/1, linked/1, waiting/1, tagged/2, tagged_by_reference/1,
         rows_callers/1]).

%% Waits until Pid answers sys:suspend, which a process does after taking every
%% message that was in its mailbox before the request, and then lets it go on
%% (sys:resume), or until Pid ends: the call monitors Pid, so an ended process gives
%% an exit of the shape {Reason, {sys, Function, Arguments}} (noproc, normal, a
%% crash) and no message is left behind. The request is not sys:get_state, which
%% copies the process's whole state to the caller: it took about 0.7 ms for each of
%% the tutorial path's 69 participants, where this takes about 3 microseconds.
taken_or_ended(Pid) ->
    try
        ok = sys:suspend(Pid, infinity),
        ok = sys:resume(Pid, infinity),
        nil
    catch
        exit:{_Reason, {sys, _Function, _Arguments}} -> nil
    end.

%% How many waiting messages are tuples whose first element is the atom Tag.
%% The length of a mailbox is no measure of what a shell has taken: a process
%% that writes to a socket has the port's reply to its own write, a tuple
%% {inet_reply, Port, ok, Ref}, in its mailbox from the moment the bytes are
%% sent until it next runs, which may be after the peer has read them.
tagged(Pid, Tag) ->
    {messages, Messages} = process_info(Pid, messages),
    length([Message || Message <- Messages,
                       is_tuple(Message), tuple_size(Message) > 0,
                       element(1, Message) =:= Tag]).

%% How many waiting messages are tuples whose first element is a reference: what
%% reaches a process by a subject, which is tagged with a reference of its own.
tagged_by_reference(Pid) ->
    {messages, Messages} = process_info(Pid, messages),
    length([Message || Message <- Messages,
                       is_tuple(Message), tuple_size(Message) > 0,
                       is_reference(element(1, Message))]).

%% What waits in a process's mailbox, as Erlang prints it, for a failure
%% message.
waiting(Pid) ->
    {messages, Messages} = process_info(Pid, messages),
    unicode:characters_to_binary(io_lib:format("~0p", [Messages])).

%% How many messages wait in a process's mailbox: a process that took every
%% message it was sent has none.
queued(Pid) ->
    {message_queue_len, Length} = process_info(Pid, message_queue_len),
    Length.

%% Whether the process keeps its mailbox outside its heap (message_queue_data
%% off_heap), so that a collection of the process does not copy the messages
%% waiting for it.
kept_off_heap(Pid) ->
    {message_queue_data, Where} = process_info(Pid, message_queue_data),
    Where =:= off_heap.

%% Whether a gen_server call made by Caller waits in Pid's mailbox: a supervisor
%% that is stopping its children takes none, so a call made to it stays here
%% until it ends. A call's message is {'$gen_call', {Caller, Tag}, Request}. A
%% process that has ended has no mailbox: no call waits in it.
call_waiting_from(Pid, Caller) ->
    case process_info(Pid, messages) of
        {messages, Messages} ->
            lists:any(fun({'$gen_call', {From, _Tag}, _Request}) -> From =:= Caller;
                         (_Other) -> false
                      end, Messages);
        undefined ->
            false
    end.

%% Whether the process has stopped in a receive for a message that has not come
%% (process status waiting), whatever it waits on: a call to a held server, or a
%% reply from a process that does not answer. A process blocked in a native call
%% reports running, and a process that has ended is not in a receive.
in_a_receive(Pid) ->
    case process_info(Pid, status) of
        {status, waiting} -> true;
        _ -> false
    end.

linked(Pid) ->
    {links, Links} = process_info(Pid, links),
    [Linked || Linked <- Links, is_pid(Linked)].

%% The processes a process holds a monitor on, one entry for each monitor.
%% Monitors of ports and of names are left out. A process that has ended has none.
monitored(Pid) ->
    case process_info(Pid, monitors) of
        {monitors, Monitors} ->
            [Monitored || {process, Monitored} <- Monitors, is_pid(Monitored)];
        undefined -> []
    end.

%% The processes that hold a monitor on a process, one entry for each monitor. Monitors of
%% ports and of names are left out. A process that has ended has none.
monitored_by(Pid) ->
    case process_info(Pid, monitored_by) of
        {monitored_by, Watchers} -> [Watcher || Watcher <- Watchers, is_pid(Watcher)];
        undefined -> []
    end.

%% The processes whose `Rows` call of a who table waits in its mailbox: the
%% owner of each reply subject, {subject, Owner, Tag}, of a message sent to the
%% table's name, {Name, {rows, Reply}}.
rows_callers(Pid) ->
    {messages, Messages} = process_info(Pid, messages),
    [Owner || {_Name, {rows, {subject, Owner, _Tag}}} <- Messages].
