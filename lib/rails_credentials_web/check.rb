module RailsCredentialsWeb
  # `bin/rails rails_credentials_web:check`, for CI. It needs no keys: it reads only
  # the metadata file and the change request files.
  #
  # Fails when a secret is flagged "Rotate now" or a change request is still
  # pending; "Rotate soon" secrets are listed but don't fail the check.
  class Check
    def self.run(out = $stdout)
      metadata = Metadata.current
      settings = metadata.stale_after_days
      flagged  = { error: [], warning: [] }
      metadata.each_secret do |env, key, entry|
        level = Secret.new(key: key, value: nil, meta: entry).staleness(settings)
        flagged[level] << "#{env}: #{key} (last changed #{entry["updated_at"].to_s[0, 10]})" if level
      end
      pending = ChangeRequest.all.select(&:pending?)

      report(out, "Rotate now (changed over #{settings["error"]} days ago)", flagged[:error])
      report(out, "Rotate soon (changed over #{settings["warning"]} days ago)", flagged[:warning])
      report(out, "Pending change requests", pending.map { |r| "#{r.env}: #{r.title} by #{r.by} (#{r.relative_path})" })
      ok = flagged[:error].empty? && pending.empty?
      out.puts(ok ? "Credentials check passed." : "Credentials check failed.")
      ok
    end

    def self.report(out, heading, lines)
      return if lines.empty?
      out.puts "#{heading}:"
      lines.each { |line| out.puts "  #{line}" }
    end
  end
end
