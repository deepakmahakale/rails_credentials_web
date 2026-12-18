require "yaml"
require "pathname"
require "openssl"
require "json"

module RailsCredentialsWeb
  # One encrypted credentials file: config/credentials.yml.enc ("default")
  # or config/credentials/<name>.yml.enc, plus the key that opens it.
  class Environment
    NAME        = /[\w-]+/ # file names we list; also the route constraint for :env
    KEY_SEGMENT = /\A[A-Za-z_][A-Za-z0-9_]*\z/

    attr_reader :name, :content_path, :key_path

    def self.all(root = Rails.root)
      root   = Pathname(root)
      shared = new("default", root.join("config/credentials.yml.enc"), root.join("config/master.key"))
      named  = Dir[root.join("config/credentials/*.yml.enc").to_s].sort.filter_map do |path|
        name = File.basename(path, ".yml.enc")
        new(name, path, root.join("config/credentials/#{name}.key")) if name.match?(/\A#{NAME}\z/)
      end
      [(shared if shared.content_path.exist?), *named].compact
    end

    def initialize(name, content_path, key_path)
      @name         = name
      @content_path = Pathname(content_path)
      @key_path     = Pathname(key_path)
    end

    def to_param = name
    def label    = name == "default" ? "shared" : name

    def relative_path = relative(content_path)

    # Where this file's key comes from: its own key file, else RAILS_MASTER_KEY.
    # Rails reads RAILS_MASTER_KEY first, but only for the one file it's using;
    # every tab is open here, so a file's own key has to win.
    def key_source
      if key_path.exist? then relative(key_path)
      elsif ENV["RAILS_MASTER_KEY"].present? then "RAILS_MASTER_KEY"
      end
    end

    def locked? = key_source.nil?

    # Why the file can't be read, or nil if it can.
    def problem
      return "No key found. Add #{key_path.basename} or set RAILS_MASTER_KEY." if locked?
      data
      nil
    rescue ActiveSupport::MessageEncryptor::InvalidMessage, ActiveSupport::EncryptedFile::InvalidKeyLengthError,
           ArgumentError # OpenSSL's "key must be 16 bytes"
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
      write!(insert_as_text(segments, value), with_value(segments, value)) { |text| written_correctly?(text, segments, value) }
    end

    # Changes the value of an existing secret.
    # Returns true if the file had to be fully rewritten (which drops YAML comments).
    def update(key, value)
      segments = validate_existing_key!(key)
      write!(replace_as_text(segments, value), with_value(segments, value)) { |text| written_correctly?(text, segments, value) }
    end

    # Removes a secret, and any parent keys it leaves empty.
    # Returns true if the file had to be fully rewritten (which drops YAML comments).
    def delete(key)
      segments = validate_deletable_key!(key)
      write!(delete_as_text(segments), without(segments)) { |text| deleted_correctly?(text, segments) }
    end

    # Would this change be accepted right now? Raises InvalidSecret if not; writes nothing.
    def check!(op, key)
      case op.to_s
      when "add"    then validate_new_key!(key)
      when "update" then validate_existing_key!(key)
      when "delete" then validate_deletable_key!(key)
      else raise InvalidSecret, "Unknown change #{op.inspect}."
      end
    rescue KeyError
      raise InvalidSecret, "#{key} no longer exists in #{relative_path}."
    end

    # Values proposed in a change request are sealed with this file's own key, so
    # only people who can open the file can read them. JSON, never Marshal: request
    # files arrive through pull requests.
    def seal(values) = encryptor.encrypt_and_sign(values)
    def unseal(blob) = encryptor.decrypt_and_verify(blob)

    # A fingerprint of one key's current value (or of its absence), so a change
    # request can tell whether *its* keys changed since it was proposed. It's an
    # HMAC with this file's own key: unlike a plain hash it can't be used to guess
    # short values like `true` or `25`.
    def fingerprint(key)
      segments = key.to_s.split(".")
      state = present_at?(data, segments) ? ["value", dig(data, segments)] : ["absent"]
      OpenSSL::HMAC.hexdigest("SHA256", [encrypted.key].pack("H*"), JSON.generate(state))
    end

    private

    def encrypted
      @encrypted ||= ActiveSupport::EncryptedConfiguration.new(
        config_path: content_path,
        key_path: key_path,
        env_key: key_path.exist? ? "" : "RAILS_MASTER_KEY", # ENV[""] is always nil, so the key file is used
        raise_if_missing_key: false
      )
    end

    def encryptor
      ActiveSupport::MessageEncryptor.new([encrypted.key].pack("H*"), cipher: ActiveSupport::EncryptedFile::CIPHER, serializer: :json)
    end

    def relative(path)
      path.relative_path_from(Rails.root).to_s
    rescue ArgumentError
      path.to_s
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

    # Writes the first candidate (an in-place text edit, so comments and layout
    # survive) that the block accepts as exactly the intended change; otherwise
    # dumps `fallback`, the changed data, as a whole new file. Every candidate is
    # checked before anything is written.
    def write!(candidates, fallback, &correct)
      rewritten = false
      new_raw   = Array(candidates).find(&correct)

      unless new_raw
        new_raw   = dump(fallback)
        rewritten = raw.to_s.match?(/^\s*#/)
        raise Error, "Couldn't write the change safely; nothing was written." unless correct.(new_raw)
      end

      encrypted.write(new_raw)
      reset!
      rewritten
    end

    def with_value(segments, value) = data.deep_dup.tap { |copy| deep_set(copy, segments, value) }
    def without(segments)           = data.deep_dup.tap { |copy| deep_delete(copy, segments) }

    def reset!
      @raw = @data = nil
    end

    # The app's own credentials, loaded the way Rails loads them (symbols, dates, aliases).
    # Never pass this text a user typed: use YAML.safe_load for that.
    def parse(text)
      YAML.unsafe_load(text) unless text.to_s.strip.empty?
    end

    def dump(hash)
      YAML.dump(hash).sub(/\A---\s*\n/, "")
    end

    # Inserts the new key into the YAML text at the end of its deepest existing
    # parent block (or at the end of the file for a new top-level key).
    # Returns nil when the layout is too unusual to edit safely.
    def insert_as_text(segments, value)
      lines    = text_lines
      existing = segments.take_while.with_index { |_, i| key?(dig_parent(segments, i), segments[i]) }
      from, to, parent_indent = block_for(lines, existing)
      return nil unless from

      remaining = segments.drop(existing.size)
      nested    = remaining.reverse.inject(value) { |acc, seg| { seg => acc } }
      body_indent = existing.empty? ? 0 : (child_indent(lines, from, to) || parent_indent + 2)
      yaml = dump(nested)
      yaml = yaml.gsub(/^( *)- /, '\1  - ') if value.is_a?(Array) # `key:\n  - item`, the usual hand-written style
      snippet = indented(yaml, body_indent)

      last_content = (from...to).select { |n| content_line?(lines[n]) }.max
      at = existing.empty? ? lines.size : (last_content ? last_content + 1 : from)
      lines.insert(at, *snippet).join
    end

    # Swaps the lines holding an existing leaf's value (the key line plus any
    # block-scalar or continuation lines under it) and leaves the rest alone.
    # Returns nil when the layout is too unusual to edit safely.
    def replace_as_text(segments, value)
      lines = text_lines
      i, value_end, leaf_indent = leaf_span(lines, segments)
      return nil unless i
      leaf = segments.last

      # Keep the key exactly as written (`:key:`, `"key":`) and only swap what follows it.
      key_text = lines[i][key_line(leaf, leaf_indent, "")]
      if value.is_a?(Array) && lines[i][key_text.size..].lstrip.start_with?("[")
        # A list written as `[a, b]` stays on one line.
        first, rest = "#{key_text} #{flow_list(value)}\n", []
      else
        first, *rest = dump({ leaf => value }).lines
        first = key_text + first.sub(/\A(?:"[^"]*"|'[^']*'|[^:\s]+):/, "")
      end
      # A `- item` list keeps the dash indent it already had (indented or level with the key).
      dash_indent = ((i + 1)...value_end).map { |n| lines[n] }.find { |l| list_item?(l) }&.then { |l| indent_of(l) }
      rest_indent = value.is_a?(Array) ? (dash_indent || leaf_indent + 2) : leaf_indent
      snippet = [first, *indented(rest.join, rest_indent)]

      # A one-line value keeps the line's inline comment.
      comment = inline_comment(lines[i], dig(data, segments)) if rest.empty?
      candidates = []
      candidates << (lines[0...i] + [first.chomp + comment + "\n"] + lines[value_end..]).join if comment
      candidates << (lines[0...i] + snippet + lines[value_end..]).join
    end

    # Removes the leaf's lines, then any parent key whose block is left empty,
    # deepest first. Comments and blank lines around them stay.
    def delete_as_text(segments)
      lines = text_lines
      i, value_end, = leaf_span(lines, segments)
      return nil unless i

      lines.slice!(i...value_end)
      (segments.size - 1).downto(1) do |depth|
        from, to, = block_for(lines, segments.first(depth))
        return nil unless from
        break if (from...to).any? { |n| content_line?(lines[n]) }
        lines.delete_at(from - 1)
      end
      lines.join
    end

    # [first line, line after the value, indent] of an existing leaf: the key line
    # plus any block-scalar, continuation or `- item` lines under it. Nil when the
    # layout is too unusual to edit as text.
    def leaf_span(lines, segments)
      *parents, leaf = segments
      from, to, = block_for(lines, parents)
      return nil unless from

      leaf_indent = child_indent(lines, from, to)
      return nil unless leaf_indent
      i = (from...to).find { |n| lines[n].match?(key_line(leaf, leaf_indent, "(?:[ \\t]|\\n)")) }
      return nil unless i

      # The value runs until the next line at the key's indent or less, except that
      # `- item` lines may sit at the key's own indent (`key:\n- a`).
      value_end = ((i + 1)...to).find do |n|
        content_line?(lines[n]) && indent_of(lines[n]) <= leaf_indent && !(indent_of(lines[n]) == leaf_indent && list_item?(lines[n]))
      end || to
      value_end -= 1 while value_end > i + 1 && !content_line?(lines[value_end - 1]) # keep trailing blanks/comments
      [i, value_end, leaf_indent]
    end

    # Walks down a chain of block-style parent keys. Returns the line range holding
    # the last parent's children and that parent's indent ([0, size, -1] for the
    # top level), or nil for layouts we won't edit as text (e.g. `aws: {a: 1}`).
    def block_for(lines, parents)
      from, to, parent_indent = 0, lines.size, -1
      parents.each do |seg|
        indent = child_indent(lines, from, to)
        return nil unless indent && indent > parent_indent
        i = (from...to).find { |n| lines[n].match?(key_line(seg, indent, "[ \\t]*(#.*)?\\n\\z")) }
        return nil unless i
        block_end = ((i + 1)...to).find { |n| content_line?(lines[n]) && indent_of(lines[n]) <= indent } || to
        from, to, parent_indent = i + 1, block_end, indent
      end
      [from, to, parent_indent]
    end

    # The trailing `# ...` of a `key: value # ...` line: the first ` #` before which
    # the line still parses to the old value (so a `#` inside quotes doesn't count).
    def inline_comment(line, old_value)
      line = line.chomp
      starts = line.to_enum(:scan, /[ \t]+#/).map { Regexp.last_match.begin(0) }
      at = starts.find do |n|
        parsed = parse(line[0...n].lstrip) rescue nil
        parsed.is_a?(Hash) && parsed.values.first == old_value
      end
      line[at..] if at
    end

    def text_lines
      lines = raw.to_s.lines
      lines[-1] = lines[-1] + "\n" if lines.any? && !lines[-1].end_with?("\n")
      lines
    end

    def key_line(seg, indent, rest)
      s = Regexp.escape(seg)
      /\A {#{indent}}(?::?#{s}|"#{s}"|'#{s}'):#{rest}/
    end

    def list_item?(line) = line.lstrip.match?(/\A-(?:[ \t]|$)/)

    # `[a, b]`, leaving each item unquoted where YAML reads it back as the same
    # text, and quoting the rest (`"a, b"`, `"yes"`, `"123"`).
    def flow_list(items)
      "[" + items.map { |item| flow_scalar(item) }.join(", ") + "]"
    end

    def flow_scalar(item)
      plain = !item.match?(/[,\[\]{}#"']/) && item == item.strip && !item.empty? &&
              (YAML.safe_load("[#{item}]") rescue nil) == [item] # typed by the user: never unsafe_load
      plain ? item : item.to_json
    end

    def content_line?(line) = line.strip != "" && !line.lstrip.start_with?("#") && line.strip != "---"
    def indent_of(line)     = line[/\A */].size
    def child_indent(lines, from, to) = lines[from...to].find { |l| content_line?(l) }&.then { |l| indent_of(l) }
    def indented(yaml, indent)        = yaml.lines.map { |l| l.strip.empty? ? l : (" " * indent) + l }

    def dig_parent(segments, i)
      i.zero? ? data : dig(data, segments.first(i))
    end

    def written_correctly?(text, segments, value)
      parsed = parse(text)
      return false unless parsed.is_a?(Hash) && present_at?(parsed, segments) && dig(parsed, segments) == value

      # Every other secret must survive untouched (an empty `parent: {}` that
      # now holds a new key is the one allowed difference).
      new_key = segments.join(".")
      before  = flatten(data).reject { |k, v| k == new_key || (v == {} && new_key.start_with?("#{k}.")) }.to_h
      after   = flatten(parsed).reject { |k, _| k == new_key }.to_h
      before == after
    rescue Psych::Exception # syntax errors, and aliases whose anchor the edit removed
      false
    end

    # The key is gone and every other secret is untouched (parents the delete
    # emptied disappear too, since only leaves are compared).
    def deleted_correctly?(text, segments)
      parsed = parse(text) || {}
      return false unless parsed.is_a?(Hash) && !present_at?(parsed, segments)

      gone = segments.join(".")
      flatten(parsed).to_h == flatten(data).reject { |k, _| k == gone }.to_h
    rescue Psych::Exception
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
          raise InvalidSecret, "#{segments.join('.')} already exists. Use its edit button to change it."
        elsif !child.is_a?(Hash)
          raise InvalidSecret, "#{segments[0..i].join('.')} already holds a value, so it can't have nested keys."
        end
        node = child
      end
      segments
    end

    def validate_existing_key!(key)
      segments = key.to_s.strip.split(".", -1)
      raise KeyError, key unless segments.any? && present_at?(data, segments)

      secret = Secret.new(key: key, value: dig(data, segments))
      raise InvalidSecret, "#{key} is a group of keys or a list with non-text items, so it can't be edited here." unless secret.editable?
      segments
    end

    def validate_deletable_key!(key)
      segments = key.to_s.strip.split(".", -1)
      raise KeyError, key unless segments.any? && present_at?(data, segments)
      raise InvalidSecret, "#{key} is a group of keys. Delete its secrets one by one." if dig(data, segments).is_a?(Hash) && dig(data, segments).any?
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

    # Removes the leaf, then each parent hash the removal left empty.
    def deep_delete(hash, segments)
      *parents, leaf = segments
      nodes = parents.inject([hash]) { |chain, seg| chain << fetch(chain.last, seg) }
      nodes.last.delete(real_key(nodes.last, leaf))
      parents.each_index.reverse_each do |depth|
        break unless nodes[depth + 1].empty?
        nodes[depth].delete(real_key(nodes[depth], parents[depth]))
      end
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
