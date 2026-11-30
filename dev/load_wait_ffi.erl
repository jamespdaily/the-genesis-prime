%% What the wait load run needs of the runtime and no Gleam library exposes
%% (genesis_prime/load_wait, genesis_prime/load_queue): the messages waiting in each of a set
%% of processes, sampled by a process of its own in the server's node.
%%
%% The sampler takes a sample at once and then each EveryMs. A sample counts the processes the
%% finder found and lists each that has a queue, with its length and, when the length is at most
%% ReadCap, the hash of each
%% message in the order it waits: copying a longer queue out would cost its process more than
%% the instrument may, so such a queue is listed as unread. Nothing is traced, so the sampler
%% adds only its own process_info calls to the processes it reads.
-module(load_wait_ffi).
-export([start_mailboxes/3, stop_mailboxes/0]).

-define(ANSWER_MS, 30000).

%% Runs in the node of the processes: starts sampling the processes the fun Find lists.
start_mailboxes(Find, EveryMs, ReadCap) ->
    Started = erlang:monotonic_time(millisecond),
    Sampler = spawn(fun() -> sampling(Find, EveryMs, ReadCap, Started, []) end),
    persistent_term:put(load_wait_sampler, Sampler),
    nil.

%% Stops the sampler and gives its samples, the first first, as
%% {mailbox_sample, ms since the start, processes found, [{mailbox, Pid, Queued, {hashes, Hashes} | unread}]}.
%% A sampler whose finder failed gives no samples: stopping it raises the finder's failure.
stop_mailboxes() ->
    Sampler = persistent_term:get(load_wait_sampler),
    Sampler ! {stop, self()},
    receive
        {sampled, Samples} -> Samples;
        {sample_failed, Failure} ->
            Text = iolist_to_binary(io_lib:format("the mailbox sampler failed: ~0p", [Failure])),
            erlang:error(#{message => Text})
    after ?ANSWER_MS -> error(the_sampler_did_not_answer)
    end.

sampling(Find, EveryMs, ReadCap, Started, Samples) ->
    try sample(Find, ReadCap, Started) of
        Sample ->
            receive
                {stop, From} -> From ! {sampled, lists:reverse([Sample | Samples])}
            after EveryMs ->
                sampling(Find, EveryMs, ReadCap, Started, [Sample | Samples])
            end
    catch Class:Reason:Stack ->
        receive {stop, From} -> From ! {sample_failed, {Class, Reason, Stack}} end
    end.

sample(Find, ReadCap, Started) ->
    Pids = Find(),
    Mailboxes = lists:filtermap(fun(Pid) -> mailbox(Pid, ReadCap) end, Pids),
    {mailbox_sample, erlang:monotonic_time(millisecond) - Started, length(Pids), Mailboxes}.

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
