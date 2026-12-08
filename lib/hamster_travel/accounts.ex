defmodule HamsterTravel.Accounts do
  @moduledoc """
  The Accounts context.
  """

  use Boundary, deps: [HamsterTravel.{Geo, Repo, Utilities}], exports: [User, VisitedCity]

  import Ecto.Query, warn: false
  require Logger

  alias HamsterTravel.Repo

  alias HamsterTravel.Accounts.{User, UserAvatar, UserCover, UserToken, VisitedCity}
  alias HamsterTravel.Geo

  ## Database getters

  @doc """
  Gets a user by email.

  ## Examples

      iex> get_user_by_email("foo@example.com")
      %User{}

      iex> get_user_by_email("unknown@example.com")
      nil

  """
  def get_user_by_email(email) when is_binary(email) do
    Repo.get_by(User, email: email)
  end

  @doc """
  Gets a user by email and password.

  ## Examples

      iex> get_user_by_email_and_password("foo@example.com", "correct_password")
      %User{}

      iex> get_user_by_email_and_password("foo@example.com", "invalid_password")
      nil

  """
  def get_user_by_email_and_password(email, password)
      when is_binary(email) and is_binary(password) do
    user = Repo.get_by(User, email: email)
    if User.valid_password?(user, password), do: user
  end

  @doc """
  Gets a single user.

  Raises `Ecto.NoResultsError` if the User does not exist.

  ## Examples

      iex> get_user!(123)
      %User{}

      iex> get_user!(456)
      ** (Ecto.NoResultsError)

  """
  def get_user!(id), do: Repo.get!(User, id)

  ## User registration

  @doc """
  Registers a user.

  ## Examples

      iex> register_user(%{field: value})
      {:ok, %User{}}

      iex> register_user(%{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def register_user(attrs) do
    %User{}
    |> User.registration_changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking user changes.

  ## Examples

      iex> change_user_registration(user)
      %Ecto.Changeset{data: %User{}}

  """
  def change_user_registration(%User{} = user, attrs \\ %{}) do
    User.registration_changeset(user, attrs, hash_password: false)
  end

  ## Settings

  @doc """
  Returns an `%Ecto.Changeset{}` for changing the user email.

  ## Examples

      iex> change_user_email(user)
      %Ecto.Changeset{data: %User{}}

  """
  def change_user_email(user, attrs \\ %{}) do
    User.email_changeset(user, attrs)
  end

  @doc """
  Updates the user email.

  ## Examples

      iex> update_user_email(user, "valid password", %{email: ...})
      {:ok, %User{}}

      iex> update_user_email(user, "invalid password", %{email: ...})
      {:error, %Ecto.Changeset{}}

  """
  def update_user_email(user, password, attrs) do
    changeset =
      user
      |> User.email_changeset(attrs)
      |> User.validate_current_password(password)

    Repo.update(changeset)
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for changing general user settings.

  ## Examples

      iex> change_user_settings(user)
      %Ecto.Changeset{data: %User{}}

  """
  def change_user_settings(user, attrs \\ %{}) do
    User.settings_changeset(user, attrs)
  end

  @doc """
  Updates user general settings.
  """
  def update_user_settings(user, attrs) do
    user
    |> User.settings_changeset(attrs)
    |> Repo.update()
    |> case do
      {:ok, updated_user} ->
        {:ok, Repo.preload(updated_user, home_city: Geo.city_preloading_query())}

      {:error, changeset} ->
        {:error, changeset}
    end
  end

  @doc """
  Updates a user's preferred locale without requiring the other settings fields.
  """
  @spec update_user_locale(User.t(), String.t()) ::
          {:ok, User.t()} | {:error, Ecto.Changeset.t()}
  def update_user_locale(user, locale) do
    user
    |> User.locale_changeset(%{locale: locale})
    |> Repo.update()
  end

  @doc """
  Stores a user avatar and updates user avatar URL.

  Returns `{:ok, %User{}}` or `{:error, reason}`.
  """
  def update_user_avatar(%User{} = user, %Plug.Upload{} = upload) do
    case UserAvatar.store({upload, user}) do
      {:ok, file_name} ->
        avatar_url = UserAvatar.url({file_name, user}, :thumb)

        user
        |> Ecto.Changeset.change(
          avatar_url: "#{avatar_url}?v=#{System.system_time(:microsecond)}"
        )
        |> Repo.update()
        |> case do
          {:ok, updated_user} ->
            {:ok, user_preloading(updated_user)}

          {:error, changeset} = error ->
            Logger.error(
              "Failed to persist avatar URL: user_id=#{user.id} file=#{upload.filename} errors=#{inspect(changeset.errors)}"
            )

            error
        end

      {:error, reason} = error ->
        Logger.error(
          "Failed to store avatar in Waffle: user_id=#{user.id} file=#{upload.filename} content_type=#{upload.content_type} reason=#{inspect(reason)}"
        )

        error
    end
  end

  @doc """
  Removes a user avatar URL.
  """
  def remove_user_avatar(%User{} = user) do
    user
    |> Ecto.Changeset.change(avatar_url: nil)
    |> Repo.update()
    |> case do
      {:ok, updated_user} ->
        {:ok, user_preloading(updated_user)}

      {:error, changeset} ->
        {:error, changeset}
    end
  end

  @doc """
  Stores a user cover and updates user cover URL.

  Returns `{:ok, %User{}}` or `{:error, reason}`.
  """
  def update_user_cover(%User{} = user, %Plug.Upload{} = upload) do
    case UserCover.store({upload, user}) do
      {:ok, file_name} ->
        cover_url = UserCover.url({file_name, user}, :hero)

        user
        |> Ecto.Changeset.change(cover_url: "#{cover_url}?v=#{System.system_time(:microsecond)}")
        |> Repo.update()
        |> case do
          {:ok, updated_user} ->
            {:ok, user_preloading(updated_user)}

          {:error, changeset} = error ->
            Logger.error(
              "Failed to persist cover URL: user_id=#{user.id} file=#{upload.filename} errors=#{inspect(changeset.errors)}"
            )

            error
        end

      {:error, reason} = error ->
        Logger.error(
          "Failed to store cover in Waffle: user_id=#{user.id} file=#{upload.filename} content_type=#{upload.content_type} reason=#{inspect(reason)}"
        )

        error
    end
  end

  @doc """
  Removes a user cover URL.
  """
  def remove_user_cover(%User{} = user) do
    user
    |> Ecto.Changeset.change(cover_url: nil)
    |> Repo.update()
    |> case do
      {:ok, updated_user} ->
        {:ok, user_preloading(updated_user)}

      {:error, changeset} ->
        {:error, changeset}
    end
  end

  @doc """
  Returns manually added visited cities for a user.
  """
  @spec list_visited_cities(User.t()) :: [VisitedCity.t()]
  def list_visited_cities(%User{} = user) do
    Repo.all(
      from vc in VisitedCity, where: vc.user_id == ^user.id, order_by: [asc: vc.inserted_at]
    )
    |> visited_city_preloading()
  end

  @doc """
  Gets a single manually added visited city.
  """
  @spec get_visited_city(User.t(), pos_integer() | String.t()) :: VisitedCity.t() | nil
  def get_visited_city(%User{} = user, id) when is_binary(id) do
    case Integer.parse(id) do
      {int_id, ""} -> get_visited_city(user, int_id)
      _ -> nil
    end
  end

  def get_visited_city(%User{} = user, id) when is_integer(id) do
    from(vc in VisitedCity, where: vc.user_id == ^user.id and vc.id == ^id)
    |> Repo.one()
    |> visited_city_preloading()
  end

  @doc """
  Creates a manually added visited city for a user.
  """
  @spec create_visited_city(User.t(), map()) ::
          {:ok, VisitedCity.t()} | {:error, Ecto.Changeset.t()}
  def create_visited_city(%User{} = user, attrs \\ %{}) do
    %VisitedCity{user_id: user.id}
    |> VisitedCity.changeset(attrs)
    |> Repo.insert()
    |> preload_visited_city_after_db_call()
  end

  @doc """
  Updates a manually added visited city.
  """
  @spec update_visited_city(VisitedCity.t(), map()) ::
          {:ok, VisitedCity.t()} | {:error, Ecto.Changeset.t()}
  def update_visited_city(%VisitedCity{} = visited_city, attrs) do
    visited_city
    |> VisitedCity.changeset(attrs)
    |> Repo.update()
    |> preload_visited_city_after_db_call()
  end

  @doc """
  Returns a changeset for a manually added visited city.
  """
  @spec change_visited_city(VisitedCity.t(), map()) :: Ecto.Changeset.t()
  def change_visited_city(%VisitedCity{} = visited_city, attrs \\ %{}) do
    VisitedCity.changeset(visited_city, attrs)
  end

  @doc """
  Deletes a manually added visited city.
  """
  @spec delete_visited_city(VisitedCity.t()) ::
          {:ok, VisitedCity.t()} | {:error, Ecto.Changeset.t()}
  def delete_visited_city(%VisitedCity{} = visited_city) do
    Repo.delete(visited_city)
  end

  @doc """
  Deletes a manually added visited city owned by a user.
  """
  @spec delete_visited_city(User.t(), pos_integer() | String.t()) ::
          {:ok, VisitedCity.t()} | {:error, :not_found}
  def delete_visited_city(%User{} = user, id) do
    case get_visited_city(user, id) do
      %VisitedCity{} = visited_city -> delete_visited_city(visited_city)
      nil -> {:error, :not_found}
    end
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for changing the user password.

  ## Examples

      iex> change_user_password(user)
      %Ecto.Changeset{data: %User{}}

  """
  def change_user_password(user, attrs \\ %{}) do
    User.password_changeset(user, attrs, hash_password: false)
  end

  @doc """
  Updates the user password.

  ## Examples

      iex> update_user_password(user, "valid password", %{password: ...})
      {:ok, %User{}}

      iex> update_user_password(user, "invalid password", %{password: ...})
      {:error, %Ecto.Changeset{}}

  """
  def update_user_password(user, password, attrs) do
    changeset =
      user
      |> User.password_changeset(attrs)
      |> User.validate_current_password(password)

    Ecto.Multi.new()
    |> Ecto.Multi.update(:user, changeset)
    |> Ecto.Multi.delete_all(:tokens, UserToken.user_and_contexts_query(user, :all))
    |> Repo.transaction()
    |> case do
      {:ok, %{user: user}} -> {:ok, user}
      {:error, :user, changeset, _} -> {:error, changeset}
    end
  end

  ## Session

  @doc """
  Generates a session token.
  """
  def generate_user_session_token(user) do
    {token, user_token} = UserToken.build_session_token(user)
    Repo.insert!(user_token)
    token
  end

  @doc """
  Gets the user with the given signed token.
  """
  def get_user_by_session_token(token) do
    {:ok, query} = UserToken.verify_session_token_query(token)

    query
    |> Repo.one()
    |> user_preloading()
  end

  @doc """
  Deletes the signed token with the given context.
  """
  def delete_user_session_token(token) do
    Repo.delete_all(UserToken.token_and_context_query(token, "session"))
    :ok
  end

  @doc """
  Gets the user by reset password token.

  ## Examples

      iex> get_user_by_reset_password_token("validtoken")
      %User{}

      iex> get_user_by_reset_password_token("invalidtoken")
      nil

  """
  def get_user_by_reset_password_token(token) do
    with {:ok, query} <- UserToken.verify_email_token_query(token, "reset_password"),
         %User{} = user <- Repo.one(query) do
      user
    else
      _ -> nil
    end
  end

  @doc """
  Resets the user password.

  ## Examples

      iex> reset_user_password(user, %{password: "new long password", password_confirmation: "new long password"})
      {:ok, %User{}}

      iex> reset_user_password(user, %{password: "valid", password_confirmation: "not the same"})
      {:error, %Ecto.Changeset{}}

  """
  def reset_user_password(user, attrs) do
    Ecto.Multi.new()
    |> Ecto.Multi.update(:user, User.password_changeset(user, attrs))
    |> Ecto.Multi.delete_all(:tokens, UserToken.user_and_contexts_query(user, :all))
    |> Repo.transaction()
    |> case do
      {:ok, %{user: user}} -> {:ok, user}
      {:error, :user, changeset, _} -> {:error, changeset}
    end
  end

  def count_users do
    users_count = Repo.aggregate(User, :count, :id)
    :telemetry.execute([:hamster_travel, :accounts, :users], %{count: users_count})
    users_count
  end

  @doc "Locks a user until the caller's current transaction completes."
  @spec lock_user!(User.t()) :: User.t()
  def lock_user!(%User{id: id}),
    do: Repo.one!(from u in User, where: u.id == ^id, lock: "FOR UPDATE")

  @spec list_users_by_ids([Ecto.UUID.t()]) :: [User.t()]
  def list_users_by_ids(ids) do
    Repo.all(
      from u in User,
        where: u.id in ^ids,
        order_by: [asc: fragment("LOWER(?)", u.name), asc: u.inserted_at]
    )
  end

  @spec avatar_versions() :: [atom()]
  defdelegate avatar_versions(), to: UserAvatar, as: :__versions

  @spec avatar_url(term(), atom()) :: String.t() | nil
  defdelegate avatar_url(file_and_scope, version), to: UserAvatar, as: :url

  @spec store_avatar(term()) :: {:ok, String.t()} | {:error, term()}
  defdelegate store_avatar(file_and_scope), to: UserAvatar, as: :store

  @spec delete_avatar(term()) :: :ok | {:error, term()}
  defdelegate delete_avatar(file_and_scope), to: UserAvatar, as: :delete
  @spec preload_user(User.t()) :: User.t()
  def preload_user(user), do: Repo.preload(user, :friendships, force: true)

  defp preload_visited_city_after_db_call({:ok, %VisitedCity{} = visited_city}) do
    {:ok, visited_city_preloading(visited_city)}
  end

  defp preload_visited_city_after_db_call(error), do: error

  defp visited_city_preloading(nil), do: nil

  defp visited_city_preloading(records),
    do: Repo.preload(records, city: Geo.city_preloading_query())

  defp user_preloading(user) do
    Repo.preload(user, friendships: [], home_city: Geo.city_preloading_query())
  end
end
