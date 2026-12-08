module CredentialsStudio
  module SecretsHelper
    TYPE_GLYPHS = {
      "string"    => "abc",
      "multiline" => "¶",
      "url"       => "://",
      "number"    => "123",
      "boolean"   => "T/F"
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
      if secret.tracked?
        by = secret.updated_by.present? ? " by #{secret.updated_by}" : ""
        content_tag(:span, "#{time_ago_in_words(secret.updated_at)} ago",
                    class: "cs-age", title: "Last changed #{secret.updated_at.utc.strftime('%Y-%m-%d %H:%M UTC')}#{by}")
      else
        content_tag(:span, "untracked", class: "cs-age cs-age--muted",
                    title: "Added outside Credentials Studio, so there's no change history yet.")
      end
    end

    def app_name
      Rails.application.class.respond_to?(:module_parent_name) ? Rails.application.class.module_parent_name : Rails.application.class.parent_name
    end

    def icon(name)
      paths = {
        eye:    '<path d="M1.5 12s3.8-7 10.5-7 10.5 7 10.5 7-3.8 7-10.5 7S1.5 12 1.5 12Z"/><circle cx="12" cy="12" r="3"/>',
        eyeoff: '<path d="M3 3l18 18"/><path d="M10.6 5.1A10.9 10.9 0 0 1 12 5c6.7 0 10.5 7 10.5 7a18.6 18.6 0 0 1-3.2 4.2M6.6 6.6C3.4 8.6 1.5 12 1.5 12s3.8 7 10.5 7c1.9 0 3.6-.6 5-1.4"/><path d="M9.9 9.9a3 3 0 0 0 4.2 4.2"/>',
        copy:   '<rect x="9" y="9" width="12" height="12" rx="2"/><path d="M5 15H4a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2h9a2 2 0 0 1 2 2v1"/>',
        plus:   '<path d="M12 5v14M5 12h14"/>',
        search: '<circle cx="11" cy="11" r="7"/><path d="m21 21-4.3-4.3"/>',
        lock:   '<rect x="4" y="11" width="16" height="10" rx="2"/><path d="M8 11V7a4 4 0 0 1 8 0v4"/>',
        note:   '<path d="M21 12a8 8 0 0 1-11.6 7.1L3 21l1.9-6.4A8 8 0 1 1 21 12Z"/>',
        clock:  '<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>',
        key:    '<circle cx="7.5" cy="15.5" r="4.5"/><path d="m10.7 12.3 9.8-9.8M17 6l3 3M14.5 8.5l2 2"/>'
      }
      %(<svg class="cs-icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">#{paths.fetch(name)}</svg>).html_safe
    end
  end
end
