module RailsCredentialsWeb
  class SecretsController < ApplicationController
    before_action :load_environments
    before_action :load_environment, except: :index

    def index
      @environment = params[:env] ? find_environment! : default_environment
      return render(:empty) unless @environment

      load_secrets
    end

    # Values are never rendered into the page; the UI fetches them one at a
    # time when you click reveal or copy.
    def reveal
      secret = @environment.secret(params.require(:key), metadata)
      render json: { key: secret.key, value: secret.display_value }
    rescue KeyError
      render json: { error: "Not found" }, status: :not_found
    end

    def create
      key   = params.require(:secret).fetch(:key, "").strip
      type  = params[:secret][:type].presence || "string"
      note  = params[:secret][:note]
      value = Secret.coerce(params[:secret][:value], type)

      if (problem = @environment.problem)
        raise Environment::InvalidSecret, problem
      end

      comments_dropped = @environment.add(key, value)
      metadata.record_created(@environment.name, key, type: type, note: note, by: current_credentials_user)

      notice = "Added #{key} to #{@environment.relative_path}."
      notice += " The file was rewritten, so its YAML comments were removed." if comments_dropped
      redirect_to environment_path(@environment, added: key), notice: notice
    rescue ArgumentError, Environment::InvalidSecret => e
      @form = { key: key, type: type, note: note, value: params.dig(:secret, :value) }
      @form_error = e.message
      load_secrets
      render :index, status: :unprocessable_entity
    end

    def update
      key   = params.require(:secret).fetch(:key, "").strip
      type  = params[:secret][:type].presence || "string"
      note  = params[:secret][:note]

      if (problem = @environment.problem)
        raise Environment::InvalidSecret, problem
      end

      current = @environment.secret(key, metadata)
      unless current.editable?
        raise Environment::InvalidSecret, "#{key} is a group of keys or a list with non-text items, so it can't be edited here."
      end

      value = Secret.coerce(params[:secret][:value], type)
      # 1 == 1.0 in Ruby, but "1" vs 1 vs 1.0 are different secrets in YAML.
      value_changed = !(current.value == value && current.value.class == value.class)
      comments_dropped = value_changed && @environment.update(key, value)
      metadata.record_updated(@environment.name, key, type: type, note: note, by: current_credentials_user, value_changed: value_changed)

      notice = value_changed ? "Updated #{key} in #{@environment.relative_path}." : "Saved the type and note for #{key}. The value didn't change."
      notice += " The file was rewritten, so its YAML comments were removed." if comments_dropped
      redirect_to environment_path(@environment, changed: key), notice: notice
    rescue KeyError
      redirect_to environment_path(@environment), alert: "#{key} no longer exists in #{@environment.relative_path}."
    rescue ArgumentError, Environment::InvalidSecret => e
      @form = { mode: "edit", key: key, type: type, note: note, value: params.dig(:secret, :value) }
      @form_error = e.message
      load_secrets
      render :index, status: :unprocessable_entity
    end

    # Starts tracking every secret in this file that was added outside this UI.
    def sync
      if (problem = @environment.problem)
        return redirect_to(environment_path(@environment), alert: problem)
      end

      keys = metadata.sync(@environment.name, @environment.secrets(metadata), by: current_credentials_user)
      notice = if keys.empty?
        "Every secret in #{@environment.relative_path} is already tracked."
      else
        "Now tracking #{keys.size} #{'secret'.pluralize(keys.size)} from #{@environment.relative_path}. " \
          "Their history starts today; commit config/credentials_meta.yml."
      end
      redirect_to environment_path(@environment), notice: notice
    end

    private

    def metadata
      @metadata ||= Metadata.current
    end

    def load_environments
      @environments = Environment.all
    end

    def load_environment
      @environment = find_environment!
    end

    def find_environment!
      @environments.find { |e| e.name == params[:env] } or raise ActionController::RoutingError, "No credentials file named #{params[:env]}"
    end

    # Open the file Rails is actually using right now, if we can.
    def default_environment
      active = Rails.application.config.credentials.content_path.to_s rescue nil
      @environments.find { |e| e.content_path.to_s == active } || @environments.first
    end

    def load_secrets
      @problem = @environment.problem
      @secrets = @problem ? [] : @environment.secrets(metadata).sort_by(&:key)
      @stale_after_days = metadata.stale_after_days
    end
  end
end
