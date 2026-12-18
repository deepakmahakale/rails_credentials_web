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

    def metadata
      @metadata ||= Metadata.current
    end

    def activity
      @activity ||= Activity.current
    end

    def set_environments
      @environments = Environment.all
    end

    def set_environment
      @environment = find_environment
    end

    def find_environment
      @environments.find { |e| e.name == params[:env] } or raise ActionController::RoutingError, "No credentials file named #{params[:env]}"
    end

    def ensure_readable
      problem = @environment.problem
      redirect_to environment_path(@environment), alert: problem if problem
    end
  end
end
