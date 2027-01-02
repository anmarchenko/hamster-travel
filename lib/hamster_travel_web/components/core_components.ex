defmodule HamsterTravelWeb.CoreComponents do
  @moduledoc """
  Provides core UI components.

  At the first glance, this module may seem daunting, but its goal is
  to provide some core building blocks in your application, such modals,
  tables, and forms. The components are mostly markup and well documented
  with doc strings and declarative assigns. You may customize and style
  them in any way you want, based on your application growth and needs.

  The default components use Tailwind CSS, a utility-first CSS framework.
  See the [Tailwind CSS documentation](https://tailwindcss.com) to learn
  how to customize them or feel free to swap in another framework altogether.

  Icons are provided by [heroicons](https://heroicons.com). See `icon/1` for usage.
  """
  use Phoenix.Component, global_prefixes: ~w(x- data-)
  use HamsterTravelWeb, :verified_routes

  import PetalComponents.Icon
  import PetalComponents.Field
  import PetalComponents.Form
  import PetalComponents.Button
  import PetalComponents.Avatar

  use Gettext, backend: HamsterTravel.Utilities.Gettext

  alias HamsterTravel.Accounts.User
  alias HamsterTravelWeb.Cldr
  alias Phoenix.LiveView.JS

  def plans_nav_item, do: :plans
  def drafts_nav_item, do: :drafts
  def backpacks_nav_item, do: :backpacks
  def atlas_nav_item, do: :atlas
  def home_nav_item, do: :home

  def trip_url(slug, action \\ :show, return_to \\ nil)
  def trip_url(slug, :show, return_to), do: trip_path(slug, nil, return_to)

  def trip_url(slug, :edit, return_to),
    do: ~p"/trips/#{slug}/edit?#{query_params(return_to: return_to)}"

  def trip_url(slug, :itinerary, return_to), do: trip_path(slug, "itinerary", return_to)
  def trip_url(slug, :activities, return_to), do: trip_path(slug, "activities", return_to)
  def trip_url(slug, :budget, return_to), do: trip_path(slug, "budget", return_to)
  def trip_url(slug, :notes, return_to), do: trip_path(slug, "notes", return_to)
  def trip_url(slug, :export_pdf, _return_to), do: ~p"/trips/#{slug}/export.pdf"

  def trip_url(id, :copy, return_to),
    do: ~p"/trips/new?#{query_params(copy: id, return_to: return_to)}"

  def trip_url(slug, _action, _return_to), do: trip_url(slug)

  def plans_url, do: ~p"/plans"

  def backpack_url(slug), do: ~p"/backpacks/#{slug}"
  def backpack_url(slug, :show), do: backpack_url(slug)
  def backpack_url(slug, :edit), do: ~p"/backpacks/#{slug}/edit"
  def backpack_url(id, :copy), do: ~p"/backpacks/new?copy=#{id}"

  def backpacks_url, do: ~p"/backpacks"

  def placeholder_image(id) when is_binary(id) do
    id
    |> :erlang.phash2()
    |> rem(9)
    |> placeholder_image_url()
  end

  def placeholder_image(id) when is_integer(id) do
    id
    |> rem(9)
    |> placeholder_image_url()
  end

  def build_class(classes) do
    classes
    |> Enum.filter(fn class -> class != nil && class != "" end)
    |> Enum.uniq()
    |> Enum.join(" ")
  end

  def query_params(params) do
    Enum.reject(params, fn {_key, value} -> is_nil(value) or value == "" end)
  end

  @doc """
  Renders a user's avatar linked to their profile.
  """
  attr(:user, User, required: true)
  attr(:size, :string, default: "xs")
  attr(:class, :string, default: nil)

  def user_avatar(assigns) do
    ~H"""
    <.link
      navigate={~p"/profiles/#{@user.id}"}
      aria-label={@user.name}
      title={@user.name}
      class="inline-flex rounded-full focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-indigo-500"
    >
      <.avatar
        size={@size}
        src={@user.avatar_url}
        name={@user.name}
        random_color
        class={@class}
      />
    </.link>
    """
  end

  defp trip_path(slug, tab, return_to) do
    ~p"/trips/#{slug}?#{query_params(tab: tab, return_to: return_to)}"
  end

  @doc """
  Renders a modal.

  ## Examples

    <.modal id="confirm-modal">
      This is a modal.
    </.modal>

  JS commands may be passed to the `:on_cancel` to configure
  the closing/cancel event, for example:

    <.modal id="confirm" on_cancel={JS.navigate(~p"/posts")}>
      This is another modal.
    </.modal>

  """
  attr(:id, :string, required: true)
  attr(:show, :boolean, default: false)
  attr(:on_cancel, JS, default: %JS{})
  attr(:max_width_class, :string, default: "max-w-3xl")
  attr(:padding_class, :string, default: "p-14")
  slot(:inner_block, required: true)

  def modal(assigns) do
    ~H"""
    <div
      id={@id}
      phx-mounted={@show && show_modal(@id)}
      phx-remove={hide_modal(@id)}
      data-cancel={JS.exec(@on_cancel, "phx-remove")}
      data-offline-lock
      class="relative z-50 hidden"
    >
      <div
        id={"#{@id}-bg"}
        class="fixed inset-0 bg-zinc-50/90 transition-opacity dark:bg-zinc-950/85"
        aria-hidden="true"
      />
      <div
        class="fixed inset-0 overflow-y-auto"
        aria-labelledby={"#{@id}-title"}
        aria-describedby={"#{@id}-description"}
        role="dialog"
        aria-modal="true"
        tabindex="0"
      >
        <div class="flex min-h-full items-center justify-center">
          <div class={["w-full p-4 sm:p-6 lg:py-8", @max_width_class]}>
            <.focus_wrap
              id={"#{@id}-container"}
              phx-window-keydown={JS.exec("data-cancel", to: "##{@id}")}
              phx-key="escape"
              phx-click-away={JS.exec("data-cancel", to: "##{@id}")}
              class={[
                "relative hidden rounded-2xl bg-white text-zinc-900 shadow-lg ring-1 ring-zinc-700/10 transition dark:bg-zinc-900 dark:text-zinc-100 dark:ring-zinc-100/10 dark:shadow-black/40",
                @padding_class
              ]}
            >
              <div class="absolute top-6 right-5">
                <button
                  phx-click={JS.exec("data-cancel", to: "##{@id}")}
                  type="button"
                  class="-m-2 flex-none rounded-md p-2 text-zinc-500 transition hover:bg-zinc-100 hover:text-zinc-700 dark:text-zinc-400 dark:hover:bg-zinc-800 dark:hover:text-zinc-200"
                  aria-label={gettext("close")}
                >
                  <.icon name="hero-x-mark-solid" class="h-5 w-5" />
                </button>
              </div>
              <div id={"#{@id}-content"}>
                {render_slot(@inner_block)}
              </div>
            </.focus_wrap>
          </div>
        </div>
      </div>
    </div>
    """
  end

  @doc """
  Renders an error flash notice.

   ## Examples

       <.flash flash={@flash} />
  """
  attr(:id, :string, default: "flash", doc: "the optional id of flash container")
  attr(:flash, :map, default: %{}, doc: "the map of flash messages to display")
  attr(:title, :string, default: nil)
  attr(:rest, :global, doc: "the arbitrary HTML attributes to add to the flash container")

  slot(:inner_block, doc: "the optional inner block that renders the flash message")

  def flash(assigns) do
    ~H"""
    <div
      :if={msg = render_slot(@inner_block) || Phoenix.Flash.get(@flash, :error)}
      id={@id}
      phx-click={JS.push("lv:clear-flash", value: %{key: :error}) |> hide("##{@id}")}
      role="alert"
      class="fixed top-2 right-2 w-[calc(100%-1rem)] max-w-80 sm:max-w-96 z-50 rounded-lg p-3 ring-1 bg-rose-50 text-rose-900 shadow-md ring-rose-500 fill-rose-900"
      {@rest}
    >
      <p :if={@title} class="flex items-center gap-1.5 text-sm font-semibold leading-6">
        <.icon name="hero-exclamation-circle" class="h-4 w-4" />
        {@title}
      </p>
      <p class="mt-2 text-sm leading-5">{msg}</p>
      <button type="button" class="group absolute top-1 right-1 p-2" aria-label={gettext("close")}>
        <.icon name="hero-x-mark-solid" class="h-5 w-5 opacity-40 group-hover:opacity-70" />
      </button>
    </div>
    """
  end

  @doc """
  Shows the flash group with standard titles and content.

   ## Examples

       <.flash_group flash={@flash} />
  """
  attr(:flash, :map, required: true, doc: "the map of flash messages")

  def flash_group(assigns) do
    ~H"""
    <.flash title={gettext("Error!")} flash={@flash} />
    <div
      id="app-notification"
      phx-update="ignore"
      role="status"
      aria-atomic="true"
      class="pointer-events-none fixed inset-x-3 top-[max(0.75rem,env(safe-area-inset-top))] z-[60] flex justify-end"
    >
      <span class="max-w-full rounded-lg bg-zinc-900 px-4 py-2.5 text-sm font-medium text-white shadow-lg empty:hidden dark:bg-zinc-100 dark:text-zinc-900"></span>
    </div>
    <div
      id="disconnected"
      data-offline-notice
      data-connection-state="connecting"
      role="status"
      aria-live="polite"
      class="sticky top-0 z-50 w-full border-b border-amber-300 bg-amber-50 px-4 py-3 text-center text-sm font-medium text-amber-900 shadow-xs dark:border-amber-700 dark:bg-amber-950 dark:text-amber-100"
    >
      <span data-connection-message="connecting">{gettext(
        "Connecting to the app. Editing is temporarily unavailable."
      )}</span>
      <span data-connection-message="unavailable" hidden>
        {gettext("Connection to the app is unavailable. Editing is temporarily unavailable.")}
      </span>
      <span data-connection-message="offline" hidden>
        {gettext("You are offline at the moment, the app is in readonly mode")}
      </span>
      <span data-connection-message="failed" hidden>
        {gettext("Connection failed after two attempts. Please retry.")}
      </span>
      <button
        type="button"
        data-connection-retry
        class="ml-2 rounded-sm border border-current px-2 py-1 font-semibold"
        hidden
      >
        {gettext("Retry")}
      </button>
    </div>
    """
  end

  @doc ~S"""
  Renders a table with generic styling.

   ## Examples

       <.table id="users" rows={@users}>
        <:col :let={user} label="id"><%= user.id %></:col>
        <:col :let={user} label="username"><%= user.username %></:col>
      </.table>
  """
  attr(:id, :string, required: true)
  attr(:rows, :list, required: true)
  attr(:row_id, :any, default: nil, doc: "the function for generating the row id")
  attr(:row_click, :any, default: nil, doc: "the function for handling phx-click on each row")

  attr(:row_item, :any,
    default: &Function.identity/1,
    doc: "the function for mapping each row before calling the :col and :action slots"
  )

  slot :col, required: true do
    attr(:label, :string)
  end

  slot(:action, doc: "the slot for showing user actions in the last table column")

  def table(assigns) do
    assigns =
      with %{rows: %Phoenix.LiveView.LiveStream{}} <- assigns do
        assign(assigns, row_id: assigns.row_id || fn {id, _item} -> id end)
      end

    ~H"""
    <div class="overflow-y-auto px-4 sm:overflow-visible sm:px-0">
      <table class="w-160 mt-11 sm:w-full">
        <thead class="text-sm text-left leading-6 text-zinc-500">
          <tr>
            <th :for={col <- @col} class="p-0 pr-6 pb-4 font-normal">{col[:label]}</th>
            <th class="relative p-0 pb-4"><span class="sr-only">{gettext("Actions")}</span></th>
          </tr>
        </thead>
        <tbody
          id={@id}
          phx-update={match?(%Phoenix.LiveView.LiveStream{}, @rows) && "stream"}
          class="relative divide-y divide-zinc-100 border-t border-zinc-200 text-sm leading-6 text-zinc-700"
        >
          <tr :for={row <- @rows} id={@row_id && @row_id.(row)} class="group hover:bg-zinc-50">
            <td
              :for={{col, i} <- Enum.with_index(@col)}
              phx-click={@row_click && @row_click.(row)}
              class={["relative p-0", @row_click && "hover:cursor-pointer"]}
            >
              <div class="block py-4 pr-6">
                <span class="absolute -inset-y-px right-0 -left-4 group-hover:bg-zinc-50 sm:rounded-l-xl" />
                <span class={["relative", i == 0 && "font-semibold text-zinc-900"]}>
                  {render_slot(col, @row_item.(row))}
                </span>
              </div>
            </td>
            <td :if={@action != []} class="relative w-14 p-0">
              <div class="relative whitespace-nowrap py-4 text-right text-sm font-medium">
                <span class="absolute -inset-y-px -right-4 left-0 group-hover:bg-zinc-50 sm:rounded-r-xl" />
                <span
                  :for={action <- @action}
                  class="relative ml-4 font-semibold leading-6 text-zinc-900 hover:text-zinc-700"
                >
                  {render_slot(action, @row_item.(row))}
                </span>
              </div>
            </td>
          </tr>
        </tbody>
      </table>
    </div>
    """
  end

  @doc """
  Renders a data list.

   ## Examples

       <.list>
        <:item title="Title"><%= @post.title %></:item>
        <:item title="Views"><%= @post.views %></:item>
      </.list>
  """
  slot :item, required: true do
    attr(:title, :string, required: true)
  end

  def list(assigns) do
    ~H"""
    <div class="mt-14">
      <dl class="-my-4 divide-y divide-zinc-100">
        <div :for={item <- @item} class="flex gap-4 py-4 text-sm leading-6 sm:gap-8">
          <dt class="w-1/4 flex-none text-zinc-500">{item.title}</dt>
          <dd class="text-zinc-700">{render_slot(item)}</dd>
        </div>
      </dl>
    </div>
    """
  end

  attr(:wide, :boolean, default: false)
  attr(:full, :boolean, default: false)
  attr(:nomargin, :boolean, default: false)
  attr(:class, :string, default: nil)
  attr(:rest, :global)

  slot(:inner_block, required: true)

  def container(assigns) do
    ~H"""
    <section
      class={
        build_class([
          "mx-auto max-w-screen-md lg:max-w-screen-lg xl:max-w-screen-lg",
          container_margins(assigns),
          container_width(assigns),
          @class
        ])
      }
      {@rest}
    >
      {render_slot(@inner_block)}
    </section>
    """
  end

  defp container_margins(%{nomargin: true}), do: ""
  defp container_margins(_), do: "p-6 mt-6"

  defp container_width(%{wide: true}), do: "2xl:max-w-screen-2xl"
  defp container_width(%{full: true}), do: "xl:max-w-screen-xl"
  defp container_width(_), do: "2xl:max-w-screen-xl"

  slot(:inner_block, required: true)

  def form_container(assigns) do
    ~H"""
    <div class="flex min-h-full items-center justify-center py-12 px-4 sm:px-6 lg:px-8">
      <div class="w-full max-w-md space-y-8">
        {render_slot(@inner_block)}
      </div>
    </div>
    """
  end

  attr(:icon, :string, required: true)
  attr(:label, :string, required: true)
  attr(:class, :string, default: nil)

  def section_header(assigns) do
    ~H"""
    <div class={
      build_class([
        "border-t border-zinc-200/70 dark:border-zinc-700/70 pt-2 mt-3",
        @class
      ])
    }>
      <div class="text-xs font-semibold uppercase tracking-wide text-zinc-500">
        <.inline class="gap-1">
          <.icon name={@icon} class="h-4 w-4" />
          {@label}
        </.inline>
      </div>
    </div>
    """
  end

  attr(:id, :string, default: nil)
  attr(:class, :string, default: nil)
  attr(:hover, :boolean, default: true)

  slot(:inner_block, required: true)

  def card(assigns) do
    hover_class =
      if assigns.hover do
        "hover:shadow-lg hover:bg-white hover:dark:bg-zinc-800"
      else
        ""
      end

    assigns = assign(assigns, :hover_class, hover_class)

    ~H"""
    <div
      id={@id}
      class={
        build_class([
          "flex flex-row bg-zinc-50 dark:bg-zinc-900 dark:border dark:border-zinc-600 shadow-md rounded-lg",
          @hover_class,
          @class
        ])
      }
    >
      {render_slot(@inner_block)}
    </div>
    """
  end

  attr(:label, :string, required: true)
  attr(:icon, :string, required: true)
  attr(:class, :string, default: "w-5 h-5")
  attr(:rest, :global)

  def icon_text(assigns) do
    ~H"""
    <.icon name={@icon} class={@class} {@rest} />
    <span class="hidden sm:inline ml-2">
      {@label}
    </span>
    """
  end

  @doc """
  Renders edit/delete icon buttons with shared styling.
  """
  attr :edit_target, :any, required: true
  attr :delete_target, :any, default: nil
  attr :edit_event, :string, default: "edit"
  attr :delete_event, :string, default: "delete"
  attr :delete_confirm, :string, default: nil
  attr :show_delete, :boolean, default: true
  attr :class, :string, default: nil
  attr :edit_label, :string, default: nil
  attr :delete_label, :string, default: nil
  slot :before_edit

  def edit_delete_buttons(assigns) do
    assigns =
      assigns
      |> assign(:delete_target, assigns.delete_target || assigns.edit_target)
      |> assign(:edit_label, assigns.edit_label || gettext("Edit"))
      |> assign(:delete_label, assigns.delete_label || gettext("Delete"))

    ~H"""
    <div class={build_class(["flex items-center gap-1 shrink-0", @class])}>
      {render_slot(@before_edit)}
      <.icon_button
        size="xs"
        phx-click={@edit_event}
        phx-target={@edit_target}
        aria-label={@edit_label}
        title={@edit_label}
        class="!h-5 !w-5 !p-0 min-h-0 bg-transparent hover:bg-transparent text-slate-500 dark:text-slate-400 hover:text-zinc-900 dark:hover:text-zinc-100"
      >
        <.icon name="hero-pencil" class="w-4 h-4" />
      </.icon_button>
      <.icon_button
        :if={@show_delete}
        size="xs"
        phx-click={@delete_event}
        phx-target={@delete_target}
        data-confirm={@delete_confirm}
        aria-label={@delete_label}
        title={@delete_label}
        class="!h-5 !w-5 !p-0 min-h-0 bg-transparent hover:bg-transparent text-slate-500 dark:text-slate-400 hover:text-zinc-900 dark:hover:text-zinc-100"
      >
        <.icon name="hero-trash" class="w-4 h-4" />
      </.icon_button>
    </div>
    """
  end

  attr(:href, :string, required: true)
  attr(:method, :string, default: "get")
  attr(:class, :string, default: "")
  attr(:rest, :global, include: ~w(target rel))

  slot(:inner_block, required: true)

  def ht_link(assigns) do
    ~H"""
    <.link
      href={@href}
      class={"underline text-indigo-500 hover:text-indigo-900 dark:text-indigo-300 dark:hover:text-indigo-100 #{@class}"}
      method={@method}
      {@rest}
    >
      {render_slot(@inner_block)}
    </.link>
    """
  end

  attr(:link, :string)
  attr(:class, :string, default: "")

  def external_link(%{link: nil} = assigns) do
    ~H"""
    """
  end

  def external_link(assigns) do
    ~H"""
    <.ht_link href={@link} class={@class} target="_blank" rel="noopener noreferrer">
      {URI.parse(@link).host |> String.replace_prefix("www.", "") |> String.capitalize()}
    </.ht_link>
    """
  end

  attr(:links, :list, required: true)

  def external_links(assigns) do
    ~H"""
    <%= for link <- @links do %>
      <.external_link link={link} />
    <% end %>
    """
  end

  attr :country, :string, required: true
  attr :filters, :list, default: []
  attr :new_tab, :boolean, default: true
  attr :rest, :global
  slot :inner_block, required: true

  def atlas_link(assigns) do
    ~H"""
    <a
      href={~p"/atlas/#{String.upcase(@country)}?#{@filters}"}
      target={if @new_tab, do: "_blank"}
      rel={if @new_tab, do: "noopener noreferrer"}
      {@rest}
    >
      {render_slot(@inner_block)}
    </a>
    """
  end

  attr(:country, :string, required: true)
  attr(:size, :integer, required: true, values: [20, 40, 60, 160])
  attr(:class, :string, default: "")
  attr(:alt, :string, default: nil)
  attr(:new_tab, :boolean, default: true)

  def flag(assigns) do
    iso = String.upcase(assigns.country)

    name =
      case Localize.Territory.display_name(iso) do
        {:ok, name} -> name
        _ -> iso
      end

    assigns = assign(assigns, iso: iso, name: name)

    ~H"""
    <.atlas_link
      country={@iso}
      new_tab={@new_tab}
      title={@name}
      class="inline-flex min-h-6 shrink-0 items-center self-center rounded-xs focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-primary-500"
    >
      <.flag_image country={@iso} size={@size} class={@class} alt={@alt || @name} />
    </.atlas_link>
    """
  end

  @doc "Plain flag image for a city option or an existing country link."
  attr(:country, :string, required: true)
  attr(:size, :integer, required: true, values: [20, 40, 60, 160])
  attr(:class, :string, default: "")
  attr(:alt, :string, default: "")
  attr(:loading, :string, values: ["eager", "lazy"], default: "eager")

  def flag_image(assigns) do
    ~H"""
    <img
      src={"https://flagcdn.com/#{String.downcase(@country)}.svg"}
      width={@size}
      loading={@loading}
      alt={@alt}
      class={"rounded-xs shadow-md hover:shadow-lg transition-shadow duration-300 #{@class}"}
    />
    """
  end

  @doc """
  Renders a header with title.
  """
  attr :class, :string, default: nil

  slot :inner_block, required: true
  slot :subtitle
  slot :actions

  def header(assigns) do
    ~H"""
    <header class={[@actions != [] && "flex items-center justify-between gap-6", @class]}>
      <div>
        <h1 class="text-lg font-semibold leading-8 text-zinc-800 dark:text-zinc-300">
          {render_slot(@inner_block)}
          <span
            :if={@subtitle != []}
            class="ml-2 font-light leading-6 text-zinc-600 dark:text-zinc-400"
          >
            {render_slot(@subtitle)}
          </span>
        </h1>
      </div>
      <div class="flex-none">{render_slot(@actions)}</div>
    </header>
    """
  end

  @doc """
  Renders a label.
  """
  attr :for, :string, default: nil
  attr :class, :string, default: nil
  slot :inner_block, required: true

  def label(assigns) do
    ~H"""
    <label for={@for} class={["pc-label", @class]}>
      {render_slot(@inner_block)}
    </label>
    """
  end

  @doc """
  Generates a generic error message.
  """
  attr :class, :string, default: nil
  slot :inner_block, required: true

  def error(assigns) do
    ~H"""
    <p class={["mt-3 flex gap-3 text-sm leading-6 text-rose-600", @class]}>
      {render_slot(@inner_block)}
    </p>
    """
  end

  attr(:tag, :string, default: "p")
  attr(:italic, :boolean, default: true)
  attr(:class, :string, default: nil)
  slot(:inner_block, required: true)

  def secondary(%{tag: "div"} = assigns) do
    ~H"""
    <div class={build_class([secondary_component_class(assigns), @class])}>
      {render_slot(@inner_block)}
    </div>
    """
  end

  def secondary(%{tag: "p"} = assigns) do
    ~H"""
    <p class={build_class([secondary_component_class(assigns), @class])}>
      {render_slot(@inner_block)}
    </p>
    """
  end

  ## JS Commands

  def show(js \\ %JS{}, selector) do
    JS.show(js,
      to: selector,
      transition:
        {"transition-all transform ease-out duration-300",
         "opacity-0 translate-y-4 sm:translate-y-0 sm:scale-95",
         "opacity-100 translate-y-0 sm:scale-100"}
    )
  end

  def hide(js \\ %JS{}, selector) do
    JS.hide(js,
      to: selector,
      time: 200,
      transition:
        {"transition-all transform ease-in duration-200",
         "opacity-100 translate-y-0 sm:scale-100",
         "opacity-0 translate-y-4 sm:translate-y-0 sm:scale-95"}
    )
  end

  def show_modal(js \\ %JS{}, id) when is_binary(id) do
    js
    |> JS.show(to: "##{id}")
    |> JS.show(
      to: "##{id}-bg",
      transition: {"transition-all transform ease-out duration-300", "opacity-0", "opacity-100"}
    )
    |> show("##{id}-container")
    |> JS.add_class("overflow-hidden", to: "body")
    |> JS.focus_first(to: "##{id}-content")
  end

  def hide_modal(js \\ %JS{}, id) do
    js
    |> JS.hide(
      to: "##{id}-bg",
      transition: {"transition-all transform ease-in duration-200", "opacity-100", "opacity-0"}
    )
    |> hide("##{id}-container")
    |> JS.hide(to: "##{id}", transition: {"block", "block", "hidden"})
    |> JS.remove_class("overflow-hidden", to: "body")
    |> JS.pop_focus()
  end

  defp secondary_component_class(assigns) do
    "text-zinc-400 #{secondary_italic_class(assigns)}"
  end

  defp secondary_italic_class(%{italic: true}), do: "italic"
  defp secondary_italic_class(_), do: ""

  attr(:wrap, :boolean, default: false)
  attr(:class, :string, default: nil)
  slot(:inner_block, required: true)

  def inline(assigns) do
    ~H"""
    <div class={build_class([inline_component_class(assigns), @class])}>
      {render_slot(@inner_block)}
    </div>
    """
  end

  @doc """
  Translates an error message using gettext.
  """
  def translate_error({msg, opts}) do
    # When using gettext, we typically pass the strings we want
    # to translate as a static argument:
    #
    #     # Translate "is invalid" in the "errors" domain
    #     dgettext("errors", "is invalid")
    #
    #     # Translate the number of files with plural rules
    #     dngettext("errors", "1 file", "%{count} files", count)
    #
    # Because the error messages we show in our forms and APIs
    # are defined inside Ecto, we need to translate them dynamically.
    # This requires us to call the Gettext module passing our gettext
    # backend as first argument.
    #
    # Note we use the "errors" domain, which means translations
    # should be written to the errors.po file. The :count option is
    # set by Ecto and indicates we should also apply plural rules.
    if count = opts[:count] do
      Gettext.dngettext(HamsterTravel.Utilities.Gettext, "errors", msg, msg, count, opts)
    else
      Gettext.dgettext(HamsterTravel.Utilities.Gettext, "errors", msg, opts)
    end
  end

  @doc """
  Translates the errors for a field from a keyword list of errors.
  """
  def translate_errors(errors, field) when is_list(errors) do
    for {^field, {msg, opts}} <- errors, do: translate_error({msg, opts})
  end

  defp inline_component_class(assigns) do
    "flex flex-row gap-2 items-center block #{inline_wrap(assigns)}"
  end

  defp inline_wrap(%{wrap: true}), do: "flex-wrap"
  defp inline_wrap(_), do: ""

  defp placeholder_image_url(number) do
    image_name = "placeholder-#{number}.jpg"

    ~p"/images/#{image_name}"
  end

  @doc """
  Renders a collapsible toggle section with a clickable trigger.

  ## Examples

      <.toggle label="Click to expand">
        This content will be shown/hidden when clicking the trigger.
      </.toggle>
  """
  attr(:label, :string, required: true)
  attr(:id, :string, default: nil)
  attr(:class, :string, default: nil)
  slot(:inner_block, required: true)

  def toggle(assigns) do
    ~H"""
    <div class={"inline-block #{@class}"} id={@id} x-data="{ open: false }">
      <div
        @click="open = !open"
        class="flex items-center text-left text-sm font-medium cursor-pointer hover:text-zinc-900 dark:hover:text-zinc-100"
      >
        <span>{@label}</span>
        <span class="ml-1 p-1 h-7 items-center" x-bind:class="{ 'rotate-180': open }">
          <.icon name="hero-chevron-down" class="h-5 w-5" />
        </span>
      </div>
      <div
        x-data
        x-collapse
        x-show="open"
        class="inline-block mt-2 text-sm text-zinc-600 dark:text-zinc-400"
      >
        {render_slot(@inner_block)}
      </div>
    </div>
    """
  end

  @doc """
  Renders a money input with a dropdown of currencies.
  """
  attr(:id, :string, required: true)
  attr(:label, :string, required: true)
  attr(:field, Phoenix.HTML.FormField, required: true)
  attr(:default_currency, :string, default: "EUR")
  attr(:currency_options, :list, default: nil)
  attr(:reserve_error_space, :boolean, default: false)
  attr(:blank_zero, :boolean, default: false)

  def money_input(assigns) do
    field = assigns.field
    errors = if used_input?(assigns.field), do: assigns.field.errors, else: []
    locale = Gettext.get_locale(HamsterTravel.Utilities.Gettext)

    assigns =
      assigns
      |> assign(:errors, Enum.map(errors, &translate_error(&1)))
      |> assign(:locale, locale)
      |> assign(:placeholder, money_placeholder(locale))
      |> assign_new(:name, fn -> field.name end)
      |> assign_new(:value, fn -> field.value end)
      |> update(:value, &money_value(&1, locale, blank_zero: assigns.blank_zero))

    ~H"""
    <div>
      <.label class="mb-0" for={@id}>{@label}</.label>
      <div class="flex flex-row">
        <div class="min-w-0 flex-1">
          <.field
            type="text"
            name={"#{@name}[amount]"}
            id={"#{@id}_amount"}
            value={@value[:amount]}
            inputmode="decimal"
            placeholder={@placeholder}
            class="rounded-r-none border-r-0"
            wrapper_class="mb-0"
            label=""
            phx-hook="MoneyInput"
            data-user-locale={@locale}
          />
        </div>
        <div class="w-36 shrink-0">
          <.field
            type="select"
            id={"#{@id}_currency"}
            name={"#{@name}[currency]"}
            options={@currency_options || Cldr.all_currencies()}
            value={@value[:currency] || @default_currency}
            class="rounded-l-none"
            wrapper_class="mb-0"
            label=""
          />
        </div>
      </div>
      <div :if={@reserve_error_space} class="min-h-9 pt-3">
        <.error :for={msg <- @errors} class="!mt-0">{msg}</.error>
      </div>
      <.error :for={msg <- @errors} :if={!@reserve_error_space}>{msg}</.error>
    </div>
    """
  end

  defp money_placeholder(locale) do
    case Cldr.Number.to_string(0, locale: locale, fractional_digits: 2) do
      {:ok, placeholder} -> placeholder
      _ -> "0,00"
    end
  end

  defp money_value(nil, _locale, _options) do
    nil
  end

  defp money_value(money, locale, options) when is_struct(money, Money) do
    amount =
      if options[:blank_zero] && Money.zero?(money) do
        ""
      else
        Cldr.format_money_input(money.amount, locale)
      end

    %{amount: amount, currency: money.currency}
  end

  defp money_value(%{"amount" => amount, "currency" => currency}, _locale, _options) do
    %{amount: amount, currency: currency}
  end

  @doc """
  Renders a formatted money amount with optional suffix.

  ## Examples

      <.money_display money={%Money{amount: 100, currency: :EUR}} display_currency="EUR" />

      <.money_display money={%Money{amount: 50, currency: :USD}} class="ml-auto" display_currency="EUR">
        <:suffix> / {gettext("night")}</:suffix>
      </.money_display>

      <.money_display money={%Money{amount: 50, currency: :USD}} display_currency="EUR" />
  """
  attr(:money, Money, required: true)
  attr(:display_currency, :string, required: true)
  attr(:class, :string, default: nil)
  attr(:tag, :string, values: ~w(div span), default: "div")
  attr(:hide_zero, :boolean, default: false)

  slot(:suffix)

  def money_display(assigns) do
    {display_money, original_money, is_converted} =
      Cldr.convert_money_for_display(assigns.money, assigns.display_currency)

    assigns =
      assigns
      |> assign(:display_money, display_money)
      |> assign(:original_money, original_money)
      |> assign(:is_converted, is_converted)

    ~H"""
    <.dynamic_tag
      :if={!@hide_zero || !Money.zero?(Money.round(@display_money))}
      tag_name={@tag}
      class={
        build_class([
          "whitespace-nowrap relative",
          @is_converted && "border-b border-dotted border-gray-400 cursor-help group",
          @class
        ])
      }
    >
      {Cldr.format_money(@display_money.amount, @display_money.currency)}<span :if={@suffix != []}>{render_slot(
        @suffix
      )}</span>
      <.dynamic_tag
        :if={@is_converted}
        tag_name={@tag}
        class="pointer-events-none absolute top-full left-1/2 -translate-x-1/2 mt-1 hidden group-hover:block w-max px-2 py-1 bg-gray-900 text-white text-xs rounded-sm shadow-lg z-50"
      >
        {Cldr.format_money(@original_money.amount, @original_money.currency)}
        <span class="absolute bottom-full left-1/2 -translate-x-1/2 border-4 border-transparent border-b-gray-900"></span>
      </.dynamic_tag>
    </.dynamic_tag>
    """
  end

  @doc """
  Renders a note with consistent, secondary styling.

  ## Examples

      <.note note={@item.note} />
      <.note note={@item.note} class="mt-6" />
  """
  attr(:note, :string, default: nil)
  attr(:class, :string, default: nil)
  slot(:inner_block)

  def note(assigns) do
    has_note? = formatted_text_present?(assigns.note)
    has_inner_block? = assigns.inner_block != []

    assigns =
      assigns
      |> assign(:has_note?, has_note?)
      |> assign(:has_inner_block?, has_inner_block?)

    ~H"""
    <div
      :if={@has_note? || @has_inner_block?}
      class={build_class(["mt-4", @class])}
    >
      <div class="text-sm text-slate-600 dark:text-slate-400 leading-relaxed space-y-2 border-l-2 border-slate-200/70 dark:border-slate-700/70 pl-4">
        <p :if={@has_note?}>{@note}</p>
        <div :if={@has_inner_block?}>
          {render_slot(@inner_block)}
        </div>
      </div>
    </div>
    """
  end

  @doc """
  Renders sanitized formatted text content.

  ## Examples

      <.formatted_text text="<p>This is a <strong>formatted</strong> block.</p>" />
  """
  attr :text, :string, default: nil
  attr :class, :string, default: nil

  def formatted_text(assigns) do
    if formatted_text_present?(assigns.text) do
      sanitized_text =
        HtmlSanitizeEx.Scrubber.scrub(assigns.text, HamsterTravel.Utilities.HtmlScrubber)

      assigns = assign(assigns, :formatted_text_body, Phoenix.HTML.raw(sanitized_text))

      ~H"""
      <div class={
        build_class([
          "formatted-content space-y-1 leading-relaxed text-sm",
          @class
        ])
      }>
        {@formatted_text_body}
      </div>
      """
    else
      ~H"""
      """
    end
  end

  def formatted_text_present?(nil), do: false

  def formatted_text_present?(text) when is_binary(text) do
    text
    |> String.replace(~r/<[^>]*>/, "")
    |> String.replace("&nbsp;", " ")
    |> String.trim()
    |> case do
      "" -> false
      _ -> true
    end
  end

  def formatted_text_present?(_), do: false

  @doc """
  Renders a rich text editor using Tiptap.js.

  ## Examples

      <.formatted_text_area
        field={@form[:note]}
        label="Note"
        placeholder="Enter your note here..."
      />
  """
  attr :field, Phoenix.HTML.FormField, required: true
  attr :label, :string, default: nil
  attr :placeholder, :string, default: nil
  attr :class, :string, default: nil
  attr :wrapper_class, :string, default: nil
  attr :content_class, :string, default: nil

  def formatted_text_area(assigns) do
    ~H"""
    <div class={[@wrapper_class || "mb-4"]}>
      <.label :if={@label} for={@field.id}>
        {@label}
      </.label>
      <div
        id={"#{@field.id}-editor"}
        phx-hook="FormattedTextArea"
        phx-update="ignore"
        data-field-name={@field.name}
        data-placeholder={@placeholder}
        class={[
          "formatted-text-area w-full rounded-lg border border-gray-300 bg-white dark:bg-gray-800 dark:border-gray-600 flex flex-col",
          @class
        ]}
      >
        <div class="toolbar border-b border-gray-300 dark:border-gray-600 px-2 py-1 flex gap-1 flex-wrap">
          <button type="button" data-command="bold" class="toolbar-btn" title="Bold">
            <.icon name="hero-bold" class="w-4 h-4" />
          </button>
          <button type="button" data-command="italic" class="toolbar-btn" title="Italic">
            <.icon name="hero-italic" class="w-4 h-4" />
          </button>
          <button type="button" data-command="underline" class="toolbar-btn" title="Underline">
            <span class="text-xs font-semibold underline">U</span>
          </button>
          <div class="border-l border-zinc-300 dark:border-zinc-600 mx-1"></div>
          <button type="button" data-command="bulletList" class="toolbar-btn" title="Bullet List">
            <.icon name="hero-list-bullet" class="w-4 h-4" />
          </button>
          <button type="button" data-command="orderedList" class="toolbar-btn" title="Numbered List">
            <.icon name="hero-numbered-list" class="w-4 h-4" />
          </button>
          <button type="button" data-command="taskList" class="toolbar-btn" title="Task List">
            <.icon name="hero-check-circle" class="w-4 h-4" />
          </button>
          <div class="border-l border-zinc-300 dark:border-zinc-600 mx-1"></div>
          <button type="button" data-command="link" class="toolbar-btn" title="Insert link">
            <.icon name="hero-link" class="w-4 h-4" />
          </button>
          <button type="button" data-command="image" class="toolbar-btn" title="Insert image">
            <.icon name="hero-photo" class="w-4 h-4" />
          </button>
          <button type="button" data-command="youtube" class="toolbar-btn" title="Embed YouTube video">
            <.icon name="hero-play" class="w-4 h-4" />
          </button>
        </div>
        <div
          class={[
            "editor-content px-0.5 py-1 min-h-[120px] flex-1 text-sm leading-relaxed space-y-1 focus:outline-hidden",
            @content_class
          ]}
          data-editor-target
        >
        </div>
        <input type="hidden" name={@field.name} value={@field.value} data-editor-input />
      </div>
      <div
        :if={@field.errors != []}
        class="mt-3 flex gap-3 text-sm leading-6 text-rose-600 phx-no-feedback:hidden"
      >
        <div class="flex">
          <div :for={msg <- @field.errors} class="ml-1">{translate_error(msg)}</div>
        </div>
      </div>
    </div>
    """
  end

  @doc """
  Renders a date range picker using flatpickr.

  ## Examples

      <.date_range_field
        id="trip-dates"
        label="Trip dates"
        start_date_field={@form[:start_date]}
        end_date_field={@form[:end_date]}
      />
  """
  attr(:id, :string, required: true)
  attr(:label, :string, required: true)
  attr(:locale, :string, required: true)
  attr(:start_date_field, Phoenix.HTML.FormField, required: true)
  attr(:end_date_field, Phoenix.HTML.FormField, required: true)
  attr(:required, :boolean, default: false)
  attr(:hint, :string, default: nil)

  def date_range_field(assigns) do
    ~H"""
    <div class="pc-form-field-wrapper">
      <.label for={@id}>{@label}</.label>
      <div
        id={@id}
        class="relative"
        phx-hook="DateRangePicker"
        phx-update="ignore"
        data-start-date={@start_date_field.value}
        data-end-date={@end_date_field.value}
        data-user-locale={@locale}
      >
        <input
          type="text"
          readonly
          placeholder={gettext("Select date range")}
          class="w-full px-3 py-2 text-left bg-white border border-gray-300 rounded-md shadow-xs text-sm focus:border-primary-500 focus:ring-primary-500 dark:border-gray-600 dark:focus:border-primary-500 dark:bg-gray-800 dark:text-gray-300 focus:outline-hidden cursor-pointer"
        />
        <.icon
          name="hero-calendar-days"
          class="absolute right-3 top-1/2 transform -translate-y-1/2 h-5 w-5 text-gray-400 dark:text-gray-300 pointer-events-none"
        />
      </div>

      <.hidden_input
        form={@start_date_field.form}
        field={@start_date_field.field}
        value={@start_date_field.value}
      />
      <.hidden_input
        form={@end_date_field.form}
        field={@end_date_field.field}
        value={@end_date_field.value}
      />

      <.field_error :for={{msg, opts} <- @start_date_field.errors}>
        {translate_error({msg, opts})}
      </.field_error>

      <p :if={@hint} class="mt-2 text-sm text-zinc-500 dark:text-zinc-400">
        {@hint}
      </p>
    </div>
    """
  end

  @doc """
  Renders a rating input component (stars).
  """
  attr :field, Phoenix.HTML.FormField, required: true
  attr :max, :integer, default: 5
  attr :icon, :string, default: "hero-star-solid"
  attr :class, :string, default: nil

  def rating_input(assigns) do
    errors = if used_input?(assigns.field), do: assigns.field.errors, else: []

    value =
      case Integer.parse("#{assigns.field.value}") do
        {i, _} -> i
        _ -> 0
      end

    assigns =
      assigns
      |> assign(:errors, Enum.map(errors, &translate_error(&1)))
      |> assign(:value, value)

    ~H"""
    <div>
      <div
        class={build_class(["flex items-center gap-0.5", @class])}
        x-data={"{ rating: #{@value}, hoverRating: 0 }"}
        @mouseleave="hoverRating = 0"
      >
        <%= for i <- 1..@max do %>
          <label class="cursor-pointer group" @mouseenter={"hoverRating = #{i}"}>
            <input
              type="radio"
              name={@field.name}
              value={i}
              checked={@value == i}
              @click={"rating = #{i}"}
              x-model.number="rating"
              class="sr-only"
            />
            <.icon
              name={@icon}
              class="w-6 h-6 transition-colors duration-200"
              x-bind:class={
                "(hoverRating > 0 ? hoverRating : rating) >= #{i}
                  ? 'text-zinc-500 dark:text-zinc-300'
                  : 'text-zinc-300 dark:text-zinc-600'"
              }
            />
          </label>
        <% end %>
      </div>
      <.field_error :for={msg <- @errors}>{msg}</.field_error>
    </div>
    """
  end
end
