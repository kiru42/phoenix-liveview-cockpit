defmodule Cockpit.Brain.Change do
  @moduledoc "What one write did: the files it wrote (the commit stages exactly these) and the commit naming."
  defstruct files: [], project: "", action: "", summary: ""

  def new(file, project, action, summary),
    do: %__MODULE__{files: List.wrap(file), project: project, action: action, summary: summary}
end

defmodule Cockpit.Brain.Tx do
  @moduledoc """
  One write in progress: reads and writes brain files and remembers each file as it was before, so a failed write
  puts them back. The journal lives in the writing process (writes are serialized by `Cockpit.Brain.Write`).
  Invalid paths raise `Cockpit.Brain.Tx.Refused` (turned into `{:error, reason}` by `Write.apply/2`).
  """

  defmodule Refused do
    defexception [:reason]
    @impl true
    def message(%{reason: reason}), do: "brain write refused: #{reason}"
  end

  @enforce_keys [:root, :ref]
  defstruct [:root, :ref]

  @doc false
  def open(root) do
    tx = %__MODULE__{root: root, ref: make_ref()}
    Process.put({__MODULE__, tx.ref}, %{before: %{}, order: [], dirs: []})
    tx
  end

  @doc false
  def close(tx), do: Process.delete({__MODULE__, tx.ref})

  @doc "Refuses the write with `reason` (an atom); every file touched so far is put back."
  def refuse!(reason), do: raise(Refused, reason: reason)

  @doc "A brain file's text (\"\" when it does not exist)."
  def read(tx, rel) do
    case File.read(path!(tx, rel)) do
      {:ok, text} -> text
      {:error, :enoent} -> ""
      {:error, reason} -> raise File.Error, reason: reason, action: "read file", path: rel
    end
  end

  def exists?(tx, rel) do
    File.exists?(path!(tx, rel))
  rescue
    Refused -> false
  end

  @doc "Replaces a brain file's text atomically (temporary file + rename), creating it and its folders when missing."
  def write(tx, rel, text) do
    abs = path!(tx, rel)
    journal = journal(tx)

    journal =
      if Map.has_key?(journal.before, rel) do
        journal
      else
        was =
          case File.read(abs) do
            {:ok, bytes} -> bytes
            {:error, :enoent} -> nil
            {:error, reason} -> raise File.Error, reason: reason, action: "read file", path: rel
          end

        %{journal | before: Map.put(journal.before, rel, was), order: [rel | journal.order]}
      end

    journal = %{journal | dirs: mkdirs(Path.dirname(abs), journal.dirs)}
    Process.put({__MODULE__, tx.ref}, journal)
    atomic_write!(abs, text)
    :ok
  end

  @doc false
  def atomic_write!(abs, text) do
    tmp =
      Path.join(
        Path.dirname(abs),
        ".#{Path.basename(abs)}.tmp#{System.unique_integer([:positive])}"
      )

    try do
      File.write!(tmp, text)
      File.rename!(tmp, abs)
    after
      File.rm(tmp)
    end
  end

  @doc false
  def before(tx), do: journal(tx).before

  @doc "Puts every touched file back as it was (removing the ones the write created) and the folders it made."
  def restore(tx) do
    journal = journal(tx)

    for rel <- journal.order do
      abs = Path.join(tx.root, rel)

      case journal.before[rel] do
        nil -> File.rm(abs)
        was -> atomic_write!(abs, was)
      end
    end

    # newest first; only removed when empty
    Enum.each(journal.dirs, &File.rmdir/1)
  end

  defp journal(tx), do: Process.get({__MODULE__, tx.ref}) || raise("closed brain transaction")

  defp mkdirs(dir, made) do
    if File.dir?(dir) do
      made
    else
      made = mkdirs(Path.dirname(dir), made)

      case File.mkdir(dir) do
        :ok -> [dir | made]
        {:error, :eexist} -> made
        {:error, reason} -> raise File.Error, reason: reason, action: "make directory", path: dir
      end
    end
  end

  @doc "The absolute path of a brain-relative file: no `..`, no absolute path, never inside `.git`."
  def path!(tx, rel) do
    segments = String.split(to_string(rel), "/")

    if rel in [nil, ""] or String.contains?(rel, ["\0", "\\"]) or String.starts_with?(rel, "/") or
         Enum.any?(segments, &(&1 in ["", ".", ".."])) or hd(segments) == ".git" do
      refuse!(:invalid)
    end

    Path.join(tx.root, rel)
  end
end

