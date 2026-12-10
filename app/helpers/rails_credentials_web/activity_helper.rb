module RailsCredentialsWeb
  module ActivityHelper
    ACTIVITY_ICONS = { "added" => :plus, "updated" => :edit, "edited" => :info, "deleted" => :trash, "synced" => :sync }.freeze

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
             when "edited"  then ["changed the #{Array(entry["changed"]).to_sentence} of", key]
             when "synced"
               keys = Array(entry["keys"])
               ["started tracking #{pluralize(keys.size, 'secret')}:", tag.span(safe_join(keys.map { |k| activity_key(k) }, ", "))]
             else [entry["event"], key]
             end
      safe_join([who, *body.compact], " ")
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
