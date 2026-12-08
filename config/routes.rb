CredentialsStudio::Engine.routes.draw do
  root to: "secrets#index"

  scope ":env", constraints: { env: /[A-Za-z0-9_\-]+/ } do
    get  "/",       to: "secrets#index",  as: :environment
    get  "/reveal", to: "secrets#reveal", as: :reveal_secret
    post "/",       to: "secrets#create", as: :secrets
  end
end
