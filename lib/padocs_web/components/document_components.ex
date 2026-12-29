defmodule PadocsWeb.DocumentComponents do
  @moduledoc """
  Components displaying documents.
  """
  use Phoenix.Component
  use Gettext, backend: Padocs.Gettext

  alias Phoenix.LiveView.JS

  use Phoenix.VerifiedRoutes,
    endpoint: PadocsWeb.Endpoint,
    router: PadocsWeb.Router,
    statics: PadocsWeb.static_paths()

  @doc """
  A document of a list, as a card linking to it (its whole area): its title,
  last update, tags if loaded (see `Padocs.Document.with_tags/1`) and
  excerpt (the first lines of its body). On small screens, two tags show,
  then a button unfolding the others.

  The document needs its `title`, `excerpt` and `updated_at`. In search
  results, `snippet` replaces the excerpt: the fragment of the body where the
  searched words appear, as `Padocs.Document.Snippet` segments.
  """
  attr :document, :map, required: true
  attr :snippet, :list, default: nil

  attr :on_tag, :any,
    default: nil,
    doc:
      "a function of a tag giving the `Phoenix.LiveView.JS` of a click on it; without it, the tags are not clickable"

  attr :navigate?, :boolean,
    default: false,
    doc:
      "whether the link navigates to the document (from another LiveView, e.g. the list of the documents) rather than patching the document's page"

  def document_card(assigns) do
    ~H"""
    <%!-- The title's link covers the whole card (its ::after); the tags,
         when clickable, and the button unfolding them are above it --%>
    <div class="group relative rounded-[3px] border border-(--color-border) bg-base-100 px-3.5 py-2.5 transition-colors duration-100 hover:border-(--color-border-strong) hover:bg-(--color-surface-subtle) hover:shadow-[inset_3px_0_0_var(--color-primary)] has-[a:focus-visible]:outline-2 has-[a:focus-visible]:outline-offset-2 has-[a:focus-visible]:outline-primary sm:px-4 sm:py-3">
      <%!-- On small screens, the date under the title, which keeps the width --%>
      <div class="flex flex-col sm:flex-row sm:items-baseline sm:justify-between sm:gap-4">
        <h2 class={[
          "line-clamp-2 text-sm font-semibold tracking-tight sm:truncate sm:text-[14.5px]",
          if(@document.title, do: "text-base-content", else: "text-base-content/65")
        ]}>
          <.link
            patch={!@navigate? && ~p"/documents/#{@document.id}"}
            navigate={@navigate? && ~p"/documents/#{@document.id}"}
            class="no-underline outline-none after:absolute after:inset-0"
          >
            {@document.title || gettext("Untitled")}
          </.link>
        </h2>
        <time
          datetime={DateTime.to_iso8601(@document.updated_at)}
          class="shrink-0 font-mono text-[11px] tabular-nums text-base-content/60"
        >
          {Calendar.strftime(@document.updated_at, gettext("%m/%d/%Y"))}
          <span class="hidden sm:inline">
            {Calendar.strftime(@document.updated_at, "%H:%M")} UTC
          </span>
        </time>
      </div>
      <div
        :if={is_list(@document.tags) and @document.tags != []}
        id={"card-tags-#{@document.id}"}
        class="mt-1 flex flex-wrap items-center gap-1 sm:mt-1.5"
      >
        <%!-- On small screens, the first two, then how many others, which
             unfolds them --%>
        <.tag_badge
          :for={{tag, index} <- Enum.with_index(@document.tags)}
          tag={tag}
          data-extra-tag={index >= 2}
          class={[index >= 2 && "max-sm:hidden", @on_tag && "relative z-10"]}
        >
          <:label :if={@on_tag}>
            <button
              id={"card-tags-#{@document.id}-#{tag.id}"}
              type="button"
              phx-click={@on_tag.(tag)}
              title={gettext("Documents with the tag “%{tag}”", tag: tag.label)}
              class="-mx-1.5 -my-1 cursor-pointer px-1.5 py-1 decoration-dotted underline-offset-2 hover:underline"
            >
              {tag.label}
            </button>
          </:label>
        </.tag_badge>
        <button
          :if={length(@document.tags) > 2}
          id={"card-tags-#{@document.id}-more"}
          type="button"
          phx-click={
            JS.remove_class("max-sm:hidden", to: "#card-tags-#{@document.id} [data-extra-tag]")
            |> JS.hide()
          }
          aria-label={gettext("Show the %{count} tags", count: length(@document.tags))}
          class="relative z-10 cursor-pointer px-1 text-[0.6875rem] text-base-content/70 transition-colors hover:bg-base-300 hover:text-base-content sm:hidden"
        >
          +{length(@document.tags) - 2}
        </button>
      </div>
      <%!-- On one line: whitespace between the segments, or around the excerpt,
           would show --%>
      <p
        :if={@snippet}
        class="mt-1.5 line-clamp-2 text-[13px] leading-relaxed text-base-content/75 sm:line-clamp-3 sm:text-[13.5px]"
        phx-no-format
      ><%= for {kind, text} <- @snippet do %><mark :if={kind == :match} class="search-mark">{text}</mark><span :if={kind == :text}>{text}</span><% end %></p>
      <p
        :if={!@snippet && @document.excerpt}
        class="mt-1.5 line-clamp-2 whitespace-pre-line text-[13px] leading-relaxed text-base-content/75 sm:line-clamp-3 sm:text-[13.5px]"
        phx-no-format
      >{@document.excerpt}</p>
    </div>
    """
  end

  @doc """
  A tag, as a discreet badge of its color (see `.tag` in app.css): its label,
  or the `label` slot (e.g. a button), followed by its inner block if any
  (e.g. a button removing it).
  """
  attr :tag, :map, required: true
  attr :class, :any, default: nil
  attr :rest, :global
  slot :label
  slot :inner_block

  def tag_badge(assigns) do
    ~H"""
    <span
      data-color={@tag.color}
      class={[
        "tag badge badge-sm gap-0.5 rounded-[2px] border-0 px-1.5 font-mono text-[11px]",
        @class
      ]}
      {@rest}
    >
      <%= if @label != [] do %>
        {render_slot(@label)}
      <% else %>
        {@tag.label}
      <% end %>
      {render_slot(@inner_block)}
    </span>
    """
  end
end
