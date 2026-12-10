module RailsCredentialsWeb
  class Engine < ::Rails::Engine
    isolate_namespace RailsCredentialsWeb

    # Keep submitted values out of the logs, even in apps without Rails' default filters.
    initializer "rails_credentials_web.filter_parameters" do |app|
      app.config.filter_parameters << "secret.value"
    end
  end
end
