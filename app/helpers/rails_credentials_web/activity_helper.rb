module RailsCredentialsWeb
  module ActivityHelper
    ACTIVITY_ICONS = { "added" => :plus, "updated" => :edit, "edited" => :info, "deleted" => :trash, "synced" => :sync,
                       "proposed" => :note_add, "approved" => :check, "rejected" => :x }.freeze
    PROPOSED = { "add" => "adding", "update" => "changing", "delete" => "deleting" }.freeze

    def activity_icon(event) = icon(ACTIVITY_ICONS.fetch(event, :clock))

    # "Priya rotated stripe.secret_key (was Rotate now)", with the person and key
    # linking to their own filtered timelines.
    def activity_sentence(entry)
      who = entry["by"].present? ? link_to(entry["by"], activity_path(@environment, by: entry["by"]), class: "cs-log-who") : "Someone"
      key = entry["key"] && activity_key(entry["key"])

      body = case entry["event"]
             when "added"   then ["added", key]
             when "deleted" then ["deleted", key]
             when "updated"
               if entry["stale"]
                 ["rotated", key, tag.span(entry["stale"] == "error" ? "was Rotate now" : "was Rotate soon", class: "cs-badge cs-badge--#{entry["stale"]}")]
               else
                 ["changed the value of", key]
               end
             when "edited"  then ["changed the #{Array(entry["changed"]).presence&.to_sentence || 'note or type'} of", key]
             when "synced"
               keys = Array(entry["keys"])
               ["started tracking #{pluralize(keys.size, 'secret')}:", tag.span(safe_join(keys.map { |k| activity_key(k) }, ", "))]
             when "proposed" then ["proposed #{PROPOSED.fetch(entry["op"], 'changing')}", key, request_link(entry)]
             when "approved" then ["approved #{entry["proposer"]}’s request", request_link(entry)]
             when "rejected" then ["rejected #{entry["proposer"]}’s request", request_link(entry), (tag.span("“#{entry["reason"]}”", class: "cs-log-reason") if entry["reason"])]
             else [entry["event"], key]
             end
      approved = tag.span("approved by #{entry["approved_by"]}", class: "cs-log-approved") if entry["approved_by"]
      safe_join([who, *body.compact, approved].compact, " ")
    end

    def request_link(entry)
      return unless entry["request"]
      link_to(entry["title"].presence || "a change request", change_request_path(@environment, entry["request"]), class: "cs-log-request")
    end

    def activity_key(key) = link_to(tag.code(key), activity_path(@environment, key: key), class: "cs-log-key")

    # In the app's time zone (config.time_zone), like the rest of Rails.
    def activity_day(at)
      date = Time.iso8601(at).in_time_zone.to_date
      case date
      when Date.current then "Today"
      when Date.current - 1 then "Yesterday"
      else date.strftime("%b %-d, %Y")
      end
    end

    def activity_time(at, format, utc: false)
      time = Time.iso8601(at)
      (utc ? time.utc : time.in_time_zone).strftime(format)
    end
  end
end
