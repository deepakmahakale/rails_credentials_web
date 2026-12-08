require "time"
require "uri"

module CredentialsStudio
  # One leaf value in a credentials file, addressed by its dotted path
  # (e.g. "aws.access_key_id"), plus its non-secret metadata.
  class Secret
    TYPES = {
      "string"    => "String",
      "multiline" => "Multiline",
      "url"       => "URL",
      "number"    => "Number",
      "boolean"   => "Boolean"
    }.freeze

    attr_reader :key, :meta

    def initialize(key:, value:, meta: {})
      @key   = key
      @value = value
      @meta  = meta || {}
    end

    # The raw value. Only the reveal endpoint should call this.
    def value
      @value
    end

    def segments  = key.split(".")
    def name      = segments.last
    def namespace = segments[0...-1].join(".")
    def note      = meta["note"].presence

    def type
      t = meta["type"]
      TYPES.key?(t) ? t : self.class.infer_type(@value)
    end

    def type_label = TYPES.fetch(type, type.to_s.capitalize)

    def tracked? = meta["updated_at"].present?

    def updated_at = parse_time(meta["updated_at"])
    def updated_by = meta["updated_by"]

    def stale?(after = CredentialsStudio.config.stale_after)
      updated_at.present? && updated_at < Time.now - after
    end

    # Value as it should be shown when revealed in the UI.
    def display_value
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
