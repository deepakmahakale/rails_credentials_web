require "yaml"
require "pathname"

module CredentialsStudio
  # One encrypted credentials file: config/credentials.yml.enc ("default")
  # or config/credentials/<name>.yml.enc, plus the key that opens it.
  class Environment
    KEY_SEGMENT = /\A[A-Za-z_][A-Za-z0-9_]*\z/

    class InvalidSecret < Error; end

    attr_reader :name, :content_path, :key_path

    def self.all(root = Rails.root)
      root = Pathname(root)
      list = []
      shared = new("default", root.join("config/credentials.yml.enc"), root.join("config/master.key"))
      list << shared if shared.exists?
      Dir[root.join("config/credentials/*.yml.enc").to_s].sort.each do |path|
        env = File.basename(path, ".yml.enc")
        list << new(env, Pathname(path), root.join("config/credentials/#{env}.key"))
      end
      list
    end

    def self.find(name, root = Rails.root)
      all(root).find { |env| env.name == name }
    end

    def initialize(name, content_path, key_path)
      @name         = name
      @content_path = Pathname(content_path)
      @key_path     = Pathname(key_path)
    end

    def to_param = name
    def label    = name == "default" ? "shared" : name
    def exists?  = content_path.exist?

    def relative_path
      content_path.relative_path_from(Rails.root).to_s
    rescue ArgumentError
      content_path.to_s
    end

    def locked?
      encrypted.key.nil?
    end

    # Why the file can't be read, or nil if it can.
    def problem
      return "No key found. Add #{key_path.basename} or set RAILS_MASTER_KEY." if locked?
      data
      nil
    rescue ActiveSupport::MessageEncryptor::InvalidMessage
      "The key doesn't decrypt this file (wrong key?)."
    rescue Psych::SyntaxError => e
      "The decrypted file isn't valid YAML: #{e.message}"
    end

    def secrets(metadata)
      flatten(data).map do |key, value|
        Secret.new(key: key, value: value, meta: metadata.for(name, key))
      end
    end

    def secret(key, metadata)
      segments = key.to_s.split(".")
      raise KeyError, key unless present_at?(data, segments)
      Secret.new(key: key, value: dig(data, segments), meta: metadata.for(name, key))
    end

    # Adds a brand-new secret. Refuses to overwrite an existing one.
    # Returns true if the file had to be fully rewritten (which drops YAML comments).
    def add(key, value)
      segments = validate_new_key!(key)
      nested   = segments.reverse.inject(value) { |acc, seg| { seg => acc } }

      # First try an in-place text edit so existing comments and layout survive;
      # every candidate is re-parsed and checked before anything is written.
      new_raw, rewritten = nil, false
      candidate = insert_as_text(segments, value)
      new_raw = candidate if candidate && written_correctly?(candidate, segments, value)

      unless new_raw
        merged = deep_dup(data)
        deep_set(merged, segments, value)
        new_raw   = dump(merged)
        rewritten = raw.to_s.match?(/^\s*#/)
        raise Error, "Couldn't serialize the new secret safely; nothing was written." unless written_correctly?(new_raw, segments, value)
      end

      encrypted.write(new_raw)
      reset!
      rewritten
    end

    private

    def encrypted
      @encrypted ||= ActiveSupport::EncryptedConfiguration.new(
        config_path: content_path,
        key_path: key_path,
        env_key: "RAILS_MASTER_KEY",
        raise_if_missing_key: false
      )
    end

    def raw
      @raw ||= encrypted.read
    end

    def data
      @data ||= begin
        parsed = parse(raw)
        parsed.is_a?(Hash) ? parsed : {}
      end
    end

    def reset!
      @raw = @data = nil
    end

    def parse(text)
      return nil if text.to_s.strip.empty?
      YAML.respond_to?(:unsafe_load) ? YAML.unsafe_load(text) : YAML.load(text)
    end

    def dump(hash)
      YAML.dump(hash).sub(/\A---\s*\n/, "")
    end

    # Inserts the new key into the YAML text at the end of its deepest existing
    # parent block (or at the end of the file for a new top-level key).
    # Returns nil when the layout is too unusual to edit safely.
    def insert_as_text(segments, value)
      lines = raw.to_s.lines
      lines[-1] = lines[-1] + "\n" if lines.any? && !lines[-1].end_with?("\n")
      content = ->(l) { l.strip != "" && !l.lstrip.start_with?("#") && l.strip != "---" }
      indent  = ->(l) { l[/\A */].size }

      from, to, parent_indent = 0, lines.size, -1
      existing = segments.take_while.with_index { |_, i| key?(dig_parent(segments, i), segments[i]) }
      existing.each do |seg|
        child_indent = lines[from...to].find(&content)&.then(&indent)
        return nil unless child_indent && child_indent > parent_indent
        pattern = /\A {#{child_indent}}(?::?#{Regexp.escape(seg)}|"#{Regexp.escape(seg)}"|'#{Regexp.escape(seg)}'):[ \t]*(#.*)?\n\z/
        i = (from...to).find { |n| lines[n].match?(pattern) }
        return nil unless i # e.g. flow style `aws: {a: 1}` — fall back
        block_end = ((i + 1)...to).find { |n| content.(lines[n]) && indent.(lines[n]) <= child_indent } || to
        from, to, parent_indent = i + 1, block_end, child_indent
      end

      remaining = segments.drop(existing.size)
      nested    = remaining.reverse.inject(value) { |acc, seg| { seg => acc } }
      body_indent = existing.empty? ? 0 : (lines[from...to].find(&content)&.then(&indent) || parent_indent + 2)
      snippet = dump(nested).lines.map { |l| l.strip.empty? ? l : (" " * body_indent) + l }

      last_content = (from...to).select { |n| content.(lines[n]) }.max
      at = existing.empty? ? lines.size : (last_content ? last_content + 1 : from)
      lines.insert(at, *snippet).join
    end

    def dig_parent(segments, i)
      i.zero? ? data : dig(data, segments.first(i))
    end

    def written_correctly?(text, segments, value)
      parsed = parse(text)
      return false unless parsed.is_a?(Hash) && present_at?(parsed, segments) && dig(parsed, segments) == value

      # Every pre-existing secret must survive untouched (an empty `parent: {}`
      # that now holds the new key is the one allowed difference).
      new_key = segments.join(".")
      before  = flatten(data).reject { |k, v| v == {} && new_key.start_with?("#{k}.") }.to_h
      after   = flatten(parsed).reject { |k, _| k == new_key }.to_h
      before == after
    rescue Psych::SyntaxError
      false
    end

    def validate_new_key!(key)
      segments = key.to_s.strip.split(".", -1)
      if segments.empty? || segments.any? { |s| !s.match?(KEY_SEGMENT) }
        raise InvalidSecret, "Use letters, digits and underscores, with dots for nesting (e.g. aws.access_key_id)."
      end

      node = data
      segments.each_with_index do |seg, i|
        break unless key?(node, seg)
        child = fetch(node, seg)
        if i == segments.size - 1
          raise InvalidSecret, "#{segments.join('.')} already exists. Editing comes in a later version."
        elsif !child.is_a?(Hash)
          raise InvalidSecret, "#{segments[0..i].join('.')} already holds a value, so it can't have nested keys."
        end
        node = child
      end
      segments
    end

    # Keys may be strings or symbols in hand-written YAML; respect whichever is there.
    def key?(hash, seg)   = hash.is_a?(Hash) && (hash.key?(seg) || hash.key?(seg.to_sym))
    def fetch(hash, seg)  = hash.key?(seg) ? hash[seg] : hash[seg.to_sym]
    def real_key(hash, seg) = hash.key?(seg.to_sym) && !hash.key?(seg) ? seg.to_sym : seg

    def present_at?(hash, segments)
      segments.all? do |seg|
        next false unless key?(hash, seg)
        hash = fetch(hash, seg)
        true
      end
    end

    def dig(hash, segments)
      segments.inject(hash) { |node, seg| fetch(node, seg) }
    end

    def deep_set(hash, segments, value)
      *parents, leaf = segments
      node = parents.inject(hash) do |h, seg|
        k = real_key(h, seg)
        h[k] = {} unless h[k].is_a?(Hash)
        h[k]
      end
      node[real_key(node, leaf)] = value
    end

    def deep_dup(obj)
      Marshal.load(Marshal.dump(obj))
    end

    def flatten(hash, prefix = nil)
      hash.each_with_object([]) do |(k, v), out|
        path = [prefix, k.to_s].compact.join(".")
        if v.is_a?(Hash) && v.any?
          out.concat(flatten(v, path))
        else
          out << [path, v]
        end
      end
    end
  end
end
