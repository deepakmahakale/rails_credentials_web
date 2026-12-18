module RailsCredentialsWeb
  class SecretsController < ApplicationController
    before_action :set_environments
    before_action :set_environment, except: :index
    before_action :ensure_readable, only: %i[create update destroy sync]
    # "Propose change", or any change to a file that requires approval, becomes a
    # change request instead of a save. Checked here, so a crafted POST can't skip it.
    before_action :propose, only: %i[create update destroy], if: -> { params[:propose].present? || approval_required? }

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
      activity.record(@environment.name, :added, key: key, by: current_credentials_user, type: type)
      redirect_to environment_path(@environment, added: key), notice: saved_notice("Added #{key} to", rewritten)
    rescue InvalidSecret => e
      render_form e
    end

    def update
      current   = @environment.secret(key, metadata)
      changed   = !current.same_value?(value)
      rewritten = changed && @environment.update(key, value)
      metadata.record_updated(@environment.name, key, type: type, note: note, by: current_credentials_user, value_changed: changed)
      record_update(current, changed)

      notice = changed ? saved_notice("Updated #{key} in", rewritten) : "Saved the type and note for #{key}. The value didn't change."
      redirect_to environment_path(@environment, changed: key), notice: notice
    rescue KeyError
      redirect_to environment_path(@environment), alert: "#{key} no longer exists in #{@environment.relative_path}."
    rescue InvalidSecret => e
      render_form e, mode: "edit"
    end

    # Starts tracking every secret in this file that was added outside this UI.
    def sync
      keys = metadata.sync(@environment.name, @environment.secrets(metadata), by: current_credentials_user)
      activity.record(@environment.name, :synced, by: current_credentials_user, keys: keys) if keys.any?
      notice = if keys.empty?
        "Every secret in #{@environment.relative_path} is already tracked."
      else
        "Now tracking #{keys.size} #{'secret'.pluralize(keys.size)} from #{@environment.relative_path}. " \
          "Their history starts today; commit #{RailsCredentialsWeb.config.metadata_path}."
      end
      redirect_to environment_path(@environment), notice: notice
    end

    def destroy
      name = params.require(:key)
      rewritten = @environment.delete(name)
      metadata.record_deleted(@environment.name, name)
      activity.record(@environment.name, :deleted, key: name, by: current_credentials_user)
      redirect_to environment_path(@environment), notice: saved_notice("Deleted #{name} from", rewritten)
    rescue KeyError
      redirect_to environment_path(@environment), alert: "#{name} no longer exists in #{@environment.relative_path}."
    rescue InvalidSecret => e
      redirect_to environment_path(@environment), alert: e.message
    end

    private

    def propose
      op = { "create" => "add", "update" => "update", "destroy" => "delete" }.fetch(action_name)
      change = if op == "delete"
        { op: op, key: params.require(:key) }
      else
        { op: op, key: key, type: type, note: (op == "add" ? note.to_s.strip.presence : note.to_s.strip), value: value }
      end
      title = params[:reason].to_s.strip.presence || "#{{ "add" => "Add", "update" => "Change", "delete" => "Delete" }[op]} #{change[:key]}"
      request = ChangeRequest.propose(@environment, [change], title: title, by: current_credentials_user)
      activity.record(@environment.name, :proposed, key: change[:key], by: current_credentials_user, op: op, request: request.id, title: request.title)
      redirect_to change_request_path(@environment, request.id),
                  notice: "Change request created. Commit #{request.relative_path} and open a pull request; someone else with the key approves it here."
    rescue InvalidSecret => e
      return redirect_to(environment_path(@environment), alert: e.message) if op == "delete"
      render_form e, mode: op == "add" ? "add" : "edit"
    end

    def approval_required? = RailsCredentialsWeb.config.approval_required?(@environment.name)
    helper_method :approval_required?

    def key   = params.require(:secret).fetch(:key, "").strip
    def type  = params[:secret][:type].presence || "string"
    def note  = params[:secret][:note]
    def value = @value ||= Secret.coerce(params[:secret][:value], type)

    # "updated" when the value changed (noting if it was overdue, i.e. a rotation),
    # "edited" when only the type or note did, nothing when nothing did.
    def record_update(current, value_changed)
      if value_changed
        stale = current.staleness(metadata.stale_after_days)
        activity.record(@environment.name, :updated, key: key, by: current_credentials_user, stale: stale&.to_s)
      else
        fields = { "type" => current.type != type, "note" => current.note.to_s != note.to_s.strip }.select { |_, v| v }.keys
        activity.record(@environment.name, :edited, key: key, by: current_credentials_user, changed: fields) if fields.any?
      end
    end

    # Open the file Rails is actually using right now, if there is one.
    def default_environment
      active = Rails.application.config.credentials.content_path.to_s
      @environments.find { |e| e.content_path.to_s == active } || @environments.first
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
      @form = { mode: mode, key: key, type: type, note: note, value: params.dig(:secret, :value), reason: params[:reason] }
      @form_error = error.message
      load_secrets
      render :index, status: :unprocessable_entity
    end
  end
end
