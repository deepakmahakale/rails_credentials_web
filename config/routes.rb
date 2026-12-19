RailsCredentialsWeb::Engine.routes.draw do
  root to: "secrets#index"

  scope ":env", constraints: { env: RailsCredentialsWeb::Environment::NAME } do
    get    "/",         to: "secrets#index",  as: :environment
    get    "/reveal",   to: "secrets#reveal", as: :reveal_secret
    get    "/activity", to: "activity#index", as: :activity
    post   "/",         to: "secrets#create", as: :secrets
    patch  "/",         to: "secrets#update"
    delete "/",         to: "secrets#destroy"
    post   "/sync",     to: "secrets#sync",   as: :sync_secrets

    scope "requests", constraints: { id: /[\w-]+/ } do
      get  "/",            to: "requests#index",   as: :requests
      get  "/:id",         to: "requests#show",    as: :change_request
      get  "/:id/reveal",  to: "requests#reveal",  as: :reveal_change_request
      post "/:id/approve", to: "requests#approve", as: :approve_change_request
      post "/:id/reject",  to: "requests#reject",  as: :reject_change_request
    end
  end
end
