module RailsCredentialsWeb
  module SecretsHelper
    TYPE_GLYPHS = {
      "string"    => "abc",
      "multiline" => "¶",
      "url"       => "://",
      "number"    => "123",
      "boolean"   => "T/F",
      "list"      => "[ ]"
    }.freeze

    def type_glyph(secret)
      content_tag(:span, TYPE_GLYPHS.fetch(secret.type, "•••"), class: "cs-glyph cs-glyph--#{secret.type}", title: secret.type_label)
    end

    def secret_key_label(secret)
      parts = []
      parts << content_tag(:span, "#{secret.namespace}.", class: "cs-ns") if secret.namespace.present?
      parts << content_tag(:span, secret.name, class: "cs-leaf")
      safe_join(parts)
    end

    def secret_age(secret)
      if secret.synced?
        content_tag(:span, "tracked #{time_ago_in_words(secret.updated_at)} ago", class: "cs-age cs-age--muted",
                    title: "Tracking since #{utc(secret.updated_at)}. " \
                           "It was last changed outside Rails Credentials Web, so the real date is unknown.")
      elsif secret.tracked?
        by = " by #{secret.updated_by}" if secret.updated_by.present?
        content_tag(:span, "#{time_ago_in_words(secret.updated_at)} ago", class: "cs-age", title: "Last changed #{utc(secret.updated_at)}#{by}")
      else
        content_tag(:span, "untracked", class: "cs-age cs-age--muted",
                    title: "Added outside Rails Credentials Web, so there's no change history yet.")
      end
    end

    def staleness_badge(level)
      return unless level
      days = @stale_after_days.fetch(level.to_s)
      settings = "#{RailsCredentialsWeb::Metadata::SETTINGS_KEY} in #{RailsCredentialsWeb.config.metadata_path}"
      content_tag(:span, safe_join([icon(:clock), level == :error ? "Rotate now" : "Rotate soon"]),
                  class: "cs-badge cs-badge--#{level}",
                  title: "Value not changed in over #{days} days. Thresholds are under #{settings}; " \
                         "add this key to its ignore list if it shouldn't be rotated.")
    end

    def utc(time) = time.utc.strftime("%Y-%m-%d %H:%M UTC")

    def app_name = Rails.application.class.module_parent_name

    def icon(name)
      paths = {
        eye:    '<path d="M1.5 12s3.8-7 10.5-7 10.5 7 10.5 7-3.8 7-10.5 7S1.5 12 1.5 12Z"/><circle cx="12" cy="12" r="3"/>',
        eyeoff: '<path d="M3 3l18 18"/><path d="M10.6 5.1A10.9 10.9 0 0 1 12 5c6.7 0 10.5 7 10.5 7a18.6 18.6 0 0 1-3.2 4.2M6.6 6.6C3.4 8.6 1.5 12 1.5 12s3.8 7 10.5 7c1.9 0 3.6-.6 5-1.4"/><path d="M9.9 9.9a3 3 0 0 0 4.2 4.2"/>',
        copy:   '<rect x="9" y="9" width="12" height="12" rx="2"/><path d="M5 15H4a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2h9a2 2 0 0 1 2 2v1"/>',
        plus:   '<path d="M12 5v14M5 12h14"/>',
        edit:   '<path d="M12 20h9"/><path d="M16.5 3.5a2.1 2.1 0 0 1 3 3L7 19l-4 1 1-4Z"/>',
        sync:   '<path d="M21 12a9 9 0 0 1-15.5 6.2L3 16"/><path d="M3 21v-5h5"/><path d="M3 12a9 9 0 0 1 15.5-6.2L21 8"/><path d="M21 3v5h-5"/>',
        search: '<circle cx="11" cy="11" r="7"/><path d="m21 21-4.3-4.3"/>',
        lock:   '<rect x="4" y="11" width="16" height="10" rx="2"/><path d="M8 11V7a4 4 0 0 1 8 0v4"/>',
        info:   '<circle cx="12" cy="12" r="9"/><path d="M12 11v5"/><path d="M12 8h.01"/>',
        clock:  '<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>',
        history: '<path d="M3 12a9 9 0 1 0 3-6.7L3 8"/><path d="M3 3v5h5"/><path d="M12 7v5l3 2"/>',
        trash:  '<path d="M3 6h18"/><path d="M8 6V4h8v2"/><path d="M19 6l-1 14H6L5 6"/><path d="M10 11v6M14 11v6"/>',
        note_add: '<path d="M14 3H6a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V9z"/><path d="M14 3v6h6"/><path d="M12 12v6M9 15h6"/>',
        check:  '<path d="M20 6 9 17l-5-5"/>',
        x:      '<path d="M18 6 6 18M6 6l12 12"/>',
        key:    '<circle cx="7.5" cy="15.5" r="4.5"/><path d="m10.7 12.3 9.8-9.8M17 6l3 3M14.5 8.5l2 2"/>'
      }
      %(<svg class="cs-icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">#{paths.fetch(name)}</svg>).html_safe
    end
  end
end
