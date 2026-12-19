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
      # e.g. active_record_encryption.*. Edit the values freely; comments you add
      # to this file are not kept.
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

    # approved_by is set when the change came through an approved change request.
    def record_created(env, key, type:, note:, by:, approved_by: nil)
      now = Time.now.utc.iso8601
      store env, key, { "type" => type, "note" => note.to_s.strip.presence, "created_at" => now,
                        "updated_at" => now, "updated_by" => by, "approved_by" => approved_by }.compact
      save!
    end

    # updated_at/updated_by track when the *value* last changed (that's what
    # staleness means), so a type- or note-only edit leaves them alone, unless
    # the secret had no history yet.
    def record_updated(env, key, type:, note:, by:, value_changed:, approved_by: nil)
      now   = Time.now.utc.iso8601
      entry = self.for(env, key)
      entry.merge!("type" => type, "note" => note.to_s.strip.presence)
      entry["created_at"] ||= now
      if value_changed || entry["updated_at"].blank?
        entry.merge!("updated_at" => now, "updated_by" => by, "approved_by" => approved_by, "synced_at" => nil)
      end
      store env, key, entry.compact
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
        store env, secret.key, entry
      end
      save! if pending.any?
      pending.map(&:key)
    end

    # The secret is gone; its history stays in the activity log.
    def record_deleted(env, key)
      return unless data[env.to_s]&.key?(key.to_s)
      data[env.to_s].delete(key.to_s)
      data.delete(env.to_s) if data[env.to_s].empty?
      save!
    end

    # Every tracked secret as (file name, key, entry), straight from this file:
    # no keys needed, which is what lets the CI check run anywhere.
    def each_secret
      data.except(SETTINGS_KEY).each do |env, keys|
        next unless keys.is_a?(Hash)
        keys.each { |key, entry| yield env, key, entry if entry.is_a?(Hash) }
      end
    end

    private

    def store(env, key, entry)
      (data[env.to_s] ||= {})[key.to_s] = entry
    end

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
