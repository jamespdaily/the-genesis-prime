-module(pgo_pool_host_ffi).
-export([start/0, add_holder/3, queued/1, exists/1, checkout/1, state_of/1, checkin/2,
         end_owner/1]).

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
        {held, Test} ->
            Test ! {held, self()},
            host(Monitor, State);
        {read, Test} ->
            Test ! {read, self()},
            host(Monitor, State);
        {'DOWN', Monitor, process, _, _} ->
            ok;
        Message ->
            {noreply, State1} = pgo_pool:handle_info(Message, State),
            host(Monitor, State1)
    end.

%% A holder of a connection whose process is `alive` or `ended`, holding `Label` as its
%% state. `pgo_connection` makes one with `pgo_pool:update` and the pool queues it. Returns
%% once the pool has the holder and, for an ended owner, the owner is down.
add_holder({Pool, _Name, Queue}, Owner, Label) ->
    Test = self(),
    Connection = spawn(fun() ->
        TestDown = erlang:monitor(process, Test),
        Holder = pgo_pool:update(Pool, Queue, pgo_connection, Label),
        %% From the process that handed the holder over, so the pool has read the holder
        %% before it reads this.
        Pool ! {held, Test},
        Test ! {holder, self(), Holder},
        case Owner of
            alive ->
                receive
                    stop -> ok;
                    {'DOWN', TestDown, process, _, _} -> ok
                end;
            ended ->
                ok
        end
    end),
    Monitor = erlang:monitor(process, Connection),
    receive {holder, Connection, Holder} -> ok end,
    receive {held, Pool} -> ok end,
    case Owner of
        alive -> erlang:demonitor(Monitor, [flush]);
        ended -> receive {'DOWN', Monitor, process, Connection, _} -> ok end
    end,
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
    Pool ! {read, self()},
    receive {read, Pool} -> nil end.

%% Ends the process that owns the holder's connection and returns once it is down.
end_owner(Holder) ->
    [{_Key, Owner, _Deadline, _Module, _State}] = ets:lookup(Holder, '__info__'),
    Monitor = erlang:monitor(process, Owner),
    Owner ! stop,
    receive {'DOWN', Monitor, process, Owner, _} -> nil end.
