module RailsCredentialsWeb
  # Reviewing change requests for one credentials file: list, look at a masked
  # diff, reveal proposed values, approve (which applies them) or reject.
  class RequestsController < ApplicationController
    before_action :set_environments
    before_action :set_environment
    before_action :set_change_request, except: :index
    before_action :ensure_readable, only: %i[reveal approve]
    helper_method :current_credentials_user

    def index
      @requests = ChangeRequest.all(@environment.name)
    end

    def show
      @problem     = @environment.problem
      @out_of_date = @change_request.pending? && @problem.nil? && @change_request.out_of_date?(@environment)
    end

    # One proposed value, decrypted with this file's key, like the secrets page's reveal.
    def reveal
      value = @change_request.values(@environment).fetch(params.require(:key))
      render json: { key: params[:key], value: Secret.new(key: params[:key], value: value).display_value }
    rescue KeyError, ActiveSupport::MessageEncryptor::InvalidMessage
      head :not_found
    end

    def approve
      @change_request.approve!(@environment, by: current_credentials_user, metadata: metadata, activity: activity,
                               force: params[:apply_anyway].present?)
      redirect_to environment_path(@environment),
                  notice: "Applied “#{@change_request.title}”. Commit #{@environment.relative_path}, #{RailsCredentialsWeb.config.metadata_path}, " \
                          "#{RailsCredentialsWeb.config.activity_path} and #{@change_request.relative_path}."
    rescue InvalidSecret => e
      redirect_to change_request_path(@environment, @change_request.id), alert: e.message
    end

    def reject
      @change_request.reject!(by: current_credentials_user, note: params[:note], activity: activity)
      redirect_to requests_path(@environment), notice: "Rejected “#{@change_request.title}”. Commit #{@change_request.relative_path}."
    rescue InvalidSecret => e
      redirect_to change_request_path(@environment, @change_request.id), alert: e.message
    end

    private

    def set_change_request
      @change_request = ChangeRequest.find(params[:id])
      raise KeyError unless @change_request.env == @environment.name
    rescue KeyError
      raise ActionController::RoutingError, "No change request #{params[:id]} for #{@environment.label}"
    end
  end
end
