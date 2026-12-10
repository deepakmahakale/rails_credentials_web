RailsCredentialsWeb::Engine.routes.draw do
  root to: "secrets#index"

  scope ":env", constraints: { env: RailsCredentialsWeb::Environment::NAME } do
    get   "/",       to: "secrets#index",  as: :environment
    get   "/reveal", to: "secrets#reveal", as: :reveal_secret
    post  "/",       to: "secrets#create", as: :secrets
    patch "/",       to: "secrets#update"
    post  "/sync",   to: "secrets#sync",   as: :sync_secrets
  end
end
