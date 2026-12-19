require "yaml"
require "time"

module RailsCredentialsWeb
  # A proposed change to one credentials file, waiting for someone else to approve it.
  #
  # Saved as config/credentials_requests/<id>.yml and meant to go through a pull
  # request: which keys, what kind of change, who and why are plain YAML, so the PR
  # diff shows them; the new values are sealed with the target file's own key. Once
  # applied or rejected the sealed values are dropped and the file stays as a record.
  class ChangeRequest
    OPS    = %w[add update delete].freeze
    ID     = /\A[\w-]+\z/
    HEADER = "# A change request for rails_credentials_web. Values are encrypted with the target file's key.\n"

    attr_reader :path, :data

    def self.dir
      Rails.root.join(RailsCredentialsWeb.config.requests_path)
    end

    # Newest first, optionally for one credentials file. Files that don't parse as a
    # request are skipped.
    def self.all(env = nil)
      Dir[dir.join("*.yml").to_s].filter_map { |file| read(file) }.select { |r| env.nil? || r.env == env }.sort_by(&:at).reverse
    end

    def self.find(id)
      raise KeyError, id unless id.to_s.match?(ID)
      read(dir.join("#{id}.yml")) or raise KeyError, id
    end

    # Request files come from pull requests, so: safe_load, and a shape check.
    def self.read(file)
      data = YAML.safe_load(File.read(file))
      new(file, data) if data.is_a?(Hash) && data["changes"].is_a?(Array) && data["changes"].all? { |c| c.is_a?(Hash) && OPS.include?(c["op"]) }
    rescue Psych::Exception, Errno::ENOENT
      nil
    end

    # changes: [{ op:, key:, type:, note:, value: }] (no value for a delete).
    def self.propose(environment, changes, title:, by:)
      changes.each { |c| environment.check!(c[:op], c[:key]) }
      at = Time.now.utc
      data = {
        "env" => environment.name, "title" => title, "by" => by, "at" => at.iso8601, "status" => "pending",
        "base" => changes.to_h { |c| [c[:key], environment.fingerprint(c[:key])] },
        "changes" => changes.map { |c| { "op" => c[:op], "key" => c[:key], "type" => c[:type], "note" => c[:note] }.compact },
        "values" => environment.seal(changes.reject { |c| c[:op] == "delete" }.to_h { |c| [c[:key], c[:value]] })
      }
      new(unique_path(at, title), data).tap(&:save!)
    end

    def self.unique_path(at, title)
      words = title.downcase.scan(/[a-z0-9]+/)
      slug  = words.each_with_object([]) { |w, kept| kept << w if (kept + [w]).join("-").length <= 40 }.join("-").presence || "change"
      base = "#{at.strftime('%Y%m%d-%H%M%S')}-#{slug}"
      name = base
      name = "#{base}-#{SecureRandom.hex(2)}" while dir.join("#{name}.yml").exist?
      dir.join("#{name}.yml")
    end

    def initialize(path, data)
      @path = Pathname(path)
      @data = data
    end

    def id            = path.basename(".yml").to_s
    def env           = data["env"].to_s
    def title         = data["title"].to_s
    def by            = data["by"].to_s
    def at            = (Time.iso8601(data["at"].to_s) rescue Time.at(0))
    def status        = data["status"].to_s
    def changes       = data["changes"]
    def reviewed_by   = data["reviewed_by"]
    def reviewed_at   = data["reviewed_at"] && (Time.iso8601(data["reviewed_at"]) rescue nil)
    def review_note   = data["review_note"]
    def pending?      = status == "pending"
    def relative_path = path.relative_path_from(Rails.root).to_s

    # True when one of this request's own keys changed since it was proposed;
    # changes elsewhere in the file don't matter.
    def out_of_date?(environment)
      base = data["base"].is_a?(Hash) ? data["base"] : {}
      changes.any? { |c| base[c["key"]] != environment.fingerprint(c["key"]) }
    end
    def values(environment)       = environment.unseal(data["values"])

    # Applies every change, after checking they all still make sense. The proposer
    # is recorded as the author and the reviewer as the approver.
    def approve!(environment, by:, metadata:, activity:, force: false)
      raise InvalidSecret, "This request was already #{status}." unless pending?
      raise InvalidSecret, "You proposed this change, so someone else has to approve it." if by == self.by
      if out_of_date?(environment) && !force
        raise InvalidSecret, "One of these secrets changed in #{environment.relative_path} since this was proposed. Check the changes still make sense, then apply anyway."
      end

      proposed = values(environment)
      changes.each { |c| environment.check!(c["op"], c["key"]) }
      changes.each { |c| apply(c, proposed, environment, metadata, activity, approver: by) }
      activity.record(env, :approved, by: by, request: id, title: title, proposer: self.by)
      close!("applied", by)
    rescue ActiveSupport::MessageEncryptor::InvalidMessage
      raise InvalidSecret, "The proposed values can't be read with this file's key (it was proposed against another key, or the file was edited by hand)."
    end

    def reject!(by:, note:, activity:)
      raise InvalidSecret, "This request was already #{status}." unless pending?
      activity.record(env, :rejected, by: by, request: id, title: title, proposer: self.by, reason: note.to_s.strip.presence)
      close!("rejected", by, note)
    end

    def save!
      path.dirname.mkpath
      File.write(path, HEADER + YAML.dump(data).sub(/\A---\s*\n/, ""))
    end

    private

    def apply(change, proposed, environment, metadata, activity, approver:)
      key, op = change["key"], change["op"]
      author  = { by: by, approved_by: approver }
      case op
      when "add"
        environment.add(key, proposed.fetch(key))
        metadata.record_created(env, key, type: change["type"], note: change["note"], **author)
        activity.record(env, :added, key: key, request: id, **author)
      when "update"
        current = environment.secret(key, metadata)
        changed = !current.same_value?(proposed.fetch(key))
        stale   = current.staleness(metadata.stale_after_days)
        environment.update(key, proposed.fetch(key)) if changed
        metadata.record_updated(env, key, type: change["type"] || current.type, note: change.fetch("note", current.note), value_changed: changed, **author)
        activity.record(env, changed ? :updated : :edited, key: key, request: id, stale: (stale&.to_s if changed), **author)
      when "delete"
        environment.delete(key)
        metadata.record_deleted(env, key)
        activity.record(env, :deleted, key: key, request: id, **author)
      end
    end

    # Applied values now live in the credentials file, rejected ones nowhere, so
    # the sealed copy goes; the rest stays as a record of who decided what.
    def close!(status, by, note = nil)
      data.merge!("status" => status, "reviewed_by" => by, "reviewed_at" => Time.now.utc.iso8601, "review_note" => note.to_s.strip.presence).compact!
      data.delete("values")
      save!
    end
  end
end
