module RailsCredentialsWeb
  module RequestsHelper
    OPS = { "add" => ["+", "add"], "update" => ["~", "change"], "delete" => ["−", "remove"] }.freeze

    # "+ sendgrid.api_key", "~ stripe.secret_key", "− mailgun.api_key"
    def change_chip(change)
      sign, word = OPS.fetch(change["op"])
      tag.span(class: "cs-op cs-op--#{change["op"]}", title: "#{word} #{change["key"]}") { safe_join([sign, " ", tag.code(change["key"])]) }
    end

    def request_status(request)
      tag.span(request.status.capitalize, class: "cs-status cs-status--#{request.status}")
    end
  end
end
