defmodule HamsterTravel.Repo do
  use Boundary, top_level?: true

  use Ecto.Repo,
    otp_app: :hamster_travel,
    adapter: Ecto.Adapters.Postgres

  @doc "Runs a callback under a session advisory lock on a checked-out connection."
  @spec with_advisory_lock(integer(), (-> result)) :: result | {:error, :already_running}
        when result: term()
  def with_advisory_lock(key, fun) do
    checkout(
      fn ->
        case query!("SELECT pg_try_advisory_lock($1)", [key]).rows do
          [[true]] ->
            try do
              fun.()
            after
              query!("SELECT pg_advisory_unlock($1)", [key])
            end

          [[false]] ->
            {:error, :already_running}
        end
      end,
      timeout: :infinity
    )
  end
end