defmodule Cockpit.Brain.Write do
  @moduledoc """
  Writes to the brain copy: one local git commit per write with the owner's identity, refused when a file is being
  edited outside the cockpit, « Annuler » as a revert commit. Never pushes (policy until the go/no-go).
  Writes are serialized with a node-wide lock (one writer at a time); every commit is broadcast on `Cockpit.Events`.
  """

  alias Cockpit.Brain
  alias Cockpit.Brain.{Change, Tx}

  @cockpit_subject ~r/^done: ([^:]+): cockpit /
  @sha ~r/^[0-9a-f]{7,40}$/

  @doc "The commit subject of a change: `done: <project>: cockpit <action> \"<summary, 60 chars max>\"`."
  def subject(%Change{} = change) do
    short =
      if String.length(change.summary) > 60,
        do: String.slice(change.summary, 0, 57) <> "...",
        else: change.summary

    ~s(done: #{change.project}: cockpit #{change.action} "#{String.replace(short, "\"", "'")}")
  end

  @doc """
  Runs `fun.(tx)` under the lock; it returns `{:ok, %Change{}}` or `{:error, reason}`. Makes exactly one commit of
  the files the change lists. A file that held changes not committed yet is refused (`:edited_outside`) and left as it
  was; a write or commit that fails puts every file it touched back. A write that changed nothing makes no commit
  (empty sha).
  """
  def apply(%Brain{root: root}, fun) do
    locked(fn ->
      tx = Tx.open(root)

      try do
        case fun.(tx) do
          {:ok, %Change{} = change} -> commit(root, tx, change)
          {:error, reason} -> fail(tx, reason)
        end
      rescue
        error in Tx.Refused ->
          fail(tx, error.reason)

        error ->
          Tx.restore(tx)
          reraise error, __STACKTRACE__
      after
        Tx.close(tx)
      end
    end)
    |> tap(&notify(root, &1))
  end

  defp fail(tx, reason) do
    Tx.restore(tx)
    {:error, reason}
  end

  defp commit(root, tx, change) do
    files = Enum.uniq(change.files)
    before = Tx.before(tx)

    cond do
      files == [] ->
        Tx.restore(tx)
        {:ok, %{sha: "", subject: ""}}

      Enum.any?(files, &(Map.has_key?(before, &1) and head_blob(root, &1) != before[&1])) ->
        fail(tx, :edited_outside)

      true ->
        with {:ok, _} <- git(root, ["add", "--" | files]) do
          case git(root, ["diff", "--cached", "--quiet", "--" | files]) do
            {:ok, _} ->
              Tx.restore(tx)
              git(root, ["reset", "-q", "--" | files])
              {:ok, %{sha: "", subject: ""}}

            {:error, _} ->
              subject = subject(change)

              case git(
                     root,
                     author() ++ ["commit", "--quiet", "--no-verify", "-m", subject, "--" | files]
                   ) do
                {:ok, _} ->
                  {:ok, sha} = git(root, ["rev-parse", "HEAD"])
                  {:ok, %{sha: sha, subject: subject}}

                {:error, _} ->
                  Tx.restore(tx)
                  git(root, ["reset", "-q", "--" | files])
                  {:error, :git}
              end
          end
        else
          _ -> fail(tx, :git)
        end
    end
  end

  @doc """
  Reverts one cockpit commit with a new commit `done: <project>: cockpit undo "…"`. A sha that is malformed, unknown
  or not the cockpit's is refused (`:not_cockpit`), and so is a commit whose files changed since (`:cannot_undo`).
  """
  def undo(%Brain{root: root}, sha) when is_binary(sha) do
    locked(fn ->
      with true <- Regex.match?(@sha, sha) || {:error, :not_cockpit},
           {:ok, full} <- git(root, ["rev-parse", "--verify", "--quiet", sha <> "^{commit}"]),
           :ok <- ancestor(root, full),
           {:ok, subject} <- git(root, ["log", "-1", "--format=%s", full]),
           [_, project] <- Regex.run(@cockpit_subject, subject) || {:error, :not_cockpit} do
        case git(root, ["revert", "--no-commit", full]) do
          {:ok, _} ->
            what = @cockpit_subject |> Regex.replace(subject, "") |> String.slice(0, 70)
            undo = ~s(done: #{project}: cockpit undo "#{String.replace(what, "\"", "'")}")

            case git(root, author() ++ ["commit", "--quiet", "--no-verify", "-m", undo]) do
              {:ok, _} ->
                {:ok, sha} = git(root, ["rev-parse", "HEAD"])
                {:ok, %{sha: sha, subject: undo}}

              {:error, _} ->
                git(root, ["revert", "--abort"])
                {:error, :git}
            end

          {:error, _} ->
            git(root, ["revert", "--abort"])
            git(root, ["reset", "-q", "--hard", "HEAD"])
            {:error, :cannot_undo}
        end
      else
        {:error, :stale} -> {:error, :stale}
        {:error, :not_cockpit} -> {:error, :not_cockpit}
        _ -> {:error, :not_cockpit}
      end
    end)
    |> tap(&notify(root, &1))
  end

  def undo(_brain, _sha), do: {:error, :not_cockpit}

  defp ancestor(root, full) do
    case git(root, ["merge-base", "--is-ancestor", full, "HEAD"]) do
      {:ok, _} -> :ok
      {:error, _} -> {:error, :stale}
    end
  end

  # :global's lock id is {resource, requester}: the requester must be the calling process. A constant requester
  # (`{__MODULE__, :brain}`) makes every process the same requester, so the lock is re-entrant for all and excludes
  # nobody (concurrent commits then collide on git's index.lock). `retries: :infinity` waits for its turn.
  defp locked(fun), do: :global.trans({__MODULE__, self()}, fun, [node()], :infinity)

  defp notify(root, {:ok, %{sha: sha} = commit}) when sha != "",
    do: Cockpit.Events.brain_changed(Map.put(commit, :root, root))

  defp notify(_root, _result), do: :ok

  @doc "The owner's git identity, as in the brain's history (`:cockpit, :brain_author`)."
  def author do
    {name, email} =
      Application.get_env(:cockpit, :brain_author, {"Cockpit", "owner@example.com"})

    ["-c", "user.name=" <> name, "-c", "user.email=" <> email, "-c", "commit.gpgsign=false"]
  end

  defp head_blob(root, rel) do
    case System.cmd("git", ["-C", root, "cat-file", "--filters", "HEAD:" <> rel],
           stderr_to_stdout: true
         ) do
      {out, 0} -> out
      _ -> nil
    end
  end

  @doc false
  def git(root, args) do
    case System.cmd("git", ["-C", root | args],
           env: [{"GIT_TERMINAL_PROMPT", "0"}, {"GIT_EDITOR", "true"}],
           stderr_to_stdout: true
         ) do
      {out, 0} -> {:ok, String.trim(out)}
      {out, _} -> {:error, String.trim(out)}
    end
  end
end
