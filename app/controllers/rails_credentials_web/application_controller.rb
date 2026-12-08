module RailsCredentialsWeb
  class ApplicationController < ActionController::Base
    protect_from_forgery with: :exception
    layout "rails_credentials_web/application"

    before_action :authorize_credentials_web!
    after_action :no_store

    private

    def authorize_credentials_web!
      return if RailsCredentialsWeb.config.authorize.call(self)

      render plain: "Rails Credentials Web is not available here. " \
                    "By default it only runs in development, from localhost. " \
                    "See RailsCredentialsWeb.config.authorize to change that.",
             status: :forbidden
    end

    # Pages here can contain secrets; keep them out of every cache.
    def no_store
      response.headers["Cache-Control"] = "no-store"
    end

    def current_credentials_user
      RailsCredentialsWeb.config.current_user.call(self)
    end
  end
end
