module CredentialsStudio
  class ApplicationController < ActionController::Base
    protect_from_forgery with: :exception
    layout "credentials_studio/application"

    before_action :authorize_studio!
    after_action :no_store

    private

    def authorize_studio!
      return if CredentialsStudio.config.authorize.call(self)

      render plain: "Credentials Studio is not available here. " \
                    "By default it only runs in development, from localhost. " \
                    "See CredentialsStudio.config.authorize to change that.",
             status: :forbidden
    end

    # Pages here can contain secrets; keep them out of every cache.
    def no_store
      response.headers["Cache-Control"] = "no-store"
    end

    def current_studio_user
      CredentialsStudio.config.current_user.call(self)
    end
  end
end
