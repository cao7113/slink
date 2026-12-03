#!/usr/bin/env elixir

db_dir = "_local/dump/flydb"

{opts, positional, invalid} =
  OptionParser.parse(System.argv(),
    strict: [database: :string, file: :string],
    aliases: [d: :database, f: :file]
  )

if positional != [] or invalid != [] do
  raise "usage: mix run run/fly-db-local-restore.exs [--database NAME] [--file PATH]"
end

db_file_path =
  case Keyword.get(opts, :file) do
    nil ->
      case db_dir
           |> File.ls!()
           |> Enum.filter(&File.regular?(Path.join(db_dir, &1)))
           |> Enum.sort(:desc) do
        [last_file | _] -> Path.join(db_dir, last_file)
        [] -> raise "no backup files found in #{db_dir}"
      end

    path ->
      path
  end

unless File.regular?(db_file_path) do
  raise "backup file does not exist: #{db_file_path}"
end

timestamp = DateTime.utc_now() |> Calendar.strftime("%Y%m%d%H%M%S")
target_db = Keyword.get(opts, :database, "slink_prod_fly_#{timestamp}")
host = System.get_env("PGHOST", "localhost")
port = System.get_env("PGPORT", "5432")
username = System.get_env("PGUSER", "postgres")

run! = fn command, args ->
  {_output, status} =
    System.cmd(command, args, into: IO.stream(:stdio, :line), stderr_to_stdout: true)

  if status != 0 do
    raise "#{command} failed with exit status #{status}"
  end
end

started_at = System.monotonic_time(:second)

IO.puts("Creating database #{target_db}")
run!.("createdb", ["-h", host, "-p", port, "-U", username, target_db])

IO.puts("Restoring #{db_file_path} into #{target_db}")

run!.("pg_restore", [
  "--verbose",
  "--exit-on-error",
  "--no-owner",
  "--no-privileges",
  "-h",
  host,
  "-p",
  port,
  "-U",
  username,
  "-j",
  "2",
  "-d",
  target_db,
  db_file_path
])

elapsed_seconds = System.monotonic_time(:second) - started_at
completed_at = DateTime.utc_now(:second) |> DateTime.to_iso8601()

IO.puts("""

Restore completed successfully.
Database: #{target_db}
Backup: #{db_file_path}
PostgreSQL: #{username}@#{host}:#{port}
Completed at (UTC): #{completed_at}
Elapsed: #{elapsed_seconds}s
""")
