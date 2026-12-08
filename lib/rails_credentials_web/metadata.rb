require "yaml"
require "time"

module RailsCredentialsWeb
  # Non-secret facts about each secret, kept in a plain YAML file next to the
  # encrypted credentials (config/credentials_meta.yml by default):
  #
  #   default:
  #     stripe.secret_key:
  #       type: string
  #       note: Live key, rotate after each contractor offboarding
  #       created_at: "2026-12-08T10:45:00Z"
  #       updated_at: "2026-12-08T10:45:00Z"
  #       updated_by: Ada
  #
  # It never holds values, so it is meant to be committed. Staleness checks,
  # expiry reminders and change requests build on this file.
  class Metadata
    HEADER = <<~TXT
      # Managed by rails_credentials_web. Holds types, notes and timestamps for
      # your credentials, never their values. Safe to commit.
      #
      # stale_after_days: secrets whose value hasn't changed for more than this
      # many days are highlighted (warning: "Rotate soon", error: "Rotate now").
      # Keys listed under ignore are never flagged; `*` matches anything,
      # e.g. active_record_encryption.*. Edit freely.
    TXT

    # Top-level settings section; every other top-level key is a credentials file.
    SETTINGS_KEY = "stale_after_days"
    DEFAULT_STALE_AFTER_DAYS = { "warning" => 180, "error" => 365, "ignore" => ["secret_key_base"] }.freeze

    attr_reader :path

    def initialize(path)
      @path = Pathname(path)
    end

    def self.current
      new(Rails.root.join(RailsCredentialsWeb.config.metadata_path))
    end

    def for(env, key)
      (data.dig(env.to_s, key.to_s) || {}).dup
    end

    # { "warning" => days, "error" => days, "ignore" => [key patterns] },
    # from the file with defaults filled in.
    def stale_after_days
      section = data[SETTINGS_KEY].is_a?(Hash) ? data[SETTINGS_KEY] : {}
      levels = DEFAULT_STALE_AFTER_DAYS.slice("warning", "error").to_h do |level, default|
        days = section.fetch(level, default)
        unless days.is_a?(Integer) && days.positive?
          raise Error, "#{SETTINGS_KEY}.#{level} in #{path.basename} must be a whole number of days, got #{days.inspect}."
        end
        [level, days]
      end

      ignore = section.fetch("ignore", DEFAULT_STALE_AFTER_DAYS["ignore"]) || [] # a bare `ignore:` means none
      unless ignore.is_a?(Array) && ignore.all?(String)
        raise Error, "#{SETTINGS_KEY}.ignore in #{path.basename} must be a list of keys (e.g. `- secret_key_base`), got #{ignore.inspect}."
      end
      levels.merge("ignore" => ignore)
    end

    def record_created(env, key, type:, note:, by:)
      now = Time.now.utc.iso8601
      entry = { "type" => type, "note" => note.presence, "created_at" => now,
                "updated_at" => now, "updated_by" => by }.compact
      (data[env.to_s] ||= {})[key.to_s] = entry
      save!
    end

    # updated_at/updated_by track when the *value* last changed (that's what
    # staleness means), so a type- or note-only edit leaves them alone, unless
    # the secret had no history yet.
    def record_updated(env, key, type:, note:, by:, value_changed:)
      now   = Time.now.utc.iso8601
      entry = self.for(env, key)
      entry["type"] = type
      note.present? ? entry["note"] = note.strip : entry.delete("note")
      entry["created_at"] ||= now
      if value_changed || entry["updated_at"].blank?
        entry["updated_at"] = now
        entry["updated_by"] = by
        entry.delete("synced_at")
      end
      (data[env.to_s] ||= {})[key.to_s] = entry
      save!
    end

    # Starts tracking secrets that were added outside this UI. Their real
    # change time is unknown, so the clock starts now and `synced_at` marks it.
    # Returns the keys that were picked up.
    def sync(env, secrets, by:)
      now     = Time.now.utc.iso8601
      pending = secrets.reject(&:tracked?)
      pending.each do |secret|
        entry = self.for(env, secret.key)
        entry["type"] ||= secret.type
        entry["created_at"] ||= now
        entry.merge!("updated_at" => now, "updated_by" => by, "synced_at" => now)
        (data[env.to_s] ||= {})[secret.key] = entry
      end
      save! if pending.any?
      pending.map(&:key)
    end

    private

    def data
      @data ||= if path.exist?
        YAML.safe_load(path.read, aliases: false) || {}
      else
        {}
      end
    end

    def save!
      # Settings go first (and get written with defaults, so they're easy to find).
      envs   = data.except(SETTINGS_KEY).sort.to_h.transform_values { |keys| keys.sort.to_h }
      sorted = { SETTINGS_KEY => stale_after_days }.merge(envs)
      path.dirname.mkpath
      tmp = path.sub_ext(".yml.tmp")
      tmp.write(HEADER + YAML.dump(sorted).sub(/\A---\s*\n/, ""))
      File.rename(tmp, path)
    end
  end
end
