-module(server_tree_ffi).
-export([processes/1]).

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
