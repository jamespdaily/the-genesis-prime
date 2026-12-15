-module(server_tree_ffi).
-export([processes/1, pool_processes/1, registered_pid/1]).

%% Every process under the supervisor `Root` (not `Root`): the supervisors and
%% the workers they run, found by reading `supervisor:which_children/1` of each
%% child that runs a supervisor's code (OTP's `supervisor`, or Ranch's
%% `ranch_conns_sup`, which answers `which_children` itself). A child the
%% parent declares a supervisor that runs other code is not asked: pog's pool is
%% declared one, and `which_children` crashes it. Each is the pid, its
%% supervisor's pid and the first call it ran, as `module:function` text. A
%% supervisor that is gone while the walk reads it has no children, and a child that
%% is gone is left out. Each is the pid, its supervisor's pid, the first call it ran
%% as `module:function` text, its child id as text and its registered name as text
%% (empty when it has none): the call alone names no Gleam actor.
-spec processes(pid()) -> [{pid(), pid(), binary(), binary(), binary()}].
processes(Root) ->
    walk(Root, []).

%% The supervisors a pool started and the processes under them: pog's pool is a `pgo_pool`
%% gen_server, which `which_children` crashes, and it starts its `pgo_pool_sup` from its own
%% init, so that is a process linked to the pool whose parent (first of its `$ancestors`) is the
%% pool, by pid or by the name it is registered as. The processes are the ones `processes`
%% gives, each with the pool as its supervisor; the child id of those linked to the pool is
%% empty, since the pool is no supervisor and has none.
-spec pool_processes(pid()) -> [{pid(), pid(), binary(), binary(), binary()}].
pool_processes(Pool) ->
    Parents = [Pool | [Name || {registered_name, Name} <- [process_info(Pool, registered_name)]]],
    {links, Links} = process_info(Pool, links),
    lists:foldl(
      fun(Linked, Found) when is_pid(Linked) ->
              case {started_as(Linked), parent(Linked)} of
                  {<<"supervisor:", _/binary>> = Started, Parent} ->
                      case lists:member(Parent, Parents) of
                          true ->
                              walk(Linked, [{Linked, Pool, Started, <<>>, registered(Linked)} | Found]);
                          false -> Found
                      end;
                  _ -> Found
              end;
         (_Port, Found) -> Found
      end,
      [],
      Links).

%% The process registered under the name `Name` (text), as the Gleam `Result`; a name that is no
%% atom of this node is registered by no process.
-spec registered_pid(binary()) -> {ok, pid()} | {error, nil}.
registered_pid(Name) ->
    try whereis(binary_to_existing_atom(Name)) of
        Pid when is_pid(Pid) -> {ok, Pid};
        undefined -> {error, nil}
    catch
        error:badarg -> {error, nil}
    end.

parent(Pid) ->
    case process_info(Pid, dictionary) of
        {dictionary, Dictionary} ->
            case proplists:get_value('$ancestors', Dictionary) of
                [Parent | _] -> Parent;
                _ -> none
            end;
        undefined -> none
    end.

walk(Supervisor, Seen) ->
    lists:foldl(
      fun({Id, Child, Type, _Modules}, Found) when is_pid(Child) ->
              case started_as(Child) of
                  <<"gone:gone">> -> Found;
                  Started ->
                      Here = [{Child, Supervisor, Started, text(Id), registered(Child)} | Found],
                      case {Type, binary:split(Started, <<":">>)} of
                          {supervisor, [<<"supervisor">>, _]} -> walk(Child, Here);
                          {supervisor, [<<"ranch_conns_sup">>, _]} -> walk(Child, Here);
                          _ -> Here
                      end
              end;
         (_Gone, Found) -> Found
      end,
      Seen,
      children(Supervisor)).

children(Supervisor) ->
    try supervisor:which_children(Supervisor) of
        Children -> Children
    catch
        exit:_ -> []
    end.

text(Term) -> iolist_to_binary(io_lib:format("~tp", [Term])).

registered(Pid) ->
    case process_info(Pid, registered_name) of
        {registered_name, Name} -> atom_to_binary(Name);
        _ -> <<>>
    end.

started_as(Pid) ->
    {Module, Function} =
        case proc_lib:initial_call(Pid) of
            {M, F, _} -> {M, F};
            false ->
                case process_info(Pid, initial_call) of
                    {initial_call, {M, F, _}} -> {M, F};
                    undefined -> {gone, gone}
                end
        end,
    iolist_to_binary(io_lib:format("~s:~s", [Module, Function])).
