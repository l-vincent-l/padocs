# The time of a search alone, without the page and the socket around it, and
# of building the whole index, in the running application: run in the
# container started by loadtest/app.sh, once seeded,
#
#   docker exec padocs-loadtest /app/bin/padocs rpc 'Code.eval_file("/loadtest/search_time.exs")'
#
# Searches the words of loadtest/search.exs as the second account, which can
# read all the seeded documents, 20 times each, one at a time. Then indexes
# all the documents again, in a new index: in memory with Tantivy (before
# ADR 0020), in the database with FTS5.
alias Padocs.Document.{Search, SearchIndex}

words = ~w(association budget réunion statuts trésorier projet école mairie
           subvention adhérent calendrier rapport bénévole dossier assoc budg)

user = Padocs.Accounts.get_user_by_email("loadtest-2@example.com")
:ok = SearchIndex.sync()

# warm up
Enum.each(words, &Search.search(&1, user))

times =
  for _ <- 1..20, word <- words do
    {us, _documents} = :timer.tc(fn -> Search.search(word, user) end)
    us
  end

sorted = Enum.sort(times)
at = fn q -> Float.round(Enum.at(sorted, round(q * (length(sorted) - 1))) / 1000, 1) end
mean = Float.round(Enum.sum(times) / length(times) / 1000, 1)

IO.puts(
  "search: #{length(times)} searches, mean #{mean} ms, p50 #{at.(0.5)} ms, p95 #{at.(0.95)} ms"
)

{us, _result} =
  if function_exported?(Search, :index_all, 1) do
    {:ok, _index, writer} = Search.new_index()
    :timer.tc(fn -> Search.index_all(writer) end)
  else
    repo = Padocs.SqliteRepo
    repo.delete_all(Padocs.Document.SearchDocument)
    repo.query!("INSERT INTO search_index(search_index) VALUES ('delete-all')")
    :timer.tc(&Search.index_changed/0)
  end

IO.puts("index all: #{div(us, 1000)} ms")

# with FTS5, the index is in the database, with the text of the bodies
%{rows: [[size]]} =
  Padocs.SqliteRepo.query!(
    "SELECT page_count * page_size FROM pragma_page_count(), pragma_page_size()"
  )

IO.puts(
  "database: #{div(size, 1_000_000)} MB, BEAM memory: #{div(:erlang.memory(:total), 1_000_000)} MB"
)
