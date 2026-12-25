module RailsCredentialsWeb
  # Who added, changed, deleted or synced which secret in one credentials file,
  # newest first. Filter with ?key= or ?by=.
  class ActivityController < ApplicationController
    before_action :set_environments
    before_action :set_environment

    def index
      @filters = params.permit(:key, :by).to_h.compact_blank.symbolize_keys
      @entries = activity.entries(env: @environment.name, **@filters)
    end
  end
end
