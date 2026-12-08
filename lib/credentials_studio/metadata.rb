require "yaml"
require "time"

module CredentialsStudio
  # Non-secret facts about each secret, kept in a plain YAML file next to the
  # encrypted credentials (config/credentials_studio.yml by default):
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
      # Managed by credentials_studio. Holds types, notes and timestamps for
      # your credentials, never their values. Safe to commit.
    TXT

    attr_reader :path

    def initialize(path)
      @path = Pathname(path)
    end

    def self.current
      new(Rails.root.join(CredentialsStudio.config.metadata_path))
    end

    def for(env, key)
      (data.dig(env.to_s, key.to_s) || {}).dup
    end

    def record_created(env, key, type:, note:, by:)
      now = Time.now.utc.iso8601
      entry = { "type" => type, "note" => note.presence, "created_at" => now,
                "updated_at" => now, "updated_by" => by }.compact
      (data[env.to_s] ||= {})[key.to_s] = entry
      save!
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
      sorted = data.sort.to_h.transform_values { |keys| keys.sort.to_h }
      path.dirname.mkpath
      tmp = path.sub_ext(".yml.tmp")
      tmp.write(HEADER + YAML.dump(sorted).sub(/\A---\s*\n/, ""))
      File.rename(tmp, path)
    end
  end
end
