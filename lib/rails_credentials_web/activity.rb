require "json"
require "time"

module RailsCredentialsWeb
  # An append-only log of what happened to each secret: added, value changed,
  # note or type changed, deleted, synced. Who and when, never values.
  #
  # One JSON object per line in config/credentials_activity.jsonl. It's meant to
  # be committed: with `merge=union` in .gitattributes (the install generator
  # adds it), new lines from two branches merge without conflicts.
  class Activity
    attr_reader :path

    def initialize(path)
      @path = Pathname(path)
    end

    def self.current
      new(Rails.root.join(RailsCredentialsWeb.config.activity_path))
    end

    def record(env, event, by:, key: nil, **details)
      entry = { "at" => Time.now.utc.iso8601, "env" => env.to_s, "event" => event.to_s, "key" => key, "by" => by }
      line  = JSON.generate(entry.merge(details.transform_keys(&:to_s)).compact)
      path.dirname.mkpath
      path.open("a") do |file|
        file.flock(File::LOCK_EX)
        file.puts(line)
      end
    end

    # Newest first, optionally narrowed to one file, key or person. Lines that
    # aren't valid JSON objects (say, a botched hand edit) are skipped.
    def entries(env: nil, key: nil, by: nil)
      return [] unless path.exist?

      path.each_line.filter_map { |line| parse(line) }
          .select { |e| (env.nil? || e["env"] == env) && (by.nil? || e["by"] == by) && (key.nil? || e["key"] == key || Array(e["keys"]).include?(key)) }
          .each_with_index.sort_by { |e, i| [e["at"].to_s, i] }.map(&:first).reverse
    end

    private

    def parse(line)
      entry = JSON.parse(line)
      entry if entry.is_a?(Hash) && entry["at"] && entry["event"]
    rescue JSON::ParserError
      nil
    end
  end
end
