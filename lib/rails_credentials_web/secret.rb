require "time"
require "uri"

module RailsCredentialsWeb
  # One leaf value in a credentials file, addressed by its dotted path
  # (e.g. "aws.access_key_id"), plus its non-secret metadata.
  class Secret
    TYPES = {
      "string"    => "String",
      "multiline" => "Multiline",
      "url"       => "URL",
      "number"    => "Number",
      "boolean"   => "Boolean",
      "list"      => "List"
    }.freeze

    attr_reader :key, :value, :meta

    def initialize(key:, value:, meta: {})
      @key   = key
      @value = value
      @meta  = meta || {}
    end

    # 1 == 1.0 in Ruby, but "1", 1 and 1.0 are different values in YAML.
    def same_value?(other) = value == other && value.class == other.class

    def segments  = key.split(".")
    def name      = segments.last
    def namespace = segments[0...-1].join(".")
    def note      = meta["note"].presence

    # The stored type, unless it no longer fits the value: a list is always "list"
    # (older versions recorded lists as "string"), and "list" on a non-list is ignored.
    def type
      return "list" if @value.is_a?(Array)
      t = meta["type"]
      TYPES.key?(t) && t != "list" ? t : self.class.infer_type(@value)
    end

    def type_label = TYPES.fetch(type, type.to_s.capitalize)

    def tracked? = meta["updated_at"].present?

    def updated_at = parse_time(meta["updated_at"])
    def updated_by = meta["updated_by"]

    # Picked up by "Sync" rather than changed here, so updated_at is only when tracking began.
    def synced?    = meta["synced_at"].present?

    # Nested groups and lists of anything but text stay with bin/rails credentials:edit.
    def editable?  = !@value.is_a?(Hash) && (!@value.is_a?(Array) || text_list?)

    def text_list? = @value.is_a?(Array) && @value.all?(String)

    # :error, :warning or nil, given Metadata#stale_after_days. Untracked secrets
    # have no date, so they're never flagged; nor are keys matching an ignore
    # pattern (`*` matches across dots, so `aws.*` covers aws.s3.key too).
    def staleness(stale_after_days)
      return unless updated_at
      return if stale_after_days.fetch("ignore").any? { |pattern| File.fnmatch?(pattern, key) }
      age_days = (Time.now - updated_at) / 86_400
      %w[error warning].find { |level| age_days > stale_after_days.fetch(level) }&.to_sym
    end

    # Value as it should be shown when revealed in the UI.
    def display_value
      return @value.join("\n") if text_list? # one item per line, as the edit box takes it

      case @value
      when Hash, Array then JSON.pretty_generate(@value)
      when nil then ""
      else @value.to_s
      end
    end

    def self.infer_type(value)
      case value
      when Integer, Float then "number"
      when true, false then "boolean"
      when Array then "list"
      when String
        if value.include?("\n") then "multiline"
        elsif value.match?(%r{\A[a-z][a-z0-9+.\-]*://\S+\z}i) then "url"
        else "string"
        end
      else "string"
      end
    end

    # Turns form input into the Ruby value that will be written to YAML.
    def self.coerce(raw, type)
      raw = raw.to_s
      case type
      when "string"
        raise ArgumentError, "Value can't be blank" if raw.empty?
        raw
      when "multiline"
        raise ArgumentError, "Value can't be blank" if raw.strip.empty?
        raw.gsub("\r\n", "\n")
      when "url"
        uri = URI.parse(raw.strip)
        raise ArgumentError, "That doesn't look like a URL (it needs a scheme, e.g. postgres://)" unless uri.scheme
        raw.strip
      when "number"
        str = raw.strip
        if str.match?(/\A-?\d+\z/) then Integer(str, 10)
        elsif str.match?(/\A-?\d+\.\d+\z/) then Float(str)
        else raise ArgumentError, "Value must be a number"
        end
      when "boolean"
        { "true" => true, "false" => false }.fetch(raw.strip.downcase) { raise ArgumentError, "Choose true or false" }
      when "list"
        raw.gsub("\r\n", "\n").lines.map(&:strip).reject(&:empty?) # one item per line; blank lines are dropped
      else
        raise ArgumentError, "Unknown type #{type.inspect}"
      end
    rescue URI::InvalidURIError
      raise ArgumentError, "That doesn't look like a URL"
    end

    private

    def parse_time(value)
      value.is_a?(Time) ? value : Time.iso8601(value.to_s)
    rescue ArgumentError
      nil
    end
  end
end
