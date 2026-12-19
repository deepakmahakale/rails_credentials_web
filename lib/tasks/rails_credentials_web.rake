namespace :rails_credentials_web do
  desc "Fail if a secret needs rotating now or a change request is still pending (no keys needed; for CI)"
  task check: :environment do
    exit(1) unless RailsCredentialsWeb::Check.run
  end
end
