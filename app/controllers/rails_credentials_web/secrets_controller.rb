module RailsCredentialsWeb
  class SecretsController < ApplicationController
    before_action :set_environments
    before_action :set_environment, except: :index
    before_action :ensure_readable, only: %i[create update sync]

    def index
      @environment = params[:env] ? find_environment : default_environment
      return render(:empty) unless @environment

      load_secrets
    end

    # Values are never rendered into the page; the UI fetches them one at a
    # time when you click reveal, copy or edit.
    def reveal
      secret = @environment.secret(params.require(:key), metadata)
      render json: { key: secret.key, value: secret.display_value }
    rescue KeyError
      head :not_found
    end

    def create
      rewritten = @environment.add(key, value)
      metadata.record_created(@environment.name, key, type: type, note: note, by: current_credentials_user)
      redirect_to environment_path(@environment, added: key), notice: saved_notice("Added #{key} to", rewritten)
    rescue ArgumentError, Environment::InvalidSecret => e
      render_form e
    end

    def update
      changed   = !@environment.secret(key, metadata).same_value?(value)
      rewritten = changed && @environment.update(key, value)
      metadata.record_updated(@environment.name, key, type: type, note: note, by: current_credentials_user, value_changed: changed)

      notice = changed ? saved_notice("Updated #{key} in", rewritten) : "Saved the type and note for #{key}. The value didn't change."
      redirect_to environment_path(@environment, changed: key), notice: notice
    rescue KeyError
      redirect_to environment_path(@environment), alert: "#{key} no longer exists in #{@environment.relative_path}."
    rescue ArgumentError, Environment::InvalidSecret => e
      render_form e, mode: "edit"
    end

    # Starts tracking every secret in this file that was added outside this UI.
    def sync
      keys = metadata.sync(@environment.name, @environment.secrets(metadata), by: current_credentials_user)
      notice = if keys.empty?
        "Every secret in #{@environment.relative_path} is already tracked."
      else
        "Now tracking #{keys.size} #{'secret'.pluralize(keys.size)} from #{@environment.relative_path}. " \
          "Their history starts today; commit #{RailsCredentialsWeb.config.metadata_path}."
      end
      redirect_to environment_path(@environment), notice: notice
    end

    private

    def key   = params.require(:secret).fetch(:key, "").strip
    def type  = params[:secret][:type].presence || "string"
    def note  = params[:secret][:note]
    def value = @value ||= Secret.coerce(params[:secret][:value], type)

    def metadata
      @metadata ||= Metadata.current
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

    # Open the file Rails is actually using right now, if there is one.
    def default_environment
      active = Rails.application.config.credentials.content_path.to_s
      @environments.find { |e| e.content_path.to_s == active } || @environments.first
    end

    def ensure_readable
      problem = @environment.problem
      redirect_to environment_path(@environment), alert: problem if problem
    end

    def load_secrets
      @problem = @environment.problem
      @secrets = @problem ? [] : @environment.secrets(metadata).sort_by(&:key)
      @stale_after_days = metadata.stale_after_days
    end

    def saved_notice(message, rewritten)
      notice = "#{message} #{@environment.relative_path}."
      rewritten ? "#{notice} The file was rewritten, so its YAML comments were removed." : notice
    end

    def render_form(error, mode: "add")
      @form = { mode: mode, key: key, type: type, note: note, value: params.dig(:secret, :value) }
      @form_error = error.message
      load_secrets
      render :index, status: :unprocessable_entity
    end
  end
end
