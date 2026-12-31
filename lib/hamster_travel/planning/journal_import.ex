defmodule HamsterTravel.Planning.JournalImport do
  @moduledoc "One-time import of the illustrated edition. Existing volumes always win."
  import Ecto.Query

  alias HamsterTravel.Planning.{Journal, JournalArt, Trip}
  alias HamsterTravel.Repo

  @source "https://hamster-travel-dev-images.s3.eu-central-1.amazonaws.com/uploads/trips/journals"

  def import_edition(slug) do
    trip_id =
      Repo.one(
        from t in Trip,
          where:
            t.slug == ^slug and t.status == ^Trip.finished() and t.start_date == ^~D[2026-10-17] and
              t.duration == 14,
          select: t.id
      )

    if trip_id && !Repo.get(Journal, trip_id) do
      data =
        Application.app_dir(:hamster_travel, "priv/repo/seychelles.json")
        |> File.read!()
        |> Jason.decode!()

      for app <- [:req, :waffle, :ex_aws], do: {:ok, _} = Application.ensure_all_started(app)

      Enum.each(data["illustrations"], fn {_name, hash} ->
        bytes = read(hash)
        ^hash = :crypto.hash(:sha256, bytes) |> Base.encode16(case: :lower)

        case JournalArt.put(hash, bytes) do
          {:ok, _} -> :ok
          _ -> raise "Could not store journal illustration #{hash}"
        end
      end)

      Repo.insert!(
        %Journal{
          trip_id: trip_id,
          document: data["document"],
          illustrations: data["illustrations"]
        },
        on_conflict: :nothing
      )

      IO.puts(
        "Imported the Seychelles journal with #{map_size(data["illustrations"])} illustrations"
      )

      :imported
    else
      :skipped
    end
  end

  defp read(hash) do
    %{status: 200, body: bytes} =
      Req.get!("#{@source}/#{hash}/art.webp", redirect: false, decode_body: false)

    bytes
  end
end
