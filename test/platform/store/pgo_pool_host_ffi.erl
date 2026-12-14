-module(pgo_pool_host_ffi).
-export([start/0, add_holder/2, queued/1, exists/1, checkout/1, state_of/1, checkin/2,
         end_owner/1, send_deadline/2, answers/1]).

%% The Gleam side is test/platform/store/pgo_pool_host.gleam. A pool here is
%% `{Pid, Name, Queue}`: a process that runs pgo_pool's own `handle_info` on each message it
%% gets, as pgo_pool's gen_server does, with no connection and no database. Name is the atom
%% it is registered by, which `pgo_pool:checkout` looks it up by; Queue is the ETS table of
%% its queue. A holder is its ETS table. A checkout is `{PoolRef, State}` as `pgo_pool:checkout`
%% gives them.

%% A pool in the state `pgo_pool:init` gives, without its timers (the queue's poll and the
%% idle ping). It ends when the test process ends.
start() ->
    Test = self(),
    Pid = spawn(fun() ->
        Monitor = erlang:monitor(process, Test),
        Queue = ets:new(pgo_pool, [protected, ordered_set]),
        Now = erlang:monotonic_time(1000),
        Codel = #{target => 50, interval => 1000, delay => 0, slow => false,
                  next => Now, poll => undefined, idle_interval => 1000,
                  idle => undefined},
        Test ! {started, self(), Queue},
        host(Monitor, {busy, Queue, Codel})
    end),
    receive
        {started, Pid, Queue} ->
            Name = list_to_atom("pgo_pool_host_"
                                ++ integer_to_list(erlang:unique_integer([positive]))),
            true = register(Name, Pid),
            {Pid, Name, Queue}
    end.

host(Monitor, State) ->
    receive
        {synced, Test} ->
            Test ! {synced, self()},
            host(Monitor, State);
        {'DOWN', Monitor, process, _, _} ->
            ok;
        Message ->
            {noreply, State1} = pgo_pool:handle_info(Message, State),
            host(Monitor, State1)
    end.

%% A holder of a connection whose process is running, holding `Label` as its state.
%% `pgo_connection` makes one with `pgo_pool:update` and the pool queues it. Returns once the
%% pool has the holder.
add_holder({Pool, _Name, Queue}, Label) ->
    Test = self(),
    Connection = spawn(fun() ->
        TestDown = erlang:monitor(process, Test),
        Holder = pgo_pool:update(Pool, Queue, pgo_connection, Label),
        %% From the process that handed the holder over, so the pool has read the holder
        %% before it reads this.
        Pool ! {synced, Test},
        Test ! {holder, self(), Holder},
        receive
            stop -> ok;
            {'DOWN', TestDown, process, _, _} -> ok
        end
    end),
    receive {holder, Connection, Holder} -> ok end,
    receive {synced, Pool} -> ok end,
    await_later(erlang:monotonic_time(1000)),
    Holder.

%% Returns once the clock `pgo_pool` queues by has moved on, so two holders added one after
%% the other are queued in that order.
await_later(Then) ->
    case erlang:monotonic_time(1000) > Then of
        true -> ok;
        false -> await_later(Then)
    end.

%% The holders in the queue, oldest first.
queued({_Pool, _Name, Queue}) ->
    [Holder || {{_Time, Holder}} <- ets:tab2list(Queue)].

exists(Holder) ->
    ets:info(Holder) =/= undefined.

%% What a worker's `pgo_pool:checkout` gets from the pool: the holder first in the queue
%% that the pool hands out, with the state it holds.
checkout({_Pool, Name, _Queue}) ->
    {ok, PoolRef, State} = pgo_pool:checkout(Name, []),
    {PoolRef, State}.

state_of({_PoolRef, State}) ->
    State.

%% Hands the holder back as `pgo:query` does after a query, and returns once the pool has
%% read it.
checkin({Pool, _Name, _Queue}, {PoolRef, State}) ->
    ok = pgo_pool:checkin(PoolRef, State, []),
    Pool ! {synced, self()},
    receive {synced, Pool} -> nil end.

%% Ends the process that owns the holder's connection and returns once it is down.
end_owner(Holder) ->
    [{_Key, Owner, _Deadline, _Module, _State}] = ets:lookup(Holder, '__info__'),
    Monitor = erlang:monitor(process, Owner),
    Owner ! stop,
    receive {'DOWN', Monitor, process, Owner, _} -> nil end.

%% The message a checkout's deadline timer sends the pool when it runs out, as
%% `pgo_pool:checkout` starts it: `{timeout, Deadline, {Queue, Holder, Pid, Len}}`.
send_deadline({Pool, _Name, Queue}, Holder) ->
    Pool ! {timeout, make_ref(), {Queue, Holder, self(), 0}},
    nil.

%% Whether the pool process has read everything sent to it and is still running.
answers({Pool, _Name, _Queue}) ->
    Monitor = erlang:monitor(process, Pool),
    Pool ! {synced, self()},
    receive
        {synced, Pool} ->
            erlang:demonitor(Monitor, [flush]),
            true;
        {'DOWN', Monitor, process, Pool, _} ->
            false
    end.
