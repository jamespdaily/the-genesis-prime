%% What the wait load run needs of the runtime and no Gleam library exposes
%% (genesis_prime/load_wait, genesis_prime/load_queue): the messages waiting in each of a set
%% of processes, sampled by a process of its own in the server's node.
%%
%% The sampler takes a sample at once and then each EveryMs. A sample lists each process that
%% found has a queue, with its length and, when the length is at most ReadCap, the hash of each
%% message in the order it waits: copying a longer queue out would cost its process more than
%% the instrument may, so such a queue is listed as unread. Nothing is traced, so the sampler
%% adds only its own process_info calls to the processes it reads.
-module(load_wait_ffi).
-export([start_mailboxes/3, stop_mailboxes/0, connections/1]).

-define(ANSWER_MS, 30000).

%% The connection processes of a Ranch listener, none for a listener that is not running.
connections(Listener) ->
    try ranch:procs(Listener, connections)
    catch _:_ -> []
    end.

%% Runs in the node of the processes: starts sampling the processes the fun Find lists.
start_mailboxes(Find, EveryMs, ReadCap) ->
    Started = erlang:monotonic_time(millisecond),
    Sampler = spawn(fun() -> sampling(Find, EveryMs, ReadCap, Started, []) end),
    persistent_term:put(load_wait_sampler, Sampler),
    nil.

%% Stops the sampler and gives its samples, the first first, as
%% {mailbox_sample, ms since the start, [{mailbox, Pid, Queued, {hashes, Hashes} | unread}]}.
stop_mailboxes() ->
    Sampler = persistent_term:get(load_wait_sampler),
    Sampler ! {stop, self()},
    receive {sampled, Samples} -> Samples
    after ?ANSWER_MS -> error(the_sampler_did_not_answer)
    end.

sampling(Find, EveryMs, ReadCap, Started, Samples) ->
    Sample = sample(Find, ReadCap, Started),
    receive
        {stop, From} -> From ! {sampled, lists:reverse([Sample | Samples])}
    after EveryMs ->
        sampling(Find, EveryMs, ReadCap, Started, [Sample | Samples])
    end.

sample(Find, ReadCap, Started) ->
    Mailboxes = lists:filtermap(fun(Pid) -> mailbox(Pid, ReadCap) end, Find()),
    {mailbox_sample, erlang:monotonic_time(millisecond) - Started, Mailboxes}.

mailbox(Pid, ReadCap) ->
    case erlang:process_info(Pid, message_queue_len) of
        {message_queue_len, 0} -> false;
        {message_queue_len, Queued} when Queued > ReadCap -> {true, {mailbox, Pid, Queued, unread}};
        {message_queue_len, _Queued} ->
            case erlang:process_info(Pid, messages) of
                {messages, Messages} ->
                    {true, {mailbox, Pid, length(Messages), {hashes, [erlang:phash2(Message) || Message <- Messages]}}};
                undefined -> false
            end;
        undefined -> false
    end.
